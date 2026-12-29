import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'models.dart';
import 'report.dart';
import 'store.dart';

/// The phone's step counter. Android only; elsewhere there is none.
abstract class StepSource {
  /// Whether the phone has a step counter.
  Future<bool> available();

  /// Whether the app may count steps. With [ask], the phone asks the client
  /// first when it needs to.
  Future<bool> allowed({bool ask = false});

  /// The phone's own running total of steps. Only the differences matter.
  Stream<int> totals();
}

/// The step counter built into the phone, read in `MainActivity.kt`. No
/// watch or other app is needed.
class PhoneSteps implements StepSource {
  const PhoneSteps();

  static const _methods = MethodChannel('ke.co.gymcoach.app/steps');
  static const _totals = EventChannel('ke.co.gymcoach.app/steps/totals');

  static bool get _android =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<bool> _call(String method) async {
    if (!_android) return false;
    try {
      return await _methods.invokeMethod<bool>(method) ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException catch (e, s) {
      report('Checking the step counter', e, s);
      return false;
    }
  }

  @override
  Future<bool> available() => _call('available');

  @override
  Future<bool> allowed({bool ask = false}) => _call(ask ? 'ask' : 'allowed');

  @override
  Stream<int> totals() =>
      _totals.receiveBroadcastStream().map((v) => (v as num).toInt());
}

enum StepsState {
  /// The exercise under way isn't a walking one.
  notNeeded,

  /// Finding out whether the phone can count.
  checking,

  /// The phone has no step counter.
  unavailable,

  /// The client hasn't been asked yet, or the phone forgot.
  notAllowed,

  /// The client said no when the phone asked.
  refused,
  counting,
}

/// Counts the client's steps while a walking exercise is the one under way
/// on their phone, and saves them with today's workout every few seconds.
///
/// Steps taken while a rest runs don't count, and neither do steps from
/// before the walk started.
class StepTracker extends ChangeNotifier {
  StepTracker(
    this.store,
    this.clientId, {
    StepSource source = const PhoneSteps(),
    this.saveEvery = const Duration(seconds: 10),
  }) : _source = source {
    store.addListener(_check);
    _check();
  }

  final Store store;
  final String clientId;
  final StepSource _source;

  /// How long counted steps wait before they are saved, so a walk doesn't
  /// send a change with every step.
  final Duration saveEvery;

  StepsState state = StepsState.notNeeded;

  /// The walk being counted: workout id and exercise id.
  String? _workoutId;
  String? _itemId;
  int _unsaved = 0;
  int? _lastTotal;
  bool? _available;
  StreamSubscription<int>? _sub;
  Timer? _timer;
  bool _disposed = false;

  /// Counted steps for [item] that haven't been saved yet, so the screen can
  /// show them at once.
  int unsavedFor(WorkoutItem item) => item.id == _itemId ? _unsaved : 0;

  /// The workout, while its walking exercise is the one under way.
  Workout? _walk() {
    if (!store.ready) return null;
    final w = store.todaysWorkout(clientId);
    if (w == null || w.finished || !w.currentItem.countsSteps) return null;
    return w;
  }

  void _check() {
    final w = _walk();
    final itemId = w?.currentItem.id;
    if (w?.id == _workoutId && itemId == _itemId) return;
    _save(later: true);
    _stop();
    _workoutId = w?.id;
    _itemId = itemId;
    if (w == null) {
      _set(StepsState.notNeeded);
    } else {
      unawaited(_begin(w.id, itemId!));
    }
  }

  bool _still(String workoutId, String itemId) =>
      !_disposed && workoutId == _workoutId && itemId == _itemId;

  Future<void> _begin(String workoutId, String itemId) async {
    _set(StepsState.checking);
    final available = _available ??= await _source.available();
    if (!_still(workoutId, itemId)) return;
    if (!available) {
      _set(StepsState.unavailable);
      return;
    }
    final allowed = await _source.allowed();
    if (!_still(workoutId, itemId)) return;
    if (allowed) {
      _listen();
    } else {
      _set(StepsState.notAllowed);
    }
  }

  /// Has the phone ask the client to let the app count steps, then starts.
  Future<void> ask() async {
    final (workoutId, itemId) = (_workoutId, _itemId);
    if (workoutId == null || itemId == null) return;
    if (state != StepsState.notAllowed && state != StepsState.refused) return;
    final yes = await _source.allowed(ask: true);
    if (!_still(workoutId, itemId)) return;
    if (yes) {
      _listen();
    } else {
      _set(StepsState.refused);
    }
  }

  void _listen() {
    if (_sub != null) return;
    _lastTotal = null;
    _sub = _source.totals().listen(
      _onTotal,
      onError: (Object e, StackTrace s) {
        report('Counting steps', e, s);
        _stop();
        _set(StepsState.unavailable);
      },
    );
    _set(StepsState.counting);
  }

  void _onTotal(int total) {
    final last = _lastTotal;
    _lastTotal = total;
    // The first reading is where the walk starts. A smaller one means the
    // phone restarted, and its count started again from zero.
    if (last == null) return;
    final steps = total < last ? total : total - last;
    final w = _walk();
    if (steps <= 0 || w == null || w.currentItem.id != _itemId) return;
    if (w.restUntil?.isAfter(store.now()) ?? false) return;
    _unsaved += steps;
    notifyListeners();
    _timer ??= Timer(saveEvery, _save);
  }

  /// With [later], waits for the store to finish telling everyone about the
  /// change that ended the walk.
  void _save({bool later = false}) {
    _timer?.cancel();
    _timer = null;
    final (steps, workoutId, itemId) = (_unsaved, _workoutId, _itemId);
    _unsaved = 0;
    if (steps == 0 || workoutId == null) return;
    void add() {
      final w = store.workout(workoutId);
      final item = w?.items.where((i) => i.id == itemId).firstOrNull;
      if (w != null && item != null) store.addSteps(w, item, steps);
    }

    if (later) {
      scheduleMicrotask(add);
    } else {
      add();
    }
  }

  void _stop() {
    unawaited(_sub?.cancel());
    _sub = null;
    _lastTotal = null;
  }

  void _set(StepsState s) {
    if (_disposed || state == s) return;
    state = s;
    notifyListeners();
  }

  @override
  void dispose() {
    store.removeListener(_check);
    _save();
    _stop();
    _disposed = true;
    super.dispose();
  }
}

class StepsScope extends InheritedNotifier<StepTracker> {
  const StepsScope({
    super.key,
    required StepTracker tracker,
    required super.child,
  }) : super(notifier: tracker);

  /// Null where nothing counts steps, like on the instructor's phone.
  static StepTracker? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<StepsScope>()?.notifier;
}
