import 'dart:io';

import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';

/// The longest clip an instructor can add. A little over the 30 seconds asked
/// for, so nobody has to trim to the second.
const maxVideoLength = Duration(seconds: 45);

/// Must match `storage.rules`.
const maxVideoBytes = 100 * 1024 * 1024;

/// The gym's exercise videos. `storage.rules` decides who can open each one.
abstract class Videos {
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

/// Says why a clip can't be used, or null when it can.
Future<String?> videoProblem(XFile file) async {
  if (await file.length() >= maxVideoBytes) {
    return 'That video is too big. Record it again in normal quality.';
  }
  final player = kIsWeb
      ? VideoPlayerController.networkUrl(Uri.parse(file.path))
      : VideoPlayerController.file(File(file.path));
  try {
    await player.initialize();
    return player.value.duration > maxVideoLength + const Duration(seconds: 1)
        ? 'That video is too long. Keep it to about 30 seconds.'
        : null;
  } catch (_) {
    return "This phone can't play that video. Choose another one.";
  } finally {
    await player.dispose();
  }
}
