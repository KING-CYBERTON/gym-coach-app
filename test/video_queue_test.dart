import 'dart:async';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_coach/repository.dart';
import 'package:gym_coach/sample_data.dart';
import 'package:gym_coach/store.dart';
import 'package:gym_coach/video_queue.dart';
import 'package:gym_coach/videos.dart';
import 'package:image_picker/image_picker.dart';

class FakeVideos implements Videos {
  /// What every upload fails with, or null when they work.
  FirebaseException? failure;
  final stored = <String>{};
  int tries = 0;

  @override
  String get gymId => 'gym';

  @override
  Future<String> upload(
    String exerciseId,
    String name,
    XFile file, {
    void Function(double done)? onProgress,
  }) async {
    tries++;
    if (failure case final f?) throw f;
    expect(File(file.path).existsSync(), isTrue);
    final path = '$exerciseId/$name';
    stored.add(path);
    return path;
  }

  @override
  Future<LocalVideo> open(String path) => throw UnimplementedError();

  @override
  Future<void> remove(String path) async => stored.remove(path);
}

void main() {
  late Directory temp;
  late FakeVideos videos;
  late StreamController<bool> online;
  late MemoryRepository repo;
  late Store store;

  Future<void> settle() => Future.delayed(const Duration(milliseconds: 60));

  Store open() => Store(
    repo,
    videos: videos,
    queue: (v, onSent) => VideoQueue(
      v,
      onSent: onSent,
      folder: () async => Directory('${temp.path}/waiting'),
      online: online.stream,
    ),
  );

  XFile clip() =>
      XFile((File('${temp.path}/c.mp4')..writeAsStringSync('x')).path);

  List<FileSystemEntity> kept() => Directory('${temp.path}/waiting').listSync();

  FirebaseException error(String code) =>
      FirebaseException(plugin: 'firebase_storage', code: code);

  setUp(() async {
    temp = Directory.systemTemp.createTempSync('queue');
    videos = FakeVideos();
    online = StreamController.broadcast();
    repo = MemoryRepository(sampleData(DateTime(2026, 12, 22, 18)));
    store = open();
    await settle();
  });
  tearDown(() {
    store.dispose();
    temp.deleteSync(recursive: true);
  });

  test('a clip is sent and put on its exercise', () async {
    await store.waitingVideos!.add('squat', clip());
    await settle();
    expect(videos.stored, {store.exercise('squat')!.videoPath});
    expect(store.waitingVideos!['squat'], isNull);
    expect(kept(), isEmpty);
  });

  test('without a connection it waits, then goes by itself', () async {
    videos.failure = error('retry-limit-exceeded');
    await store.waitingVideos!.add('squat', clip());
    await settle();
    expect(store.waitingVideos!['squat']!.problem, isNull);
    expect(store.exercise('squat')!.hasVideo, isFalse);
    expect(kept(), hasLength(1));

    videos.failure = null;
    online.add(true);
    await settle();
    expect(store.exercise('squat')!.hasVideo, isTrue);
    expect(kept(), isEmpty);
  });

  test('it is still there after the app was closed', () async {
    videos.failure = error('retry-limit-exceeded');
    await store.waitingVideos!.add('squat', clip());
    await settle();
    store.dispose();

    videos.failure = null;
    store = open();
    await settle();
    expect(store.exercise('squat')!.hasVideo, isTrue);
  });

  test('a refusal is explained, and the clip is kept', () async {
    videos.failure = error('unauthorized');
    await store.waitingVideos!.add('squat', clip());
    await settle();
    expect(store.waitingVideos!['squat']!.problem, contains('refused'));
    expect(kept(), hasLength(1));
  });

  test('a new clip replaces the one that is stored', () async {
    await store.waitingVideos!.add('squat', clip());
    await settle();
    final first = store.exercise('squat')!.videoPath;
    await store.waitingVideos!.add('squat', clip());
    await settle();
    expect(store.exercise('squat')!.videoPath, isNot(first));
    expect(videos.stored, {store.exercise('squat')!.videoPath});
  });

  test('too big says how big', () {
    expect(sizeProblem(10 * 1024 * 1024), isNull);
    expect(sizeProblem(130 * 1024 * 1024), contains('130 MB'));
  });
}
