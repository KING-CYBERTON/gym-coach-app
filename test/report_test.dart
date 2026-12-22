import 'package:flutter_test/flutter_test.dart';
import 'package:gym_coach/report.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

void main() {
  test('a report leaves out who it was and what was on screen', () {
    final event = SentryEvent(
      user: SentryUser(email: 'amy@example.com'),
      contexts: Contexts()..['flutter_error_details'] = {'text': 'Amy'},
    );
    final sent = clean(event, Hint()).toJson().toString();
    expect(sent, isNot(contains('amy@example.com')));
    expect(sent, isNot(contains('Amy')));
  });
}
