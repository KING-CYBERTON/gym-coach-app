import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

import 'report.dart';
import 'videos.dart';

/// A new clip that still has to reach the gym's storage.
class WaitingVideo {
  WaitingVideo(this.file);

  final XFile file;

  /// From 0 to 1 while it is being sent, otherwise null.
  double? sent;

  /// Why the last try failed, unless that was only the connection.
  String? problem;
}

/// Sends new clips one at a time, in the background. A clip stays in the app's
/// private storage until it has been sent, so losing the connection or closing
/// the app loses nothing. It goes on the next time the app is open and online.
class VideoQueue extends ChangeNotifier {
  VideoQueue(
    this._videos, {
    required this.onSent,
    Future<Directory> Function()? folder,
    Stream<bool>? online,
  }) : _folder = folder ?? (() => _folderFor(_videos.gymId)),
       _online =
           online ??
           Connectivity().onConnectivityChanged.map(
             (now) => !now.contains(ConnectivityResult.none),
           );

  final Videos _videos;

  /// Called with the exercise's id and where its clip now is.
  final void Function(String exerciseId, String path) onSent;

  final Future<Directory> Function() _folder;
  final Stream<bool> _online;
  final Map<String, WaitingVideo> _waiting = {};
  StreamSubscription<bool>? _connection;
  Timer? _retry;
  Duration _pause = _firstPause;
  bool _busy = false;
  bool _disposed = false;

  static const _firstPause = Duration(seconds: 30);
  static const _longestPause = Duration(minutes: 10);

  // Each gym has its own, so logging in as someone else sends nothing of the
  // first person's.
  static Future<Directory> _folderFor(String gymId) async => Directory(
    '${(await getApplicationSupportDirectory()).path}/waiting-videos/$gymId',
  );

  WaitingVideo? operator [](String exerciseId) => _waiting[exerciseId];

  /// Picks up what was left from the last time the app was open.
  Future<void> start() async {
    if (_connection != null) return;
    _connection = _online.listen((on) {
      if (on) retry();
    });
    if (!kIsWeb) {
      try {
        final folder = await _folder();
        if (await folder.exists()) {
          await for (final f in folder.list()) {
            // Each file is named after its exercise.
            final id = Uri.decodeComponent(
              f.uri.pathSegments.last.replaceFirst(RegExp(r'\.mp4$'), ''),
            );
            if (f is File && f.path.endsWith('.mp4')) {
              _waiting.putIfAbsent(id, () => WaitingVideo(XFile(f.path)));
            }
          }
        }
      } catch (e, s) {
        report('Reading the waiting videos', e, s);
      }
    }
    if (_disposed) return;
    notifyListeners();
    unawaited(_run());
  }

  /// Replaces a clip for the same exercise that hasn't been sent yet.
  Future<void> add(String exerciseId, XFile file) async {
    var kept = file;
    if (!kIsWeb) {
      final folder = await (await _folder()).create(recursive: true);
      final path = '${folder.path}/${Uri.encodeComponent(exerciseId)}.mp4';
      // Copied under another name first, so a half-written file is never sent.
      final copy = await File(file.path).copy('$path.part');
      await copy.rename(path);
      await deleteOwnCopy(file.path);
      kept = XFile(path);
    }
    if (_disposed) return;
    _waiting[exerciseId] = WaitingVideo(kept);
    notifyListeners();
    retry();
  }

  Future<void> remove(String exerciseId) async {
    final video = _waiting.remove(exerciseId);
    if (video == null) return;
    notifyListeners();
    await _delete(video);
  }

  Future<void> _delete(WaitingVideo video) async {
    if (kIsWeb) return;
    await File(video.file.path).delete().then((_) {}, onError: (_) {});
  }

  /// Tries again now instead of after the pause.
  void retry() {
    _pause = _firstPause;
    unawaited(_run());
  }

  Future<void> _run() async {
    if (_busy || _disposed) return;
    _busy = true;
    _retry?.cancel();
    final tried = <WaitingVideo>{};
    var failed = false;
    try {
      while (!_disposed) {
        final next = _waiting.entries
            .where((e) => !tried.contains(e.value))
            .firstOrNull;
        if (next == null) break;
        tried.add(next.value);
        if (!await _send(next.key, next.value)) failed = true;
      }
    } finally {
      _busy = false;
    }
    if (failed && !_disposed) {
      _retry = Timer(_pause, _run);
      _pause = _pause * 2 > _longestPause ? _longestPause : _pause * 2;
    }
  }

  Future<bool> _send(String exerciseId, WaitingVideo video) async {
    video
      ..sent = 0
      ..problem = null;
    notifyListeners();
    try {
      final path = await _videos.upload(
        exerciseId,
        // A new name each time, because the rules don't allow replacing a file.
        // An earlier try may have arrived without the phone hearing about it.
        DateTime.now().microsecondsSinceEpoch.toRadixString(36),
        video.file,
        onProgress: (done) {
          video.sent = done;
          if (!_disposed) notifyListeners();
        },
      );
      if (_disposed) return true;
      if (_waiting[exerciseId] != video) {
        // Removed or replaced while it was being sent.
        _videos.remove(path).ignore();
        return true;
      }
      onSent(exerciseId, path);
      await remove(exerciseId);
      return true;
    } catch (e, s) {
      video
        ..sent = null
        ..problem = uploadProblem(e);
      if (video.problem != null) report('Sending a video', e, s);
      if (!_disposed) notifyListeners();
      return false;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _connection?.cancel();
    _retry?.cancel();
    super.dispose();
  }
}
