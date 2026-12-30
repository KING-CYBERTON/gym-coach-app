import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:gym_coach/app_update.dart';
import 'package:gym_coach/theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakePlay implements UpdateSource {
  PlayOffer offer = PlayOffer.nothing;
  int minimum = 0;
  bool acceptFlexible = true;
  bool finishImmediate = true;
  int flexibleAsks = 0;
  int immediateAsks = 0;
  int installs = 0;
  final _downloads = StreamController<void>.broadcast();

  void finishDownload() => _downloads.add(null);

  @override
  Future<PlayOffer> check() async => offer;
  @override
  Future<bool> startFlexible() async {
    flexibleAsks++;
    return acceptFlexible;
  }

  @override
  Future<bool> immediate() async {
    immediateAsks++;
    return finishImmediate;
  }

  @override
  Future<void> install() async => installs++;
  @override
  Stream<void> get downloaded => _downloads.stream;
  @override
  Future<int> minimumBuild() async => minimum;
}

const _both = PlayOffer(
  available: true,
  versionCode: 130,
  flexibleAllowed: true,
  immediateAllowed: true,
);

PlayOffer _withPriority(int p) => PlayOffer(
  available: true,
  versionCode: 130,
  priority: p,
  flexibleAllowed: true,
  immediateAllowed: true,
);

void main() {
  final now = DateTime(2026, 12, 30, 10);

  group('chooseUpdate', () {
    test('nothing new, nothing to do', () {
      expect(chooseUpdate(PlayOffer.nothing, now: now), UpdateKind.none);
    });

    test('an ordinary version downloads in the background', () {
      expect(chooseUpdate(_both, build: 120, now: now), UpdateKind.flexible);
    });

    test('a high Play priority is critical', () {
      expect(chooseUpdate(_withPriority(3), now: now), UpdateKind.flexible);
      expect(chooseUpdate(_withPriority(4), now: now), UpdateKind.immediate);
      expect(chooseUpdate(_withPriority(5), now: now), UpdateKind.immediate);
    });

    test('a version older than the lowest allowed is critical', () {
      expect(
        chooseUpdate(_both, build: 119, minimumBuild: 120, now: now),
        UpdateKind.immediate,
      );
      expect(
        chooseUpdate(_both, build: 120, minimumBuild: 120, now: now),
        UpdateKind.flexible,
      );
    });

    test('a build without a number is never forced by the minimum', () {
      expect(
        chooseUpdate(_both, build: 0, minimumBuild: 500, now: now),
        UpdateKind.flexible,
      );
    });

    test('after "Not now" it waits three days, unless critical', () {
      final yesterday = now.subtract(const Duration(days: 1));
      expect(
        chooseUpdate(_both, build: 120, declinedAt: yesterday, now: now),
        UpdateKind.none,
      );
      expect(
        chooseUpdate(
          _both,
          build: 120,
          declinedAt: now.subtract(const Duration(days: 3)),
          now: now,
        ),
        UpdateKind.flexible,
      );
      expect(
        chooseUpdate(_withPriority(5), declinedAt: yesterday, now: now),
        UpdateKind.immediate,
      );
    });

    test('a critical version falls back to flexible when Play allows only that',
        () {
      const offer = PlayOffer(
        available: true,
        priority: 5,
        flexibleAllowed: true,
      );
      expect(chooseUpdate(offer, now: now), UpdateKind.flexible);
    });
  });

  group('AppUpdater', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('a finished download asks for a restart', () async {
      final play = FakePlay()..offer = _both;
      final updater = AppUpdater(play, now: () => now, build: 120);
      await updater.check();
      expect(play.flexibleAsks, 1);
      expect(updater.state, UpdateState.idle);
      play.finishDownload();
      await Future<void>.delayed(Duration.zero);
      expect(updater.state, UpdateState.readyToInstall);
      await updater.install();
      expect(play.installs, 1);
      updater.dispose();
    });

    test('checks at most once an hour, unless forced', () async {
      var at = now;
      final play = FakePlay()..offer = _both;
      final updater = AppUpdater(play, now: () => at, build: 120);
      await updater.check();
      await updater.check();
      expect(play.flexibleAsks, 1);
      at = at.add(const Duration(hours: 1));
      // Still not installed an hour later, so Play is asked again.
      await updater.check();
      expect(play.flexibleAsks, 2);
      await updater.check(force: true);
      expect(play.flexibleAsks, 3);
      updater.dispose();
    });

    test('"Not now" is remembered', () async {
      var at = now;
      final play = FakePlay()
        ..offer = _both
        ..acceptFlexible = false;
      final updater = AppUpdater(play, now: () => at, build: 120);
      await updater.check();
      at = at.add(const Duration(hours: 2));
      await updater.check();
      expect(play.flexibleAsks, 1);
      at = at.add(const Duration(days: 3));
      await updater.check();
      expect(play.flexibleAsks, 2);
      updater.dispose();
    });

    test('backing out of a critical update leaves the app waiting', () async {
      final play = FakePlay()
        ..offer = _both
        ..minimum = 125
        ..finishImmediate = false;
      final updater = AppUpdater(play, now: () => now, build: 120);
      await updater.check();
      expect(play.immediateAsks, 1);
      expect(updater.state, UpdateState.required);
      await updater.check(force: true);
      expect(play.immediateAsks, 2);
      updater.dispose();
    });

    test('a download from an earlier visit asks for a restart at once',
        () async {
      final play = FakePlay()
        ..offer = const PlayOffer(available: true, downloaded: true);
      final updater = AppUpdater(play, now: () => now, build: 120);
      await updater.check();
      expect(updater.state, UpdateState.readyToInstall);
      expect(play.flexibleAsks, 0);
      updater.dispose();
    });
  });

  testWidgets('the prompt shows under the screen and restarts', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final play = FakePlay()
      ..offer = const PlayOffer(available: true, downloaded: true);
    final updater = AppUpdater(play, now: () => DateTime(2026, 12, 30), build: 120);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        builder: (context, child) =>
            UpdatePrompt(updater: updater, child: child!),
        home: const Scaffold(body: Text('Today')),
      ),
    );
    expect(find.text('Restart'), findsNothing);
    await tester.runAsync(updater.check);
    await tester.pump();
    expect(find.text('Today'), findsOneWidget);
    expect(find.text('A new version of Gym Coach is ready.'), findsOneWidget);
    await tester.tap(find.text('Restart'));
    await tester.pump();
    expect(play.installs, 1);
    await tester.tap(find.text('Later'));
    await tester.pump();
    expect(find.text('Restart'), findsNothing);
    updater.dispose();
  });
}
