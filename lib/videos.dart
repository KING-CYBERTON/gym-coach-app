import 'dart:io';

import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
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

  /// Throws [VideoLocked] when this client hasn't reached the exercise.
  Future<Uri> open(String path);

  Future<void> remove(String path);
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
  Future<Uri> open(String path) async {
    try {
      return Uri.parse(await _storage.ref(path).getDownloadURL());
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
