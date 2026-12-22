import 'dart:io';

import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:light_compressor_v2/light_compressor_v2.dart';
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';

import 'report.dart';

/// The longest clip an instructor can add. A little over the 30 seconds asked
/// for, so nobody has to trim to the second.
const maxVideoLength = Duration(seconds: 45);

/// Must match `storage.rules`.
const maxVideoBytes = 100 * 1024 * 1024;

/// The gym's exercise videos. `storage.rules` decides who can open each one.
abstract class Videos {
  String get gymId;

  /// Returns where the video was put, to keep on the exercise.
  Future<String> upload(
    String exerciseId,
    String name,
    XFile file, {
    void Function(double done)? onProgress,
  });

  /// Fetches the clip as the person who is logged in. Throws [VideoLocked]
  /// when they haven't paid or haven't reached the exercise.
  ///
  /// On a phone this never asks Firebase for a download link, because such a
  /// link works for anyone who gets hold of it, for ever.
  Future<LocalVideo> open(String path);

  Future<void> remove(String path);
}

/// A clip in the app's own private storage, which other apps can't read. It is
/// deleted when the video is closed.
class LocalVideo {
  LocalVideo(this.player, {this.file});

  final VideoPlayerController player;
  final File? file;

  Future<void> dispose() async {
    await player.dispose();
    await file?.delete().then((_) {}, onError: (_) {});
  }
}

class VideoLocked implements Exception {}

class FirebaseVideos implements Videos {
  FirebaseVideos(this._storage, {required this.gymId});

  final FirebaseStorage _storage;

  @override
  final String gymId;

  @override
  Future<String> upload(
    String exerciseId,
    String name,
    XFile file, {
    void Function(double done)? onProgress,
  }) async {
    final ref = _storage.ref('gyms/$gymId/videos/$exerciseId/$name');
    final type = file.mimeType ?? '';
    final about = SettableMetadata(
      contentType: type.startsWith('video/') ? type : 'video/mp4',
    );
    final task = kIsWeb
        ? ref.putData(await file.readAsBytes(), about)
        : ref.putFile(File(file.path), about);
    final sub = task.snapshotEvents.listen(
      (s) {
        if (s.totalBytes > 0) {
          onProgress?.call(s.bytesTransferred / s.totalBytes);
        }
      },
      // The same error comes from the task itself, below.
      onError: (_) {},
    );
    try {
      await task;
    } finally {
      await sub.cancel();
    }
    return ref.fullPath;
  }

  @override
  Future<LocalVideo> open(String path) async {
    final ref = _storage.ref(path);
    try {
      if (kIsWeb) {
        final bytes = (await ref.getData(maxVideoBytes))!;
        return LocalVideo(
          VideoPlayerController.networkUrl(
            Uri.dataFromBytes(bytes, mimeType: 'video/mp4'),
          ),
        );
      }
      final folder = Directory(
        '${(await getTemporaryDirectory()).path}/exercise-videos',
      );
      // Clears anything left behind when the app was closed mid-video.
      if (await folder.exists()) await folder.delete(recursive: true);
      await folder.create();
      final file = File('${folder.path}/${ref.name}.mp4');
      await ref.writeToFile(file);
      return LocalVideo(VideoPlayerController.file(file), file: file);
    } on FirebaseException catch (e) {
      if (e.code == 'unauthorized') throw VideoLocked();
      rethrow;
    }
  }

  @override
  Future<void> remove(String path) => _storage.ref(path).delete();
}

/// Why sending failed, in words for the instructor. Null when it was only the
/// connection, which sorts itself out.
String? uploadProblem(Object error) {
  if (error is! FirebaseException) return 'It could not be sent ($error)';
  return switch (error.code) {
    'retry-limit-exceeded' || 'canceled' => null,
    'unauthorized' =>
      "The gym's online storage refused it. Its rules need to be updated.",
    'unauthenticated' => 'Log out and log in again, then it will be sent.',
    'quota-exceeded' => "The gym's online storage is full.",
    'bucket-not-found' ||
    'project-not-found' => "The gym's online storage isn't switched on.",
    final code => 'It could not be sent ($code)',
  };
}

String _megabytes(int bytes) => '${(bytes / (1024 * 1024)).ceil()} MB';

/// Says a clip is too big to send, or null when it fits.
String? sizeProblem(int bytes) => bytes < maxVideoBytes
    ? null
    : 'This video is ${_megabytes(bytes)}. The most the app can send is '
          '${_megabytes(maxVideoBytes)}. Record a shorter one, or lower the '
          "camera's video quality.";

/// Clears up a file the app made for itself. The camera and the gallery hand
/// over copies in the app's own folders. Anything else is the person's file,
/// so it is left alone.
Future<void> deleteOwnCopy(String path) async {
  try {
    final own = [
      await getTemporaryDirectory(),
      await getApplicationSupportDirectory(),
    ];
    if (own.any((d) => path.startsWith('${d.path}/'))) {
      await File(path).delete();
    }
  } catch (e, s) {
    report('Clearing up a file', e, s);
  }
}

/// Makes a clip about 10 MB for 30 seconds. Phones record several times that,
/// which would cost the clients who watch it data and the gym storage.
///
/// Returns null when the phone can't do it, and the original is used instead.
Future<File?> shrink(
  XFile file, {
  void Function(double done)? onProgress,
}) async {
  if (kIsWeb) return null;
  final compressor = LightCompressor();
  final sub = compressor.onProgressUpdated.listen(
    (percent) => onProgress?.call(percent / 100),
    onError: (_) {},
  );
  try {
    final result = await compressor.compressVideo(
      path: file.path,
      videoQuality: VideoQuality.medium,
      video: Video(
        videoName: 'clip-${DateTime.now().millisecondsSinceEpoch}.mp4',
        videoBitrateInMbps: 2.5,
        videoFps: 30,
        faststart: true,
      ),
      // Kept out of the phone's gallery.
      android: AndroidConfig(isSharedStorage: false),
      ios: IOSConfig(saveInGallery: false),
    );
    if (result is OnSuccess) {
      await deleteOwnCopy(file.path);
      return File(result.destinationPath);
    }
    if (result is OnFailure) {
      report('Shrinking a video', Exception(result.message));
    }
    return null;
  } catch (e, s) {
    report('Shrinking a video', e, s);
    return null;
  } finally {
    await sub.cancel();
  }
}

/// Says why a clip can't be used, or null when it can.
Future<String?> videoProblem(XFile file) async {
  final player = kIsWeb
      ? VideoPlayerController.networkUrl(Uri.parse(file.path))
      : VideoPlayerController.file(File(file.path));
  try {
    await player.initialize();
    final length = player.value.duration;
    return length > maxVideoLength + const Duration(seconds: 1)
        ? 'This video is ${length.inSeconds} seconds long. Keep it to '
              '${maxVideoLength.inSeconds} seconds or less.'
        : null;
  } catch (e, s) {
    report('Checking a video', e, s);
    return "This phone can't play that video. Choose another one.";
  } finally {
    await player.dispose();
  }
}
