import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

/// Which Firebase project the app talks to. These values identify the project
/// and are not secret: `firestore.rules` is what protects the data.
///
/// Returns null on a platform that isn't registered in Firebase yet. The app
/// then offers only the trial.
FirebaseOptions? get firebaseOptions {
  if (kIsWeb) return _web;
  return switch (defaultTargetPlatform) {
    TargetPlatform.android => _android,
    _ => null,
  };
}

const _web = FirebaseOptions(
  apiKey: 'AIzaSyAy7LzG6k6xrvWyH9ff4ow0TCoA-1NwhHE',
  authDomain: 'gym-coach-dd1c5.firebaseapp.com',
  projectId: 'gym-coach-dd1c5',
  storageBucket: 'gym-coach-dd1c5.firebasestorage.app',
  messagingSenderId: '659639572924',
  appId: '1:659639572924:web:df3b7078e2d600cd36b3b9',
);

const _android = FirebaseOptions(
  apiKey: 'AIzaSyD2X-_TAntl1XGOfsJUjlEje6umdODv_wk',
  projectId: 'gym-coach-dd1c5',
  storageBucket: 'gym-coach-dd1c5.firebasestorage.app',
  messagingSenderId: '659639572924',
  appId: '1:659639572924:android:18a2b1b5529f450536b3b9',
);
