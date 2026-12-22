import 'package:flutter/services.dart';

const _channel = MethodChannel('ke.co.gymcoach.app/screen');

/// Makes screenshots and recordings of the app come out black. Android only:
/// iPhones have no such setting, so there this does nothing.
Future<void> blockScreenCapture(bool on) async {
  try {
    await _channel.invokeMethod<void>('blockCapture', on);
  } on MissingPluginException {
    // Not Android.
  }
}
