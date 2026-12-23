import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_coach/account.dart';
import 'package:gym_coach/screens/clients_screen.dart';
import 'package:gym_coach/repository.dart';
import 'package:gym_coach/sample_data.dart';
import 'package:gym_coach/screens/fee_screen.dart';
import 'package:gym_coach/store.dart';
import 'package:gym_coach/theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final paid = Timestamp.fromDate(DateTime(2026, 11, 3));
  Map<String, dynamic> payment(String code) => {
    'code': code,
    'cents': 150000,
    'at': paid,
  };
  MonthlyFee fee(Map<String, dynamic> more) => MonthlyFee.fromJson({
    'paidUntil': Timestamp.fromDate(
      DateTime.now().add(const Duration(days: 9)),
    ),
    'locksAt': Timestamp.fromDate(DateTime.now().add(const Duration(days: 12))),
    'creditCents': 0,
    'lastPayment': null,
    ...more,
  });

  testWidgets('billing lists past payments but no way to pay', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: FeeDetails(
              fee({
                'lastPayment': payment('TLC9'),
                'recentPayments': [payment('TLC9'), payment('TKB4')],
              }),
            ),
          ),
        ),
      ),
    );
    expect(find.text('Active'), findsOneWidget);
    expect(find.text('Next due date'), findsOneWidget);
    expect(find.text('KES 1,500'), findsNWidgets(2));
    expect(
      find.text('${formatDate(paid.toDate())}, code TKB4'),
      findsOneWidget,
    );
    for (final gone in ['Paybill', 'account number', 'M-Pesa']) {
      expect(find.textContaining(gone), findsNothing);
    }
    expect(find.byType(TextField), findsNothing);
    expect(
      find.text('Manage your subscription at gymcoach.ayopa.co.ke.'),
      findsOneWidget,
    );
  });

  test('the last payment stands in for a missing list', () {
    expect(fee({}).payments, isEmpty);
    expect(fee({'lastPayment': payment('TLC9')}).payments.single.code, 'TLC9');
  });

  test(
    'use counts the last 30 days and only workouts with a set done',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({});
      var now = DateTime.now();
      final store = Store(
        await LocalRepository.open(sampleData(now)),
        now: () => now,
      );
      addTearDown(store.dispose);
      await pumpEventQueue();
      final all = store.board.where((w) => w.setsDone > 0);
      expect(all, isNotEmpty);
      expect(store.lastMonth.sessions, greaterThanOrEqualTo(all.length));
      expect(store.lastMonth.sets, greaterThan(0));
      now = now.add(const Duration(days: 31));
      expect(store.lastMonth, (sessions: 0, clients: 0, sets: 0));
    },
  );
}
