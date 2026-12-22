import 'dart:math';

import 'package:flutter/widgets.dart';

import 'models.dart';
import 'repository.dart';
import 'sample_data.dart';

/// Holds the data on screen and the rules for changing it.
class Store extends ChangeNotifier {
  Store(this._repo, {DateTime Function()? now}) : now = now ?? DateTime.now;

  final Repository _repo;
  final DateTime Function() now;

  final Map<String, Client> _clients = {};
  final Map<String, Exercise> _exercises = {};
  final Map<String, Plan> _plans = {};
  final Map<String, Workout> _workouts = {};

  static final _random = Random();
  String newId() =>
      '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}'
      '${_random.nextInt(1 << 30).toRadixString(36)}';

  Future<void> load({bool withSamples = true}) async {
    var data = await _repo.load();
    if (data.isEmpty && withSamples) {
      data = sampleData(now());
      await _repo.replaceAll(data);
    }
    _read(data);
  }

  Future<void> resetSamples() async {
    final data = sampleData(now());
    _read(data);
    await _repo.replaceAll(data);
  }

  void _read(Map<String, List<Json>> data) {
    void fill<T>(Map<String, T> into, String name, T Function(Json) parse) {
      into
        ..clear()
        ..addAll({
          for (final r in data[name] ?? const <Json>[])
            r['id'] as String: parse(r),
        });
    }

    fill(_clients, 'clients', Client.fromJson);
    fill(_exercises, 'exercises', Exercise.fromJson);
    fill(_plans, 'plans', Plan.fromJson);
    fill(_workouts, 'workouts', Workout.fromJson);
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

  Workout? todaysWorkout(String clientId) =>
      board.where((w) => w.clientId == clientId).firstOrNull;

  Target targetFor(Client c, PlanItem item) =>
      c.overrides[item.id] ?? item.target;

  /// The plan day this client does next. Days are taken in turn by workouts
  /// done, so missing a session never skips a day.
  PlanDay? nextDay(Client c) {
    final p = plan(c.planId);
    if (p == null) return null;
    final days = p.days.where((d) => d.items.isNotEmpty).toList();
    if (days.isEmpty) return null;
    final done = _workouts.values
        .where((w) => w.clientId == c.id && w.planId == p.id && w.setsDone > 0)
        .length;
    return days[done % days.length];
  }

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

  Future<void> saveClient(Client c) {
    _clients[c.id] = c;
    notifyListeners();
    return _repo.put('clients', c.id, c.toJson());
  }

  Future<void> assignPlan(Client c, String? planId) {
    if (c.planId != planId) {
      c.planId = planId;
      c.overrides.clear();
    }
    return saveClient(c);
  }

  /// Passing null puts the client back on the plan's own numbers.
  Future<void> setOverride(Client c, PlanItem item, Target? target) {
    if (target == null || target == item.target) {
      c.overrides.remove(item.id);
    } else {
      c.overrides[item.id] = target;
    }
    return saveClient(c);
  }

  Future<void> deleteClient(Client c) async {
    _clients.remove(c.id);
    final logs = _workouts.values.where((w) => w.clientId == c.id).toList();
    for (final w in logs) {
      _workouts.remove(w.id);
    }
    notifyListeners();
    await _repo.remove('clients', c.id);
    for (final w in logs) {
      await _repo.remove('workouts', w.id);
    }
  }

  Future<void> saveExercise(Exercise e) {
    _exercises[e.id] = e;
    notifyListeners();
    return _repo.put('exercises', e.id, e.toJson());
  }

  Future<void> deleteExercise(Exercise e) {
    _exercises.remove(e.id);
    notifyListeners();
    return _repo.remove('exercises', e.id);
  }

  Future<void> savePlan(Plan p) {
    _plans[p.id] = p;
    notifyListeners();
    return _repo.put('plans', p.id, p.toJson());
  }

  Future<void> deletePlan(Plan p) {
    _plans.remove(p.id);
    notifyListeners();
    return _repo.remove('plans', p.id);
  }

  // The session

  Future<void> _saveWorkout(Workout w) {
    _workouts[w.id] = w;
    notifyListeners();
    return _repo.put('workouts', w.id, w.toJson());
  }

  /// Puts the client on the board with today's exercises. Does nothing when
  /// they are already there or have no plan.
  Future<void> checkIn(Client c) async {
    final day = nextDay(c);
    if (day == null || todaysWorkout(c.id) != null) return;
    await _saveWorkout(
      Workout(
        id: newId(),
        clientId: c.id,
        planId: c.planId!,
        dayName: day.name,
        startedAt: now(),
        items: [
          for (final i in day.items)
            WorkoutItem(
              id: i.id,
              exerciseId: i.exerciseId,
              name: exercise(i.exerciseId)?.name ?? 'Exercise',
              timed: exercise(i.exerciseId)?.timed ?? false,
              target: targetFor(c, i),
            ),
        ],
      ),
    );
  }

  Future<void> removeFromBoard(Workout w) {
    _workouts.remove(w.id);
    notifyListeners();
    return _repo.remove('workouts', w.id);
  }

  Future<void> setDone(Workout w) async {
    if (w.finished || w.currentItem.complete) return;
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
    await _saveWorkout(w);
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
  Future<void> undoSet(Workout w, WorkoutItem item) async {
    if (item.done == 0) return;
    item.done--;
    w.current = w.items.indexOf(item);
    w.restUntil = null;
    w.finishedAt = null;
    await _saveWorkout(w);
  }

  /// Jumps to another exercise, for when the equipment is taken.
  Future<void> switchTo(Workout w, WorkoutItem item) async {
    if (item.complete || w.finished) return;
    w.current = w.items.indexOf(item);
    w.restUntil = null;
    await _saveWorkout(w);
  }

  Future<void> endRest(Workout w) {
    w.restUntil = null;
    return _saveWorkout(w);
  }

  /// Changes one exercise for today only.
  Future<void> changeToday(Workout w, WorkoutItem item, Target target) async {
    // Sets already done can't be taken away by lowering the target.
    item.target = target.copyWith(sets: max(target.sets, max(1, item.done)));
    if (w.items.every((i) => i.complete)) {
      w.finishedAt ??= now();
      w.restUntil = null;
    } else {
      w.finishedAt = null;
      if (w.currentItem.complete) _moveToNextOpen(w);
    }
    await _saveWorkout(w);
  }

  Future<void> finish(Workout w) {
    w.finishedAt = now();
    w.restUntil = null;
    return _saveWorkout(w);
  }
}

class StoreScope extends InheritedNotifier<Store> {
  const StoreScope({super.key, required Store store, required super.child})
    : super(notifier: store);

  static Store of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<StoreScope>()!.notifier!;
}
