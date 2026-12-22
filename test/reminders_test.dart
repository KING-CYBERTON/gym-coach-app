import 'package:flutter_test/flutter_test.dart';
import 'package:gym_coach/models.dart';
import 'package:gym_coach/reminders.dart';
import 'package:gym_coach/repository.dart';
import 'package:gym_coach/sample_data.dart';
import 'package:gym_coach/screens/reminders_screen.dart';
import 'package:gym_coach/store.dart';
import 'package:gym_coach/theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  // A Tuesday, before the 7:00 reminder.
  final now = DateTime(2026, 12, 22, 6);

  setUp(() => SharedPreferences.setMockInitialValues({}));

  List<DateTime> times({
    Set<int> days = const {2, 5},
    bool trainedToday = false,
    DateTime? until,
    DateTime? at,
  }) => reminderTimes(
    now: at ?? now,
    days: days,
    minutes: 7 * 60,
    trainedToday: trainedToday,
    until: until,
  );

  test('reminders fall on the workout days, for four weeks', () {
    final all = times();
    expect(all, hasLength(8));
    expect(all.take(3), [
      DateTime(2026, 12, 22, 7),
      DateTime(2026, 12, 25, 7),
      DateTime(2026, 12, 29, 7),
    ]);
    expect(times(days: {}), isEmpty);
  });

  test('not today when it is past the time or they have trained', () {
    final friday = DateTime(2026, 12, 25, 7);
    expect(times(at: DateTime(2026, 12, 22, 7, 1)).first, friday);
    expect(times(trainedToday: true).first, friday);
  });

  test('none after the gym locks', () {
    expect(times(until: DateTime(2026, 12, 25)), [DateTime(2026, 12, 22, 7)]);
  });

  test('nothing is set until the client says yes', () async {
    final phone = _FakePhone();
    final r = Reminders(phone, clientId: 'x', now: () => now);
    final client = Client(
      id: 'x',
      name: 'X',
      startDate: now,
      trainingDays: {2},
    );
    r.update(client, trainedToday: false);
    await r.open();
    expect(r.undecided, isTrue);
    expect(phone.waiting, isEmpty);

    phone.allowed = false;
    expect(await r.turnOn(), isFalse);
    expect(r.undecided, isTrue);

    phone.allowed = true;
    expect(await r.turnOn(), isTrue);
    await pumpEventQueue();
    expect(phone.waiting, hasLength(4));
    expect(phone.listening, isTrue);

    await r.setTime(18 * 60 + 30);
    await pumpEventQueue();
    expect(phone.waiting.first, DateTime(2026, 12, 22, 18, 30));

    // The same details arriving again change nothing.
    final before = phone.changes;
    r.update(client, trainedToday: false);
    await pumpEventQueue();
    expect(phone.changes, before);

    await r.forget();
    expect(phone.waiting, isEmpty);
    expect(phone.listening, isFalse);
  });

  testWidgets('a client is offered reminders once', (tester) async {
    final phone = _FakePhone();
    final r = Reminders(phone, clientId: 'brian', now: () => now);
    final store = Store(MemoryRepository(sampleData(now)), now: () => now);
    addTearDown(store.dispose);
    await r.open();
    await tester.pumpWidget(
      StoreScope(
        store: store,
        child: RemindersScope(
          notifier: r,
          child: MaterialApp(
            theme: buildTheme(),
            home: const Scaffold(
              body: Column(
                children: [
                  RemindersOffer(),
                  Expanded(child: RemindersScreen(clientId: 'brian')),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    phone.allowed = false;
    await tester.tap(find.text('Turn on'));
    await tester.pump();
    expect(find.textContaining('Notifications are off'), findsOneWidget);
    phone.allowed = true;
    await tester.tap(find.text('Turn on'));
    await tester.pumpAndSettle();
    expect(find.text('Want a reminder?'), findsNothing);
    expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
    expect(find.text('7:00 AM'), findsOneWidget);
  });
}

class _FakePhone implements PhoneAlerts {
  bool allowed = true;
  bool listening = false;
  int changes = 0;
  List<DateTime> waiting = [];

  @override
  Future<bool> allow() async => allowed;

  @override
  Future<void> remindAt(List<DateTime> times) async {
    changes++;
    waiting = times;
  }

  @override
  Future<void> listen({required bool on}) async => listening = on;
}
