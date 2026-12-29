import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:gym_coach/models.dart';
import 'package:gym_coach/repository.dart';
import 'package:gym_coach/sample_data.dart';
import 'package:gym_coach/screens/client_today_screen.dart';
import 'package:gym_coach/step_counter.dart';
import 'package:gym_coach/store.dart';
import 'package:material_ui/material_ui.dart';

/// A phone's step counter, driven by the test.
class FakeSteps implements StepSource {
  FakeSteps({this.has = true, this.allows = true, this.answer = true});

  bool has;
  bool allows;

  /// What the client answers when the phone asks.
  bool answer;
  int asked = 0;
  final _totals = StreamController<int>.broadcast();

  void walkTo(int total) => _totals.add(total);

  @override
  Future<bool> available() async => has;

  @override
  Future<bool> allowed({bool ask = false}) async {
    if (ask && has && !allows) {
      asked++;
      allows = answer;
    }
    return has && allows;
  }

  @override
  Stream<int> totals() => _totals.stream;
}

void main() {
  final now = DateTime(2026, 12, 22, 18);
  late Store store;
  late FakeSteps phone;

  const walkTarget = Target(sets: 1, reps: 600, rest: 0, steps: 2000);

  /// Samuel's next workout starts with a walk.
  void addWalk() {
    store.saveExercise(
      Exercise(id: 'walk', name: 'Walking', timed: true, countsSteps: true),
    );
    final samuel = store.client('samuel')!;
    store.nextDay(samuel)!.items.insert(
      0,
      PlanItem(id: 'walk1', exerciseId: 'walk', target: walkTarget),
    );
    store.savePlan(store.plan(samuel.planId)!);
    store.checkIn(samuel);
  }

  Future<void> walkFirst() async {
    addWalk();
    await pumpEventQueue();
  }

  Workout workout() => store.todaysWorkout('samuel')!;
  WorkoutItem walk() => workout().items.firstWhere((i) => i.id == 'walk1');

  setUp(() async {
    store = Store(MemoryRepository(sampleData(now)), now: () => now);
    phone = FakeSteps();
    await pumpEventQueue();
  });

  group('step targets', () {
    test('are kept with the plan, and old plans have none', () {
      final t = Target.fromJson(walkTarget.toJson());
      expect(t, walkTarget);
      expect(Target.fromJson({'sets': 3, 'reps': 8, 'kg': 0, 'rest': 60}).steps, 0);
      expect(walkTarget.copyWith(steps: 3000).steps, 3000);
      expect(walkTarget == walkTarget.copyWith(steps: 1), isFalse);
    });

    test('show in the plan only for exercises that count steps', () {
      expect(
        describeTarget(walkTarget, timed: true, countsSteps: true),
        '1 set of 600 sec · 2,000 steps',
      );
      expect(describeTarget(walkTarget, timed: true), '1 set of 600 sec');
    });

    test('walking from the library counts steps, even saved before', () {
      final old = Exercise(id: 'x', name: 'Walking').toJson()
        ..remove('countsSteps');
      expect(Exercise.fromJson(old).countsSteps, isTrue);
      final lunge = Exercise(id: 'y', name: 'Walking lunge').toJson()
        ..remove('countsSteps');
      expect(Exercise.fromJson(lunge).countsSteps, isFalse);
    });

    test('are copied into the workout, with the steps walked', () async {
      await walkFirst();
      expect(walk().countsSteps, isTrue);
      expect(walk().target.steps, 2000);
      store.addSteps(workout(), walk(), 150);
      final saved = Workout.fromJson(workout().toJson());
      expect(saved.items.first.steps, 150);
      expect(describeSteps(saved.items.first), '150 of 2,000 steps');
      expect(saved.steps, 150);
    });

    test('a workout saved before steps were counted still reads', () {
      final json = WorkoutItem(
        id: 'a',
        exerciseId: 'squat',
        name: 'Squat',
        timed: false,
        target: const Target(),
      ).toJson()..remove('steps')..remove('countsSteps');
      final item = WorkoutItem.fromJson(json);
      expect(item.steps, 0);
      expect(item.countsSteps, isFalse);
    });

    test('steps only go on exercises that count them', () async {
      await walkFirst();
      final squat = workout().items.firstWhere((i) => i.id != 'walk1');
      store.addSteps(workout(), squat, 100);
      expect(squat.steps, 0);
    });
  });

  group('the phone counts steps', () {
    late StepTracker tracker;

    Future<StepTracker> track() async {
      tracker = StepTracker(
        store,
        'samuel',
        source: phone,
        saveEvery: const Duration(milliseconds: 5),
      );
      addTearDown(tracker.dispose);
      await pumpEventQueue();
      return tracker;
    }

    Future<void> waitForSave() =>
        Future<void>.delayed(const Duration(milliseconds: 20));

    test('from the start of the walk, and saves them', () async {
      await walkFirst();
      await track();
      expect(tracker.state, StepsState.counting);
      phone.walkTo(51200);
      await pumpEventQueue();
      expect(tracker.unsavedFor(walk()), 0, reason: 'steps before the walk');
      phone.walkTo(51320);
      phone.walkTo(51400);
      await pumpEventQueue();
      expect(tracker.unsavedFor(walk()), 200);
      expect(walk().steps, 0);
      await waitForSave();
      expect(walk().steps, 200);
      expect(tracker.unsavedFor(walk()), 0);
    });

    test('only while the walk is the exercise under way', () async {
      await track();
      expect(tracker.state, StepsState.notNeeded);
      await walkFirst();
      expect(tracker.state, StepsState.counting);
      phone.walkTo(100);
      phone.walkTo(400);
      await pumpEventQueue();
      store.setDone(workout());
      await pumpEventQueue();
      expect(workout().currentItem.id, isNot('walk1'));
      expect(walk().steps, 300, reason: 'saved when the walk ended');
      expect(tracker.state, StepsState.notNeeded);
      phone.walkTo(900);
      await waitForSave();
      expect(walk().steps, 300);
    });

    test('not during a rest', () async {
      await walkFirst();
      await track();
      phone.walkTo(100);
      workout().restUntil = now.add(const Duration(seconds: 30));
      phone.walkTo(160);
      await waitForSave();
      expect(walk().steps, 0);
      workout().restUntil = null;
      phone.walkTo(200);
      await waitForSave();
      expect(walk().steps, 40);
    });

    test('after the phone restarts, from zero again', () async {
      await walkFirst();
      await track();
      phone.walkTo(9000);
      phone.walkTo(9100);
      phone.walkTo(30);
      await waitForSave();
      expect(walk().steps, 130);
    });

    test('once the client allows it', () async {
      phone.allows = false;
      await walkFirst();
      await track();
      expect(tracker.state, StepsState.notAllowed);
      expect(phone.asked, 0, reason: 'nobody is asked before they choose');
      phone.answer = false;
      await tracker.ask();
      expect(tracker.state, StepsState.refused);
      phone.answer = true;
      await tracker.ask();
      expect(tracker.state, StepsState.counting);
      expect(phone.asked, 2);
    });

    test('not on a phone without a step counter', () async {
      phone.has = false;
      await walkFirst();
      await track();
      expect(tracker.state, StepsState.unavailable);
    });
  });

  testWidgets('the client sees their steps toward the target', (tester) async {
    store = Store(MemoryRepository(sampleData(now)), now: () => now);
    phone = FakeSteps(allows: false);
    await tester.pump();
    addWalk();
    // Tall enough that the whole workout fits above the tabs.
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(
      MaterialApp(
        home: StoreScope(
          store: store,
          child: ClientShell(clientId: 'samuel', steps: phone),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('Walking'), findsWidgets);
    expect(find.text('0 of 2,000 steps'), findsOneWidget);
    await tester.tap(find.text('Count my steps'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Count my steps'), findsNothing);
    expect(find.text('0 of 2,000 steps'), findsOneWidget);
    phone.walkTo(1000);
    phone.walkTo(3100);
    await tester.pump();
    await tester.pump();
    expect(find.text('2,100 of 2,000 steps'), findsOneWidget);
    expect(find.text('Step target reached. Press Set done.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    expect(walk().steps, 2100, reason: 'saved when the screen closed');
  });
}
