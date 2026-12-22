import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;

import 'models.dart';
import 'report.dart';

/// What the phone itself does for reminders.
abstract class PhoneAlerts {
  /// Asks the person, the first time. False when they said no.
  Future<bool> allow();

  /// Replaces every workout reminder that is waiting.
  Future<void> remindAt(List<DateTime> times);

  /// Lets the gym's plan changes reach this phone, or stops them.
  Future<void> listen({required bool on});
}

/// A client's reminders on this phone: one on each workout day, and an alert
/// when the instructor changes their plan. A paired watch shows them too,
/// because phones pass their notifications on.
///
/// The phone keeps the workout reminders itself, so they need no connection.
class Reminders extends ChangeNotifier {
  Reminders(this._phone, {required this.clientId, this.now = DateTime.now});

  final PhoneAlerts _phone;
  final String clientId;
  final DateTime Function() now;

  SharedPreferences? _saved;
  Client? _client;
  bool _trainedToday = false;
  DateTime? _locksAt;
  List<DateTime>? _waiting;
  bool _closed = false;

  // Each client's own, in case two people share a phone.
  String get _onKey => 'reminders.$clientId.on';
  String get _timeKey => 'reminders.$clientId.time';

  /// Null until the person has chosen.
  bool? get on => _saved?.getBool(_onKey);

  /// True when it is time to offer them.
  bool get undecided => _saved != null && on == null;

  /// Minutes after midnight.
  int get minutes => _saved?.getInt(_timeKey) ?? 7 * 60;

  Future<void> open() async {
    _saved = await SharedPreferences.getInstance();
    if (_closed) return;
    notifyListeners();
    if (on == true) _then(() => _phone.listen(on: true));
    _plan();
  }

  /// Called whenever the client's details or workouts change, and when the app
  /// comes back to the screen.
  void update(Client? client, {required bool trainedToday, DateTime? locksAt}) {
    _client = client;
    _trainedToday = trainedToday;
    _locksAt = locksAt;
    _plan();
  }

  /// False when the phone doesn't allow notifications from this app.
  Future<bool> turnOn() async {
    if (!await _phone.allow()) return false;
    await _choose(true);
    _then(() => _phone.listen(on: true));
    return true;
  }

  Future<void> turnOff() async {
    await _choose(false);
    _then(() => _phone.listen(on: false));
  }

  Future<void> _choose(bool on) async {
    await _saved?.setBool(_onKey, on);
    if (_closed) return;
    notifyListeners();
    _plan();
  }

  Future<void> setTime(int minutes) async {
    await _saved?.setInt(_timeKey, minutes);
    if (_closed) return;
    notifyListeners();
    _plan();
  }

  void _plan() {
    if (_saved == null || _client == null) return;
    final times = on != true
        ? const <DateTime>[]
        : reminderTimes(
            now: now(),
            days: _client!.trainingDays,
            minutes: minutes,
            trainedToday: _trainedToday,
            until: _locksAt,
          );
    if (listEquals(times, _waiting)) return;
    _waiting = times;
    _then(() => _phone.remindAt(times));
  }

  /// Clears this phone, so the next person to log in doesn't get them.
  Future<void> forget() async {
    _closed = true;
    _then(() => _phone.remindAt(const []));
    await _then(() => _phone.listen(on: false));
  }

  /// One after another, so two quick changes can't mix.
  Future<void> _then(Future<void> Function() work) => _last = _last
      .then((_) => work())
      .catchError((Object e, StackTrace s) => report('Reminders', e, s));
  Future<void> _last = Future.value();

  @override
  void dispose() {
    _closed = true;
    super.dispose();
  }
}

/// Every reminder for the next four weeks. They are set again each time the
/// app opens, so they stop by themselves for someone who has left, and none
/// come after the gym locks.
List<DateTime> reminderTimes({
  required DateTime now,
  required Set<int> days,
  required int minutes,
  required bool trainedToday,
  DateTime? until,
}) => [
  for (var i = trainedToday ? 1 : 0; i < 28; i++)
    if (DateTime(now.year, now.month, now.day + i, 0, minutes) case final t
        when days.contains(t.weekday) &&
            t.isAfter(now) &&
            (until == null || t.isBefore(until)))
      t,
];

class RemindersScope extends InheritedNotifier<Reminders> {
  const RemindersScope({super.key, super.notifier, required super.child});

  /// Null for instructors, in the trial and in browsers.
  static Reminders? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<RemindersScope>()?.notifier;
}

/// Android's own notifications, and Firebase's messages for plan changes.
class AndroidAlerts implements PhoneAlerts {
  AndroidAlerts(this._db, {required this.uid});

  final FirebaseFirestore _db;
  final String uid;

  static final _plugin = FlutterLocalNotificationsPlugin();
  static final _messages = FirebaseMessaging.instance;
  static Future<void>? _ready;

  StreamSubscription<String>? _registered;

  /// This phone's address, once Firebase has given it one.
  String? _id;

  // The manifest and `alerts/index.js` use the same channel.
  static const _channel = AndroidNotificationChannel(
    'reminders',
    'Workout reminders',
    description: 'Workout days, and changes to your plan',
    importance: Importance.high,
  );

  static AndroidFlutterLocalNotificationsPlugin get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >()!;

  Future<void> _start() => _ready ??= () async {
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_reminder'),
      ),
    );
    await _android.createNotificationChannel(_channel);
  }();

  @override
  Future<bool> allow() async {
    await _start();
    return await _android.requestNotificationsPermission() ?? false;
  }

  @override
  Future<void> remindAt(List<DateTime> times) async {
    await _start();
    await _plugin.cancelAllPendingNotifications();
    for (final (id, time) in times.indexed) {
      await _plugin.zonedSchedule(
        id: id,
        title: 'Workout day',
        body: 'Open Gym Coach to see your exercises for today.',
        scheduledDate: tz.TZDateTime.from(time, tz.UTC),
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            _channel.id,
            _channel.name,
            channelDescription: _channel.description,
            importance: Importance.high,
            priority: Priority.high,
          ),
        ),
        // A few minutes early or late is fine, and needs no extra permission.
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
    }
  }

  /// `users/{uid}/phones/{installation id}` is where the alerts are sent.
  DocumentReference<Map<String, dynamic>> _phone(String id) =>
      _db.collection('users').doc(uid).collection('phones').doc(id);

  @override
  Future<void> listen({required bool on}) async {
    if (on) {
      _registered ??= _messages.onRegistered.listen(_save);
      await _messages.register();
      return;
    }
    await _registered?.cancel();
    _registered = null;
    if (_id case final id?) _phone(id).delete().ignore();
    _id = null;
    // Stops the messages even if the line above never got through.
    await _messages.unregister();
  }

  // Refused until the rules for it are in Firebase. Tried again each time the
  // app opens.
  void _save(String id) {
    _id = id;
    _phone(id).set({'at': FieldValue.serverTimestamp()}).ignore();
  }
}
