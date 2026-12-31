import 'dart:async';
import 'dart:math';

import 'package:flutter/widgets.dart';

import 'models.dart';
import 'report.dart';
import 'repository.dart';
import 'sample_data.dart';
import 'video_queue.dart';
import 'videos.dart';

/// Holds the data on screen and the rules for changing it.
class Store extends ChangeNotifier {
  Store(
    this._repo, {
    DateTime Function()? now,
    this.videos,
    this.onRefusedLate,
    VideoQueue Function(Videos, void Function(String, String))? queue,
  }) : now = now ?? DateTime.now {
    if (videos case final v?) {
      waitingVideos = queue == null
          ? VideoQueue(v, onSent: _videoSent)
          : queue(v, _videoSent);
    }
    _sub = _repo.watch().listen(
      _onSnapshot,
      onError: (Object e, StackTrace s) {
        report('Loading', e, s);
        problem = "Can't load the gym's data.";
        notifyListeners();
      },
    );
  }

  final Repository _repo;
  final DateTime Function() now;

  /// Null in the trial, where there is nowhere to keep them.
  final Videos? videos;

  /// Called when a change is refused after this was closed.
  final VoidCallback? onRefusedLate;
  bool _closed = false;

  /// New clips on their way to [videos].
  VideoQueue? waitingVideos;

  final Map<String, Client> _clients = {};
  final Map<String, Exercise> _exercises = {};
  final Map<String, Plan> _plans = {};
  final Map<String, Workout> _workouts = {};
  final Map<String, FoodPlan> _foodPlans = {};

  static final _random = Random();
  String newId() =>
      '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}'
      '${_random.nextInt(1 << 30).toRadixString(36)}';

  late final StreamSubscription<Snapshot> _sub;
  final Set<String> _arrived = {};

  /// True once every collection has arrived for the first time.
  bool get ready => _arrived.length == collections.length;

  /// Set when the data can't be read or a change was refused.
  String? problem;

  void _onSnapshot(Snapshot s) {
    void fill<T>(Map<String, T> into, T Function(Json) parse) => into
      ..clear()
      ..addAll({for (final r in s.records) r['id'] as String: parse(r)});

    switch (s.collection) {
      case 'clients':
        fill(_clients, Client.fromJson);
      case 'exercises':
        fill(_exercises, Exercise.fromJson);
      case 'plans':
        fill(_plans, Plan.fromJson);
      case 'workouts':
        fill(_workouts, Workout.fromJson);
      case 'foodPlans':
        fill(_foodPlans, FoodPlan.fromJson);
    }
    _arrived.add(s.collection);
    notifyListeners();
    if (ready) waitingVideos?.start();
  }

  @override
  void dispose() {
    _closed = true;
    _sub.cancel();
    waitingVideos?.dispose();
    super.dispose();
  }

  // Changes show on screen at once and are sent in the background. Without a
  // connection Firestore holds them until there is one, so nothing here waits
  // for the answer.
  void _put(String collection, String id, Json record) {
    notifyListeners();
    _send(_repo.put(collection, id, record));
  }

  void _remove(String collection, String id) {
    notifyListeners();
    _send(_repo.remove(collection, id));
  }

  void _send(Future<void> change) => unawaited(
    change.catchError((Object e, StackTrace s) {
      if (_closed) return onRefusedLate?.call();
      report('Saving', e, s);
      problem = "A change couldn't be saved.";
      notifyListeners();
    }),
  );

  void clearProblem() {
    problem = null;
    notifyListeners();
  }

  // Reading

  static int _byName(String a, String b) =>
      a.toLowerCase().compareTo(b.toLowerCase());

  List<Client> get clients =>
      _clients.values.toList()..sort((a, b) => _byName(a.name, b.name));
  List<Exercise> get exercises =>
      _exercises.values.toList()..sort((a, b) => _byName(a.name, b.name));
  List<Plan> get plans => _plans.values.toList()
    ..sort((a, b) {
      final byStage = a.stage.index.compareTo(b.stage.index);
      return byStage != 0 ? byStage : _byName(a.name, b.name);
    });

  Client? client(String? id) => _clients[id];
  Exercise? exercise(String? id) => _exercises[id];
  Plan? plan(String? id) => _plans[id];
  Workout? workout(String? id) => _workouts[id];

  /// Null until the instructor has written something for this client.
  FoodPlan? foodPlan(String clientId) => _foodPlans[clientId];

  /// Today's workouts in the order people checked in, finished ones last.
  /// Rows don't move while people train, so the instructor can find a client
  /// by position.
  List<Workout> get board {
    final today =
        _workouts.values
            .where((w) => dateOnly(w.startedAt) == dateOnly(now()))
            .toList()
          ..sort((a, b) => a.startedAt.compareTo(b.startedAt));
    return [
      ...today.where((w) => !w.finished),
      ...today.where((w) => w.finished),
    ];
  }

  /// What the gym did in the last 30 days. A workout nobody marked a set in
  /// isn't counted.
  ({int sessions, int clients, int sets}) get lastMonth {
    final from = now().subtract(const Duration(days: 30));
    final done = _workouts.values.where(
      (w) => w.setsDone > 0 && w.startedAt.isAfter(from),
    );
    return (
      sessions: done.length,
      clients: {for (final w in done) w.clientId}.length,
      sets: done.fold(0, (n, w) => n + w.setsDone),
    );
  }

  /// How many workouts this client has done, counting only those with a set
  /// marked, as [lastMonth] does. A client's own login holds all of theirs.
  int workoutsDone(String clientId) => _workouts.values
      .where((w) => w.clientId == clientId && w.setsDone > 0)
      .length;

  Workout? todaysWorkout(String clientId) =>
      board.where((w) => w.clientId == clientId).firstOrNull;

  Target targetFor(Client c, PlanItem item) =>
      c.overrides[item.id] ?? item.target;

  /// The plan day this client does next: the one after their last workout, so
  /// missing a session never skips a day.
  PlanDay? nextDay(Client c) {
    final i = nextDayIndex(c);
    return i == null ? null : planDays(c)[i];
  }

  /// Every day of the client's plan that has exercises, in the order they do
  /// them. A workout's [Workout.dayIndex] counts in this list.
  List<PlanDay> planDays(Client c) => [
    ...?plan(c.planId)?.days.where((d) => d.items.isNotEmpty),
  ];

  int? nextDayIndex(Client c) {
    final days = planDays(c);
    if (days.isEmpty) return null;
    final last = _lastWorkout(c);
    return last == null ? 0 : (last.dayIndex + 1) % days.length;
  }

  /// The client's latest workout on their current plan with a set marked,
  /// or on one day of it.
  Workout? _lastWorkout(Client c, {int? dayIndex}) {
    Workout? last;
    for (final w in _workouts.values) {
      if (w.clientId == c.id &&
          w.planId == c.planId &&
          w.setsDone > 0 &&
          (dayIndex == null || w.dayIndex == dayIndex) &&
          (last == null || w.startedAt.isAfter(last.startedAt))) {
        last = w;
      }
    }
    return last;
  }

  /// When the client last did this day of their plan. A client's own login
  /// holds all their workouts, the instructor's the last five weeks.
  DateTime? lastDone(Client c, int dayIndex) =>
      _lastWorkout(c, dayIndex: dayIndex)?.startedAt;

  /// Set when the client has moved into a stage their plan wasn't written for.
  String? planMismatch(Client c) {
    final p = plan(c.planId);
    if (p == null || p.stage == c.stageOn(now())) return null;
    return '${c.timeInOn(now())}, but on a plan for '
        '${p.stage.label.replaceFirst('W', 'w').replaceFirst('M', 'm')}';
  }

  List<Plan> plansUsing(Exercise e) => plans
      .where((p) => p.days.any((d) => d.items.any((i) => i.exerciseId == e.id)))
      .toList();

  List<Client> clientsOn(Plan p) =>
      clients.where((c) => c.planId == p.id).toList();

  // Changing
  //
  // Another phone may have replaced a record since the screen was drawn, so
  // every change starts from the copy held here, not the one passed in.

  void saveClient(Client c) {
    _clients[c.id] = c;
    c.unlocked.addAll(_exercisesIn(plan(c.planId)));
    _put('clients', c.id, c.toJson());
  }

  static Set<String> _exercisesIn(Plan? p) => {
    for (final d in p?.days ?? const <PlanDay>[])
      for (final i in d.items) i.exerciseId,
  };

  /// Opens a changed plan's exercise videos to the clients who are on it.
  void _unlockFor(Plan p) {
    final exercises = _exercisesIn(p);
    for (final c in clientsOn(p)) {
      if (!c.unlocked.containsAll(exercises)) saveClient(c);
    }
  }

  void assignPlan(Client client, String? planId) {
    final c = _clients[client.id] ?? client;
    if (c.planId != planId) {
      c.planId = planId;
      c.overrides.clear();
    }
    saveClient(c);
  }

  /// Adds a month. Paying early doesn't lose days, and paying late counts from
  /// today.
  void markMonthPaid(Client client) {
    final c = _clients[client.id] ?? client;
    setDueDate(c, monthAfter(c.paidOn(now()) ? c.dueDate! : dateOnly(now())));
  }

  void setDueDate(Client client, DateTime? day) {
    saveClient((_clients[client.id] ?? client)..dueDate = day);
  }

  void setInviteCode(Client client, String code) {
    saveClient((_clients[client.id] ?? client)..inviteCode = code);
  }

  /// Passing null puts the client back on the plan's own numbers.
  void setOverride(Client client, PlanItem item, Target? target) {
    final c = _clients[client.id] ?? client;
    if (target == null || target == item.target) {
      c.overrides.remove(item.id);
    } else {
      c.overrides[item.id] = target;
    }
    saveClient(c);
  }

  void deleteClient(Client c) {
    final logs = _workouts.values.where((w) => w.clientId == c.id).toList();
    _clients.remove(c.id);
    if (_foodPlans.remove(c.id) != null) _remove('foodPlans', c.id);
    for (final w in logs) {
      _workouts.remove(w.id);
    }
    _remove('clients', c.id);
    for (final w in logs) {
      _remove('workouts', w.id);
    }
  }

  void updateFood(String clientId, void Function(FoodPlan plan) change) {
    final p = _foodPlans[clientId] ??= FoodPlan(id: clientId);
    change(p);
    _put('foodPlans', clientId, p.toJson());
  }

  /// Copies the meals, target and advice. Later changes to one client's food
  /// don't touch the other's.
  void copyFood({required String from, required String to}) {
    final source = _foodPlans[from];
    if (source == null) return;
    _foodPlans[to] = FoodPlan.fromJson({...source.toJson(), 'id': to});
    _put('foodPlans', to, _foodPlans[to]!.toJson());
  }

  void saveExercise(Exercise e) {
    _exercises[e.id] = e;
    _put('exercises', e.id, e.toJson());
    // Clients who got their plan before videos existed have nothing unlocked.
    if (e.videoPath.isNotEmpty) plansUsing(e).forEach(_unlockFor);
  }

  void deleteExercise(Exercise e) {
    _exercises.remove(e.id);
    _remove('exercises', e.id);
    if (e.videoPath.isNotEmpty) removeVideo(e.videoPath);
    waitingVideos?.remove(e.id);
  }

  void _videoSent(String exerciseId, String path) {
    final e = _exercises[exerciseId];
    if (e == null) return removeVideo(path);
    final before = e.videoPath;
    saveExercise(e..videoPath = path);
    if (before.isNotEmpty) removeVideo(before);
  }

  /// A file left behind only costs a little space, so this fails quietly.
  void removeVideo(String path) => unawaited(
    videos?.remove(path).catchError((Object e, StackTrace s) {
      report('Removing a video', e, s);
    }),
  );

  void savePlan(Plan p) {
    _plans[p.id] = p;
    _put('plans', p.id, p.toJson());
    _unlockFor(p);
  }

  void updatePlan(String id, void Function(Plan plan) change) {
    final p = _plans[id];
    if (p == null) return;
    change(p);
    savePlan(p);
  }

  void deletePlan(Plan p) {
    _plans.remove(p.id);
    _remove('plans', p.id);
  }

  /// Four example plans and their exercises, for a gym that has none.
  void addStarterPlans() {
    final data = sampleData(now());
    for (final e in data['exercises']!) {
      saveExercise(Exercise.fromJson(e));
    }
    for (final p in data['plans']!) {
      savePlan(Plan.fromJson(p));
    }
  }

  // The session

  void _saveWorkout(Workout w) {
    _workouts[w.id] = w;
    _put('workouts', w.id, w.toJson());
  }

  /// Puts the client on the board with today's exercises. Does nothing when
  /// they are already there or have no plan.
  void checkIn(Client c) {
    final i = nextDayIndex(c);
    if (i == null || todaysWorkout(c.id) != null) return;
    _saveWorkout(_newWorkout(c, i));
  }

  Workout _newWorkout(Client c, int dayIndex, {bool markedDone = false}) {
    final day = planDays(c)[dayIndex];
    final today = now();
    // One id per client per day, so the instructor and the client tapping at
    // the same moment can't make two workouts.
    final id =
        '${today.year}-${today.month.toString().padLeft(2, '0')}-'
        '${today.day.toString().padLeft(2, '0')}-${c.id}';
    return Workout(
      id: id,
      clientId: c.id,
      planId: c.planId!,
      dayIndex: dayIndex,
      dayName: day.name,
      startedAt: today,
      markedDone: markedDone,
      items: [
        for (final i in day.items)
          WorkoutItem(
            id: i.id,
            exerciseId: i.exerciseId,
            name: exercise(i.exerciseId)?.name ?? 'Exercise',
            timed: exercise(i.exerciseId)?.timed ?? false,
            countsSteps: exercise(i.exerciseId)?.countsSteps ?? false,
            target: targetFor(c, i),
          ),
      ],
    );
  }

  /// Which days of their plan the client can tick as done today: any day
  /// before they start one, then only the one they started, until it is
  /// finished. Firestore lets a client change a workout's sets but not its
  /// day, and there is one workout per client per day.
  bool canMarkDone(Client c, int dayIndex) {
    if (dayIndex < 0 || dayIndex >= planDays(c).length) return false;
    final w = todaysWorkout(c.id);
    return w == null || (!w.finished && w.dayIndex == dayIndex);
  }

  /// For a client who trained but didn't press Set done in the app: records
  /// that day of their plan as done today with every set finished. It counts
  /// like any finished workout, for the board, milestones and which day comes
  /// next.
  void markDayDone(Client c, int dayIndex) {
    if (!canMarkDone(c, dayIndex)) return;
    final w = switch (todaysWorkout(c.id)) {
      final started? => _workouts[started.id]!,
      null => _newWorkout(c, dayIndex, markedDone: true),
    };
    for (final item in w.items) {
      if (item.done < item.target.sets) item.done = item.target.sets;
    }
    w.restUntil = null;
    w.finishedAt ??= now();
    _saveWorkout(w);
  }

  void removeFromBoard(Workout w) {
    _workouts.remove(w.id);
    _remove('workouts', w.id);
  }

  WorkoutItem? _itemIn(Workout w, WorkoutItem item) =>
      w.items.where((i) => i.id == item.id).firstOrNull;

  void setDone(Workout workout) {
    final w = _workouts[workout.id];
    if (w == null || w.finished || w.currentItem.complete) return;
    final item = w.currentItem;
    item.done++;
    w.restUntil = null;
    if (w.items.every((i) => i.complete)) {
      w.finishedAt = now();
    } else {
      if (item.target.rest > 0) {
        w.restUntil = now().add(Duration(seconds: item.target.rest));
      }
      if (item.complete) _moveToNextOpen(w);
    }
    _saveWorkout(w);
  }

  void _moveToNextOpen(Workout w) {
    for (var step = 1; step <= w.items.length; step++) {
      final i = (w.current + step) % w.items.length;
      if (!w.items[i].complete) {
        w.current = i;
        return;
      }
    }
  }

  /// Takes back the last set of one exercise and returns to it.
  void undoSet(Workout workout, WorkoutItem target) {
    final w = _workouts[workout.id];
    final item = w == null ? null : _itemIn(w, target);
    if (w == null || item == null || item.done == 0) return;
    item.done--;
    w.current = w.items.indexOf(item);
    w.restUntil = null;
    w.finishedAt = null;
    _saveWorkout(w);
  }

  /// Jumps to another exercise, for when the equipment is taken.
  void switchTo(Workout workout, WorkoutItem target) {
    final w = _workouts[workout.id];
    final item = w == null ? null : _itemIn(w, target);
    if (w == null || item == null || item.complete || w.finished) return;
    w.current = w.items.indexOf(item);
    w.restUntil = null;
    _saveWorkout(w);
  }

  void endRest(Workout workout) {
    final w = _workouts[workout.id];
    if (w == null) return;
    w.restUntil = null;
    _saveWorkout(w);
  }

  /// Changes one exercise for today only.
  void changeToday(Workout workout, WorkoutItem changed, Target target) {
    final w = _workouts[workout.id];
    final item = w == null ? null : _itemIn(w, changed);
    if (w == null || item == null) return;
    // Sets already done can't be taken away by lowering the target.
    item.target = target.copyWith(sets: max(target.sets, max(1, item.done)));
    if (w.items.every((i) => i.complete)) {
      w.finishedAt ??= now();
      w.restUntil = null;
    } else {
      w.finishedAt = null;
      if (w.currentItem.complete) _moveToNextOpen(w);
    }
    _saveWorkout(w);
  }

  /// Adds steps the client's phone counted during a walking exercise. They
  /// may arrive just after the client has moved on, so they still count then.
  void addSteps(Workout workout, WorkoutItem walked, int steps) {
    final w = _workouts[workout.id];
    final item = w == null ? null : _itemIn(w, walked);
    // A tracker may save its last steps after a new store took this one's
    // place.
    if (_closed) return;
    if (w == null || item == null || steps <= 0 || !item.countsSteps) return;
    item.steps += steps;
    _saveWorkout(w);
  }

  void finish(Workout workout) {
    final w = _workouts[workout.id];
    if (w == null) return;
    w.finishedAt = now();
    w.restUntil = null;
    _saveWorkout(w);
  }
}

class StoreScope extends InheritedNotifier<Store> {
  const StoreScope({super.key, required Store store, required super.child})
    : super(notifier: store);

  static Store of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<StoreScope>()!.notifier!;
}
