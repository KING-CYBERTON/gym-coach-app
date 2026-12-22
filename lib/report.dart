import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

/// Where problems are sent. Not a secret: it can only add reports, never read
/// them. Empty turns reporting off.
const _sentryDsn = String.fromEnvironment('SENTRY_DSN');

/// Starts the app with crash reports. Nothing about clients is sent: no names,
/// emails, screenshots, or record of what was tapped.
Future<void> runWithReports(VoidCallback runApp) async {
  if (_sentryDsn.isEmpty) return runApp();
  await SentryFlutter.init((o) {
    o
      ..dsn = _sentryDsn
      ..environment = 'testing'
      ..sendDefaultPii = false
      ..attachScreenshot = false
      ..enableUserInteractionBreadcrumbs = false
      ..enablePrintBreadcrumbs = false
      ..beforeSend = clean;
  }, appRunner: runApp);
}

/// Drops what Flutter adds about the widget that failed, which can hold the
/// text on screen, such as a client's name.
@visibleForTesting
SentryEvent clean(SentryEvent event, Hint hint) => event
  ..user = null
  ..contexts.remove('flutter_error_details');

/// Reports a problem the app has dealt with, so it isn't only seen by the
/// person it happened to. [doing] says what the app was doing, without
/// details of anyone in the gym.
void report(String doing, Object error, [StackTrace? stack]) {
  debugPrint('$doing failed: $error');
  unawaited(
    Sentry.captureException(
      error,
      stackTrace: stack,
      withScope: (scope) => scope
        ..setTag('doing', doing)
        // Otherwise different problems with one cause are hard to tell apart.
        ..fingerprint = ['{{ default }}', doing],
    ).then((_) {}, onError: (_) {}),
  );
}
