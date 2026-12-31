import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:gym_coach/exercise_library.dart';
import 'package:gym_coach/models.dart';
import 'package:gym_coach/widgets/figures.dart';
import 'package:gym_coach/repository.dart';
import 'package:gym_coach/sample_data.dart';
import 'package:gym_coach/store.dart';

void main() {
  var now = DateTime(2026, 12, 22, 18);
  late MemoryRepository repo;
  late Store store;

  setUp(() async {
    now = DateTime(2026, 12, 22, 18);
    repo = MemoryRepository(sampleData(now));
    store = Store(repo, now: () => now);
    await pumpEventQueue();
  });

  Client startedOn(DateTime d) => Client(id: 'x', name: 'X', startDate: d);

  group('week and month from the start date', () {
    void check(DateTime start, DateTime day, String label, Stage stage) {
      final c = startedOn(start);
      expect(c.timeInOn(day), label);
      expect(c.stageOn(day), stage);
    }

    test('weeks in the first month, then months', () {
      final s = DateTime(2026, 9, 10);
      check(s, DateTime(2026, 9, 10), 'Week 1', Stage.week1);
      check(s, DateTime(2026, 9, 16), 'Week 1', Stage.week1);
      check(s, DateTime(2026, 9, 17), 'Week 2', Stage.weeks2to4);
      check(s, DateTime(2026, 10, 9), 'Week 5', Stage.weeks2to4);
      check(s, DateTime(2026, 10, 10), 'Month 2', Stage.month2);
      check(s, DateTime(2026, 11, 10), 'Month 3', Stage.month3);
    });
    test('starting on the 31st', () {
      check(
        DateTime(2027, 1, 31),
        DateTime(2027, 2, 28),
        'Month 2',
        Stage.month2,
      );
    });
    test('before the start date', () {
      expect(
        startedOn(DateTime(2026, 9, 10)).timeInOn(DateTime(2026, 9, 9)),
        'Not started',
      );
    });
  });

  test('two clients doing the same exercise keep their own reps', () async {
    store.checkIn(store.client('samuel')!);
    int reps(String id) => store
        .todaysWorkout(id)!
        .items
        .firstWhere((i) => i.exerciseId == 'squat')
        .target
        .reps;
    expect(reps('samuel'), 3);
    expect(reps('faith'), 20);
  });

  test('marking sets moves through the workout to the end', () async {
    store.checkIn(store.client('samuel')!);
    Workout w() => store.todaysWorkout('samuel')!;
    store.setDone(w());
    expect(w().currentItem.done, 1);
    expect(w().restUntil, now.add(const Duration(seconds: 45)));
    store.setDone(w());
    expect(w().current, 1);
    while (!w().finished) {
      store.setDone(w());
    }
    expect(w().setsDone, w().setsTotal);
    expect(store.board.last.id, w().id);

    store.undoSet(w(), w().items.last);
    expect(w().finished, isFalse);
    expect(w().currentItem, w().items.last);
  });

  test('an exercise that was skipped comes back before the end', () async {
    store.checkIn(store.client('samuel')!);
    Workout w() => store.todaysWorkout('samuel')!;
    store.switchTo(w(), w().items.last);
    store.setDone(w());
    store.setDone(w());
    expect(w().current, 0);
  });

  test('a change for one client leaves the plan and others alone', () async {
    Client samuel() => store.client('samuel')!;
    final squat = store.plan('starter')!.days.first.items[1];
    store.setOverride(samuel(), squat, squat.target.copyWith(reps: 5));
    expect(store.targetFor(samuel(), squat).reps, 5);
    expect(store.targetFor(store.client('dennis')!, squat).reps, 3);
    store.setOverride(samuel(), squat, null);
    expect(samuel().overrides, isEmpty);
  });

  test('editing a plan does not change a workout under way', () async {
    final p = store.plan('starter')!;
    p.days.first.items[1].target = const Target(reps: 12);
    store.savePlan(p);
    expect(store.todaysWorkout('brian')!.items[1].target.reps, 3);
  });

  test(
    "changing today's sets keeps finished sets and the right exercise",
    () async {
      Workout w() => store.todaysWorkout('faith')!;
      final squat = w().currentItem;
      expect(squat.done, 2);
      store.changeToday(w(), squat, squat.target.copyWith(sets: 1));
      expect(w().items[1].target.sets, 2);
      expect(w().currentItem.exerciseId, 'backsquat');
    },
  );

  test('plan days are taken in turn, whatever the calendar says', () async {
    final faith = store.client('faith')!;
    now = now.add(const Duration(days: 9));
    expect(store.board, isEmpty);
    expect(store.nextDay(faith)!.name, 'Push and pull');
    store.checkIn(faith);
    store.setDone(store.todaysWorkout('faith')!);
    now = now.add(const Duration(days: 1));
    expect(store.nextDay(faith)!.name, 'Legs and core');
  });

  test('a day ticked as done later counts as a finished workout', () {
    final faith = store.client('faith')!;
    now = now.add(const Duration(days: 9));
    final before = store.workoutsDone('faith');
    expect(store.nextDay(faith)!.name, 'Push and pull');
    // They did the other day today.
    expect(store.canMarkDone(faith, 0), isTrue);
    store.markDayDone(faith, 0);

    final w = store.todaysWorkout('faith')!;
    expect(w.dayName, 'Legs and core');
    expect(w.finished, isTrue);
    expect(w.markedDone, isTrue);
    expect(w.setsDone, w.setsTotal);
    expect(store.board, [w]);
    expect(store.workoutsDone('faith'), before + 1);
    expect(store.lastDone(faith, 0), now);
    expect(store.canMarkDone(faith, 0), isFalse);
    expect(store.canMarkDone(faith, 1), isFalse);

    now = now.add(const Duration(days: 1));
    expect(store.nextDay(faith)!.name, 'Push and pull');
  });

  test('ticking a workout started in the app finishes that one only', () {
    final kevin = store.client('kevin')!;
    final started = store.todaysWorkout('kevin')!;
    expect(started.finished, isFalse);
    expect(store.canMarkDone(kevin, 1), isFalse);
    store.markDayDone(kevin, 1);
    expect(store.todaysWorkout('kevin')!.finished, isFalse);

    store.markDayDone(kevin, 0);
    final w = store.todaysWorkout('kevin')!;
    expect(w.id, started.id);
    expect(w.finished, isTrue);
    expect(w.restUntil, isNull);
    expect(w.items.every((i) => i.complete), isTrue);
    // Firestore won't let a client add the field to a workout they started.
    expect(w.markedDone, isFalse);
    expect(w.toJson().containsKey('markedDone'), isFalse);
  });

  test('checking in twice, or without a plan, adds nothing', () async {
    final before = store.board.length;
    store.checkIn(store.client('faith')!);
    store.checkIn(store.client('grace')!);
    expect(store.board.length, before);
  });

  test('flags a client whose plan is for another stage', () {
    expect(store.planMismatch(store.client('samuel')!), isNotNull);
    expect(store.planMismatch(store.client('faith')!), isNull);
  });

  test('everything is there after closing and opening the app', () async {
    Workout w() => store.todaysWorkout('brian')!;
    store.setDone(w());
    final again = Store(repo, now: () => now);
    await pumpEventQueue();
    expect(again.todaysWorkout('brian')!.toJson(), w().toJson());
    expect(again.clients.length, 10);
  });

  test("a client's menu follows the day of the week, in meal order", () {
    final food = store.foodPlan('brian')!;
    final tuesday = food.mealsOn(DateTime(2026, 12, 22));
    final wednesday = food.mealsOn(DateTime(2026, 12, 23));
    expect(tuesday.map((m) => m.time), MealTime.values);
    expect(tuesday[2].food, startsWith('Rice'));
    expect(wednesday[2].food, startsWith('Githeri'));
  });

  test("copied food can be changed without touching the original", () async {
    store.copyFood(from: 'brian', to: 'joy');
    store.updateFood('joy', (p) => p.meals.clear());
    await pumpEventQueue();
    expect(store.foodPlan('joy')!.calories, 2200);
    expect(store.foodPlan('joy')!.meals, isEmpty);
    expect(store.foodPlan('brian')!.meals, hasLength(6));
  });

  test('deleting a client deletes their food plan', () {
    store.deleteClient(store.client('brian')!);
    expect(store.foodPlan('brian'), isNull);
    expect(repo.everything['foodPlans'], hasLength(1));
  });

  test('numbers are easy to read', () {
    expect(formatNumber(950), '950');
    expect(formatNumber(2200), '2,200');
    expect(formatNumber(12000), '12,000');
  });

  test('a change refused after closing is passed on', () async {
    var refused = 0;
    final answer = Completer<void>();
    final closing = Store(
      _RefusingRepository(sampleData(now), answer.future),
      now: () => now,
      onRefusedLate: () => refused++,
    );
    await pumpEventQueue();
    closing.saveClient(closing.clients.first);
    closing.dispose();
    answer.completeError('locked');
    await pumpEventQueue();
    expect(refused, 1);
  });

  group('exercise library', () {
    List<String> search(String typed) => [
      for (final e in library)
        if (e.matches(typed)) e.name,
    ];

    test('has no name twice, and uses every animation', () {
      expect({for (final e in library) e.name}, hasLength(library.length));
      expect({for (final e in library) e.move}, Move.values.toSet());
      expect(figures.keys.toSet(), Move.values.toSet());
    });

    test('is searched the way people type', () {
      for (final typed in ['pushup', 'push up', 'Push-ups', 'press up']) {
        expect(search(typed), contains('Push-up'), reason: typed);
      }
      expect(search('rdl'), ['Romanian deadlift']);
      expect(search('dumbbell chest'), contains('Dumbbell bench press'));
      expect(search('zzz'), isEmpty);
      expect(search(''), hasLength(library.length));
    });

    test('gives its animation to exercises saved without one', () {
      Move? saved(String name) =>
          Exercise.fromJson(Exercise(id: 'x', name: name).toJson()).move;
      expect(saved('burpees'), Move.burpee);
      expect(saved('Tyre flip'), isNull);
      expect(store.exercises.where((e) => e.move == null), isEmpty);
    });
  });

  group('exercise videos unlock', () {
    Set<String> inPlan(String id) => {
      for (final d in store.plan(id)!.days)
        for (final i in d.items) i.exerciseId,
    };

    test('with the plan, and stay open after moving on', () {
      final c = startedOn(now);
      store.assignPlan(c, 'starter');
      final first = inPlan('starter');
      expect(store.client('x')!.unlocked, first);

      final next = store.plans.firstWhere((p) => p.id != 'starter').id;
      store.assignPlan(c, next);
      expect(store.client('x')!.unlocked, first.union(inPlan(next)));
    });

    test('when an exercise is added to a plan someone is on', () {
      store.assignPlan(startedOn(now), 'starter');
      store.saveExercise(Exercise(id: 'new', name: 'Burpees'));
      expect(store.client('x')!.unlocked, isNot(contains('new')));
      store.updatePlan(
        'starter',
        (p) => p.days.first.items.add(
          PlanItem(id: 'i', exerciseId: 'new', target: const Target()),
        ),
      );
      expect(store.client('x')!.unlocked, contains('new'));
    });

    test('for clients who had their plan before videos existed', () {
      final brian = store.client('brian')!;
      expect(brian.unlocked, isEmpty);
      final e = store.exercise(inPlan(brian.planId!).first)!;
      store.saveExercise(e..videoPath = 'somewhere');
      expect(store.client('brian')!.unlocked, contains(e.id));
    });
  });

  group('monthly payments', () {
    Client paid(DateTime due) {
      store.setDueDate(startedOn(now), due);
      return store.client('x')!;
    }

    test('the due day itself is still paid for', () {
      final c = paid(DateTime(2027, 1, 10));
      expect(c.paidOn(DateTime(2027, 1, 10, 23, 59)), isTrue);
      expect(c.paidOn(DateTime(2027, 1, 11)), isFalse);
      expect(Client.fromJson(c.toJson()).dueDate, DateTime(2027, 1, 10));
    });

    test('paying early keeps the days left, paying late starts today', () {
      store.markMonthPaid(paid(DateTime(2026, 12, 25)));
      expect(store.client('x')!.dueDate, DateTime(2027, 1, 25));
      store.markMonthPaid(paid(DateTime(2026, 12, 1)));
      expect(store.client('x')!.dueDate, DateTime(2027, 1, 22));
    });

    test('a month from the 31st ends on the last day', () {
      expect(monthAfter(DateTime(2027, 1, 31)), DateTime(2027, 2, 28));
      expect(monthAfter(DateTime(2026, 12, 31)), DateTime(2027, 1, 31));
    });
  });
}

/// Answers every change with [answer].
class _RefusingRepository extends MemoryRepository {
  _RefusingRepository(super.data, this.answer);
  final Future<void> answer;

  @override
  Future<void> put(String collection, String id, Json record) => answer;
}
