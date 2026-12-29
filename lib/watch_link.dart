import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'models.dart';
import 'store.dart';

/// What the Gym Coach watch app shows, worked out from the client's workout
/// today. The watch counts the rest down itself from [_restUntil], so this only
/// changes when a set is marked, a rest ends or the workout moves on.
///
/// The watch app reads these keys in `android/wear`, so a change here needs
/// the same change there.
Map<String, Object?> watchStateFor(Store store, String clientId) {
  final c = store.client(clientId);
  final w = c == null ? null : store.todaysWorkout(c.id);
  if (c == null) {
    return {'v': 1, 'kind': 'none', 'title': 'Open Gym Coach on your phone'};
  }
  if (w == null) {
    final day = store.nextDay(c);
    if (day == null) {
      return {
        'v': 1,
        'kind': 'none',
        'title': 'Your plan is on its way',
        'detail': 'Your instructor still has to choose a plan for you.',
      };
    }
    return {'v': 1, 'kind': 'ready', 'title': day.name};
  }
  if (w.finished) {
    return {
      'v': 1,
      'kind': 'finished',
      'workoutId': w.id,
      'title': 'Done for today',
      'detail': '${w.setsDone} ${w.setsDone == 1 ? 'set' : 'sets'}',
    };
  }
  final item = w.currentItem;
  return {
    'v': 1,
    'kind': 'training',
    'workoutId': w.id,
    'setsDone': w.setsDone,
    'title': item.name,
    'detail': [
      'Set ${item.done + 1} of ${item.target.sets}',
      if (item.target.kg > 0) formatKg(item.target.kg),
    ].join(' · '),
    'restUntil': w.restUntil?.millisecondsSinceEpoch,
  };
}

/// Carries out a tap on the watch. Returns whether anything changed.
///
/// The watch says which workout and how many sets it was showing, so a
/// double tap, or a tap on a screen that the phone has moved past, marks no
/// extra set.
bool applyWatchCommand(Store store, String clientId, Map<String, Object?> cmd) {
  final c = store.client(clientId);
  if (c == null) return false;
  final w = store.todaysWorkout(c.id);
  switch (cmd['action']) {
    case 'start':
      if (w != null || store.nextDay(c) == null) return false;
      store.checkIn(c);
      return true;
    case 'setDone':
      if (w == null ||
          w.finished ||
          w.id != cmd['workoutId'] ||
          w.setsDone != cmd['setsDone']) {
        return false;
      }
      store.setDone(w);
      return true;
    case 'endRest':
      if (w == null || w.id != cmd['workoutId'] || w.restUntil == null) {
        return false;
      }
      store.endRest(w);
      return true;
  }
  return false;
}

/// Keeps a paired Wear OS watch in step with one client's workout, and takes
/// the watch's taps. Android only; elsewhere it does nothing.
class WatchLink {
  WatchLink(
    this.store,
    this.clientId, {
    @visibleForTesting Future<void> Function(String json)? send,
    @visibleForTesting bool? enabled,
  }) : _send = send ?? _sendToWatch,
       _enabled =
           enabled ??
           (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    if (!_enabled) return;
    if (send == null) _channel.setMethodCallHandler(_fromWatch);
    store.addListener(_update);
    _update();
  }

  static const _channel = MethodChannel('ke.co.gymcoach.app/watch');

  final Store store;
  final String clientId;
  final Future<void> Function(String json) _send;
  final bool _enabled;
  String? _last;

  static Future<void> _sendToWatch(String json) async {
    try {
      await _channel.invokeMethod<void>('state', json);
    } on MissingPluginException {
      // Not Android.
    } on PlatformException {
      // No watch app on this phone. Nothing to do.
    }
  }

  Future<void> _fromWatch(MethodCall call) async {
    if (call.method != 'command' || call.arguments is! String) return;
    try {
      final cmd = jsonDecode(call.arguments as String);
      if (cmd is Map<String, Object?>) receive(cmd);
    } on FormatException {
      // Not from our watch app.
    }
  }

  /// Takes a tap from the watch. The phone's answer is the new state, sent
  /// even when nothing changed, so the watch stops waiting.
  void receive(Map<String, Object?> cmd) {
    if (!store.ready) return;
    if (!applyWatchCommand(store, clientId, cmd)) _update(force: true);
  }

  void _update({bool force = false}) {
    if (!store.ready) return;
    final state = watchStateFor(store, clientId);
    final key = jsonEncode(state);
    if (key == _last && !force) return;
    _last = key;
    // When it was sent, so a repeat still reaches the watch as new.
    unawaited(
      _send(
        jsonEncode({...state, 'sentAt': DateTime.now().millisecondsSinceEpoch}),
      ),
    );
  }

  void dispose() {
    if (!_enabled) return;
    store.removeListener(_update);
    if (_send == _sendToWatch) {
      _channel.setMethodCallHandler(null);
      unawaited(
        _send(
          jsonEncode({
            'v': 1,
            'kind': 'none',
            'title': 'Open Gym Coach on your phone',
            'sentAt': DateTime.now().millisecondsSinceEpoch,
          }),
        ),
      );
    }
  }
}
