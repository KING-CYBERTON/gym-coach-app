import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_coach/account.dart';

void main() {
  final now = DateTime(2027, 1, 10, 12);

  test('the assistant counts as paid only until its date', () {
    final m = GymModules.fromJson({
      'assistantPaidUntil': Timestamp.fromDate(DateTime(2027, 2, 10)),
      'assistantOn': true,
      'assistantCreditCents': 0,
    });
    expect(m.assistantOn, isTrue);
    expect(m.assistantPaidOn(now), isTrue);
    expect(m.assistantPaidOn(DateTime(2027, 2, 11)), isFalse);
  });

  test('a gym that has never paid for it shows nothing', () {
    final m = GymModules.fromJson({'assistantPaidUntil': null});
    expect(m.assistantOn, isFalse);
    expect(m.assistantPaidOn(now), isFalse);
  });
}
