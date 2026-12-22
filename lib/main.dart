import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/widgets.dart';

import 'account.dart';
import 'app.dart';
import 'firebase_options.dart';
import 'report.dart';

/// Points the app at a local copy of Firebase:
/// `flutter run --dart-define=EMULATOR=localhost`
const _emulator = String.fromEnvironment('EMULATOR');

/// Builds without logins, for showing the app:
/// `flutter build web --dart-define=TRIAL_ONLY=true`
const _trialOnly = bool.fromEnvironment('TRIAL_ONLY');

void main() {
  runWithReports(() {
    WidgetsFlutterBinding.ensureInitialized();
    runApp(const StartUp(connect: _connect));
  });
}

/// Null when this platform isn't registered in Firebase.
Future<Account?> _connect() async {
  final options = firebaseOptions;
  if (options == null || _trialOnly) return null;
  await Firebase.initializeApp(options: options);
  final auth = FirebaseAuth.instance;
  final db = FirebaseFirestore.instance;
  // The region the functions run in. See `functions/index.js`.
  final functions = FirebaseFunctions.instanceFor(region: 'africa-south1');
  // On by default on phones. In a browser it has to be asked for.
  db.settings = const Settings(persistenceEnabled: true);
  // After this the app keeps the video and tries again by itself.
  FirebaseStorage.instance.setMaxUploadRetryTime(const Duration(minutes: 2));
  if (_emulator.isNotEmpty) {
    await auth.useAuthEmulator(_emulator, 9099);
    db.useFirestoreEmulator(_emulator, 8080);
    await FirebaseStorage.instance.useStorageEmulator(_emulator, 9199);
    functions.useFunctionsEmulator(_emulator, 5001);
  }
  return Account(auth, db, functions);
}
