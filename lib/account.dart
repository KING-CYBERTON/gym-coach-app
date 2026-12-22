import 'dart:async';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import 'report.dart';

/// Who is using the app. A client's login carries their [clientId].
@immutable
class Profile {
  const Profile({required this.gymId, this.clientId});

  final String gymId;
  final String? clientId;

  bool get isInstructor => clientId == null;

  @override
  bool operator ==(Object other) =>
      other is Profile && other.gymId == gymId && other.clientId == clientId;

  @override
  int get hashCode => Object.hash(gymId, clientId);
}

/// A problem to show to the person as it is written.
class AccountProblem implements Exception {
  const AccountProblem(this.message);
  final String message;

  @override
  String toString() => message;
}

enum AccountStatus { loading, signedOut, needsRole, ready, failed }

/// Logins, and what each login may open.
///
/// - `users/{uid}` says whether a login is an instructor or a client.
/// - `gyms/{uid of the instructor}` holds everything that instructor adds.
/// - `invites/{code}` ties one client in one gym to whoever signs up with it.
class Account extends ChangeNotifier {
  Account(this._auth, this.db) {
    _authSub = _auth.authStateChanges().listen(_onUser);
  }

  final FirebaseAuth _auth;
  final FirebaseFirestore db;
  late final StreamSubscription<User?> _authSub;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _profileSub;

  bool _savingRole = false;

  AccountStatus status = AccountStatus.loading;
  Profile? profile;

  String get email => _auth.currentUser?.email ?? '';

  void _onUser(User? user) {
    _profileSub?.cancel();
    profile = null;
    if (user == null) {
      _set(AccountStatus.signedOut);
      return;
    }
    _set(AccountStatus.loading);
    _profileSub = db
        .collection('users')
        .doc(user.uid)
        .snapshots(includeMetadataChanges: true)
        .listen(
          (doc) {
            // A role that is still being saved opens nothing yet: the security
            // rules only know about it once the server has it.
            if (_savingRole || doc.metadata.hasPendingWrites) return;
            final data = doc.data();
            if (data != null) {
              final found = Profile(
                gymId: data['gymId'],
                clientId: data['clientId'],
              );
              if (found == profile) return;
              profile = found;
              _set(AccountStatus.ready);
            } else if (!doc.metadata.isFromCache) {
              // Only the server can say that a login has no role yet.
              _set(AccountStatus.needsRole);
            }
          },
          onError: (_) {
            if (_auth.currentUser?.uid == user.uid) _set(AccountStatus.failed);
          },
        );
  }

  void _set(AccountStatus s) {
    status = s;
    notifyListeners();
  }

  void retry() => _onUser(_auth.currentUser);

  Future<void> signIn(String email, String password) => _explain(
    () => _auth.signInWithEmailAndPassword(email: email, password: password),
  );

  Future<void> signUp(String email, String password) => _explain(
    () =>
        _auth.createUserWithEmailAndPassword(email: email, password: password),
  );

  Future<void> resetPassword(String email) =>
      _explain(() => _auth.sendPasswordResetEmail(email: email));

  Future<void> signOut() => _auth.signOut();

  Future<void> becomeInstructor(String gymName) => _explain(() {
    final uid = _auth.currentUser!.uid;
    final batch = db.batch()
      ..set(db.collection('gyms').doc(uid), {
        'name': gymName,
        'createdAt': FieldValue.serverTimestamp(),
      })
      ..set(db.collection('users').doc(uid), {'gymId': uid, 'clientId': null});
    return _saveRole(batch);
  });

  /// Saves the role, then starts listening afresh so the app opens on what the
  /// server holds.
  Future<void> _saveRole(WriteBatch batch) async {
    _savingRole = true;
    try {
      await batch.commit();
    } finally {
      _savingRole = false;
    }
    retry();
  }

  Future<void> joinWithCode(String typed) => _explain(() async {
    final code = cleanCode(typed);
    const wrong = AccountProblem(
      "That code doesn't match. Check it with your instructor.",
    );
    if (code.length != codeLength) throw wrong;
    final uid = _auth.currentUser!.uid;
    final ref = db.collection('invites').doc(code);
    final invite = (await ref.get()).data();
    if (invite == null) throw wrong;
    if (invite['usedBy'] != null) {
      throw const AccountProblem(
        'That code has already been used. Ask your instructor for a new one.',
      );
    }
    await _saveRole(
      db.batch()
        ..update(ref, {'usedBy': uid})
        ..set(db.collection('users').doc(uid), {
          'gymId': invite['gymId'],
          'clientId': invite['clientId'],
          'inviteCode': code,
        }),
    );
  });

  // Invites, for the instructor

  static const codeLength = 8;

  // Leaves out letters and digits that look alike: 0 O, 1 I L.
  static const _letters = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';

  static String cleanCode(String typed) =>
      typed.toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');

  /// "ABCD-EFGH", easier to read out than eight letters in a row.
  static String showCode(String code) =>
      '${code.substring(0, 4)}-${code.substring(4)}';

  Future<String> createInvite(String clientId, {String? replacing}) async {
    final random = Random.secure();
    final code = [
      for (var i = 0; i < codeLength; i++)
        _letters[random.nextInt(_letters.length)],
    ].join();
    await _explain(() {
      final batch = db.batch()
        ..set(db.collection('invites').doc(code), {
          'gymId': profile!.gymId,
          'clientId': clientId,
          'usedBy': null,
        });
      if (replacing != null) {
        batch.delete(db.collection('invites').doc(replacing));
      }
      return batch.commit();
    });
    return code;
  }

  Future<void> deleteInvite(String code) =>
      db.collection('invites').doc(code).delete();

  /// Whether someone has signed up with this code.
  Stream<bool> inviteUsed(String code) => db
      .collection('invites')
      .doc(code)
      .snapshots()
      .map((d) => d.data()?['usedBy'] != null);

  static String _unexpected(FirebaseException e, StackTrace s) {
    report('Logging in or joining', e, s);
    return "That didn't work (${e.code}). Try again.";
  }

  Future<void> _explain(Future<void> Function() action) async {
    try {
      await action().timeout(const Duration(seconds: 20));
    } on TimeoutException {
      throw const AccountProblem(_offline);
    } on FirebaseException catch (e, s) {
      throw AccountProblem(switch (e.code) {
        'invalid-credential' ||
        'wrong-password' ||
        'user-not-found' => "The email or password isn't right.",
        'email-already-in-use' =>
          'There is already a login with this email. Log in instead.',
        'invalid-email' => 'Enter a full email address.',
        'weak-password' => 'Use a longer password, at least 8 characters.',
        'too-many-requests' =>
          'Too many tries. Wait a few minutes, then try again.',
        'network-request-failed' || 'unavailable' => _offline,
        'operation-not-allowed' =>
          'Email logins are not switched on in Firebase yet.',
        _ => _unexpected(e, s),
      });
    }
  }

  static const _offline =
      "Can't reach the internet. Check your connection and try again.";

  @override
  void dispose() {
    _authSub.cancel();
    _profileSub?.cancel();
    super.dispose();
  }
}
