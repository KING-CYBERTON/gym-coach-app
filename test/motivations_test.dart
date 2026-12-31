import 'dart:io';

import 'package:firebase_storage/firebase_storage.dart' show FirebaseException;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_coach/motivations.dart';
import 'package:gym_coach/repository.dart';
import 'package:gym_coach/sample_data.dart';
import 'package:gym_coach/screens/client_today_screen.dart';
import 'package:gym_coach/screens/motivations_screen.dart';
import 'package:gym_coach/store.dart';
import 'package:gym_coach/theme.dart';
import 'package:material_ui/material_ui.dart';

/// The phone's private folder, in memory.
class MemoryFiles implements MotivationFiles {
  String? index;

  /// Kept recordings by name, with where each came from.
  final Map<String, String> kept = {};
  bool missing = false;

  @override
  Future<String?> read() async {
    if (missing) throw MissingPluginException();
    return index;
  }

  @override
  Future<void> write(String index) async => this.index = index;

  @override
  Future<String> keep(String from, String name) async {
    kept[name] = from;
    return name;
  }

  @override
  Future<String> pathOf(String name) async => '/phone/$name';

  @override
  Future<void> delete(String name) async => kept.remove(name);

  @override
  Future<void> clear() async {
    kept.clear();
    index = null;
  }
}

/// The online copies, in memory.
class MemoryBackup implements MotivationBackup {
  final Map<String, ({Motivation motivation, String content})> online = {};
  final List<String> downloadedTo = [];

  @override
  Future<String> upload(
    Motivation m, {
    String? filePath,
    void Function(double done)? onProgress,
  }) async {
    final path = 'users/me/motivations/${m.id}';
    online[path] = (
      motivation: Motivation.fromJson({
        ...m.toJson(),
        'text': '',
        'playAtStart': false,
        'backup': path,
      }),
      content: filePath ?? m.text,
    );
    return path;
  }

  @override
  Future<void> remove(String path) async => online.remove(path);

  @override
  Future<List<BackedUp>> list() async => [
    for (final e in online.entries) (motivation: e.value.motivation, path: e.key),
  ];

  @override
  Future<String> download(String path, {String? toPath}) async {
    if (toPath == null) return online[path]!.content;
    downloadedTo.add(toPath);
    return '';
  }
}

void main() {
  late MemoryFiles files;
  late MemoryBackup backup;
  late Motivations motivations;
  var now = DateTime(2026, 12, 29, 7);

  setUp(() async {
    now = DateTime(2026, 12, 29, 7);
    files = MemoryFiles();
    backup = MemoryBackup();
    motivations = Motivations(files, backup: backup, now: () => now);
    await motivations.load();
  });

  Future<Motivations> reopen() async {
    final again = Motivations(files, backup: backup, now: () => now);
    await again.load();
    return again;
  }

  test('milestones are the first workout, 5, 10, 25, 50, 75, then every 50', () {
    final found = [for (var n = 0; n <= 300; n++) if (isMilestone(n)) n];
    expect(found, [1, 5, 10, 25, 50, 75, 100, 150, 200, 250, 300]);
    expect(milestoneLabel(1), 'your first workout');
    expect(milestoneLabel(25), '25 workouts');
  });

  test('motivations stay on the phone and build up, oldest first', () async {
    expect(motivations.available, isTrue);
    await motivations.addText('  I want to keep up with my kids  ');
    now = now.add(const Duration(days: 30));
    await motivations.addRecording(
      MotivationKind.audio,
      '/tmp/voice-1.m4a',
      milestone: '10 workouts',
    );
    now = now.add(const Duration(days: 30));
    await motivations.addRecording(MotivationKind.video, '/tmp/clip.mp4');

    expect(files.kept.values, ['/tmp/voice-1.m4a', '/tmp/clip.mp4']);
    expect(backup.online, isEmpty, reason: 'nothing goes online by itself');

    final again = await reopen();
    expect([for (final m in again.startMix) m.kind], [
      MotivationKind.text,
      MotivationKind.audio,
      MotivationKind.video,
    ]);
    expect(again.startMix.first.text, 'I want to keep up with my kids');
    expect(again.all.first.kind, MotivationKind.video, reason: 'newest first');
    expect(again.startMix[1].title, 'Voice note at 10 workouts');
    expect(await again.pathOf(again.startMix[1]), endsWith('.m4a'));
  });

  test('the member chooses which ones play, or none', () async {
    final first = await motivations.addText('Doctor said lose 10 kg');
    await motivations.addText('Feeling stronger already');
    await motivations.setPlayAtStart(first, false);
    expect([for (final m in motivations.startMix) m.text], [
      'Feeling stronger already',
    ]);
    await motivations.setPlaysAtStart(false);
    expect(motivations.startMix, isEmpty);
    final again = await reopen();
    expect(again.playAtStart, isFalse);
    expect(again.all.last.playAtStart, isFalse);
  });

  test('a backup is made only on request, and can be deleted', () async {
    final voice = await motivations.addRecording(
      MotivationKind.audio,
      '/tmp/voice.m4a',
    );
    await motivations.backUp(voice);
    expect(voice.backedUp, isTrue);
    expect(backup.online.values.single.content, '/phone/${voice.file}');
    expect((await reopen()).all.single.backedUp, isTrue);

    await motivations.deleteBackup(voice);
    expect(backup.online, isEmpty);
    expect(voice.backedUp, isFalse);
    expect(files.kept, isNotEmpty, reason: 'the phone keeps its copy');
  });

  test('deleting takes it off the phone, with or without the backup', () async {
    final a = await motivations.addRecording(MotivationKind.audio, '/tmp/a');
    final b = await motivations.addText('Words');
    await motivations.backUp(a);
    await motivations.backUp(b);

    await motivations.remove(a, backupToo: false);
    expect(files.kept, isEmpty);
    expect(backup.online.length, 2);

    await motivations.remove(b);
    expect(backup.online.length, 1);
    expect((await reopen()).isEmpty, isTrue);
  });

  test('online copies come back on a new phone, once', () async {
    await motivations.addText('Why I started');
    now = now.add(const Duration(days: 60));
    final video = await motivations.addRecording(
      MotivationKind.video,
      '/tmp/v.mp4',
      milestone: '25 workouts',
    );
    for (final m in motivations.all) {
      await motivations.backUp(m);
    }

    final newPhone = Motivations(MemoryFiles(), backup: backup);
    await newPhone.load();
    expect(await newPhone.restore(), 2);
    expect(await newPhone.restore(), 0);
    expect(newPhone.all.last.text, 'Why I started');
    expect(newPhone.all.first.milestone, '25 workouts');
    expect(backup.downloadedTo, ['/phone/${video.id}.mp4']);
    // The member chooses again what plays on the new phone.
    expect(newPhone.startMix, isEmpty);
  });

  test('each milestone is offered once', () async {
    expect(motivations.shouldAskAt(4), isFalse);
    expect(motivations.shouldAskAt(5), isTrue);
    await motivations.markAsked(5);
    expect(motivations.shouldAskAt(5), isFalse);
    expect((await reopen()).shouldAskAt(5), isFalse);
  });

  test('a refused backup says so, not that the phone is offline', () {
    FirebaseException storage(String code) =>
        FirebaseException(plugin: 'firebase_storage', code: code);
    expect(isConnectionProblem(storage('unauthorized')), isFalse);
    expect(backupProblem(storage('unauthorized')), contains('refused it'));
    expect(
      backupProblem(storage('unauthorized')),
      isNot(contains('connection')),
    );
    expect(isConnectionProblem(storage('retry-limit-exceeded')), isTrue);
    expect(
      backupProblem(const SocketException('offline')),
      'Check your connection, then try again.',
    );
    expect(backupProblem(storage('unauthenticated')), contains('log in again'));
    expect(backupProblem(Exception('?')), contains('reported'));
  });

  test('a phone with no private folder offers nothing', () async {
    final none = Motivations(MemoryFiles()..missing = true);
    await none.load();
    expect(none.available, isFalse);
  });

  test('deleting the account clears the phone', () async {
    await motivations.addRecording(MotivationKind.audio, '/tmp/a');
    await motivations.forgetOnThisPhone();
    expect(files.kept, isEmpty);
    expect(files.index, isNull);
  });

  group('screens', () {
    late Store store;

    Future<void> open(WidgetTester tester, Widget home) async {
      // The exercise figures loop for ever, which pumpAndSettle would wait for.
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      store = Store(MemoryRepository(sampleData(DateTime.now())));
      addTearDown(store.dispose);
      // Made here, so its futures run on the test's clock.
      motivations = Motivations(files, backup: backup, now: () => now);
      await motivations.load();
      await tester.pump();
      await tester.pumpWidget(
        StoreScope(
          store: store,
          child: MotivationsScope(
            notifier: motivations,
            child: MaterialApp(theme: buildTheme(), home: home),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('a member is asked why, and hears it when they start', (
      tester,
    ) async {
      await open(tester, const ClientShell(clientId: 'samuel'));
      expect(find.text('What brought you here?'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('My why'),
        ),
        findsOneWidget,
      );

      await motivations.addText('For my daughter');
      await tester.pumpAndSettle();
      expect(find.text('What brought you here?'), findsNothing);

      await tester.ensureVisible(find.text('Start workout'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start workout'));
      await tester.pumpAndSettle();
      expect(find.text('For my daughter'), findsWidgets);
      expect(find.text("Let's train"), findsOneWidget);
      expect(store.todaysWorkout('samuel'), isNotNull);

      await tester.tap(find.text("Let's train"));
      await tester.pumpAndSettle();
      expect(find.text('Set done'), findsOneWidget);
    });

    testWidgets('a first workout asks for a recording, once', (tester) async {
      await open(tester, const ClientShell(clientId: 'samuel'));
      store.checkIn(store.client('samuel')!);
      final w = store.todaysWorkout('samuel')!;
      store.setDone(w);
      store.finish(w);
      await tester.pumpAndSettle();
      expect(find.text('Your first workout is done'), findsOneWidget);

      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();
      expect(find.text('Your first workout is done'), findsNothing);
      expect(motivations.shouldAskAt(1), isFalse);
    });

    testWidgets('words can be written and backed up from the list', (
      tester,
    ) async {
      await open(tester, MotivationsScreen(motivations: motivations));
      await tester.tap(find.text('Write'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Never again out of breath');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Never again out of breath'), findsOneWidget);
      expect(find.text('Play when I start a workout'), findsOneWidget);

      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Back up online'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Only your login can open it'), findsOneWidget);
      await tester.tap(find.text('Back it up'));
      await tester.pumpAndSettle();
      expect(backup.online.values.single.content, 'Never again out of breath');
      expect(find.textContaining('Backed up'), findsWidgets);
    });
  });
}
