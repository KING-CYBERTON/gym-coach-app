import 'dart:async';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import 'report.dart';
import 'walk_route.dart';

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

/// What the gym pays to use the app, for the instructor to see. Only the
/// payment functions in Firebase write it.
class MonthlyFee {
  MonthlyFee.fromJson(Map<String, dynamic> j)
    : paidUntil = (j['paidUntil'] as Timestamp).toDate(),
      locksAt = (j['locksAt'] as Timestamp).toDate(),
      creditCents = j['creditCents'],
      payments = [
        // Only the last payment is there until the payment functions keep more.
        for (final p in j['recentPayments'] ?? [?j['lastPayment']])
          (
            code: p['code'] as String,
            cents: p['cents'] as int,
            at: (p['at'] as Timestamp).toDate(),
          ),
      ];

  final DateTime paidUntil;

  /// A few days after [paidUntil].
  final DateTime locksAt;

  /// Paid, but not enough for a month yet.
  final int creditCents;

  /// The latest ones, newest first.
  final List<({String code, int cents, DateTime at})> payments;
}

/// What a gym has paid for on top of the monthly fee, from `modules/{gymId}`.
/// The app shows an add-on only once it is paid for.
class GymModules {
  GymModules.fromJson(Map<String, dynamic> j)
    : assistantPaidUntil = (j['assistantPaidUntil'] as Timestamp?)?.toDate(),
      assistantOn = j['assistantOn'] == true;

  /// Until when the Claude assistant is paid for. Null if it never was.
  final DateTime? assistantPaidUntil;

  /// Whether the instructor has switched it on.
  final bool assistantOn;

  bool assistantPaidOn(DateTime moment) =>
      assistantPaidUntil?.isAfter(moment) ?? false;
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
/// - `billing/{uid of the instructor}` is the gym's monthly fee. The date the
///   gym locks is copied to each of its logins as `gymLocksAt`.
/// - `modules/{uid of the instructor}` is what the gym pays for on top, such
///   as the Claude assistant.
class Account extends ChangeNotifier {
  Account(this._auth, this.db, this._functions) {
    _authSub = _auth.authStateChanges().listen(_onUser);
  }

  final FirebaseAuth _auth;
  final FirebaseFirestore db;
  final FirebaseFunctions _functions;
  late final StreamSubscription<User?> _authSub;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _profileSub;

  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _feeSub;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _modulesSub;
  Timer? _lockTimer;

  bool _savingRole = false;

  AccountStatus status = AccountStatus.loading;
  Profile? profile;

  /// Null for clients, and until the fee is set up in Firebase.
  MonthlyFee? fee;

  /// Null for clients, and for gyms that have never paid for an add-on.
  GymModules? modules;

  /// Whether the Claude assistant is paid for now, so the app shows it.
  bool get assistantPaid =>
      !locked && (modules?.assistantPaidOn(DateTime.now()) ?? false);

  /// Switches the Claude assistant on or off for this gym. The security rules
  /// refuse to switch it on unless it is paid for.
  Future<void> setAssistantOn(bool on) => db
      .collection('modules')
      .doc(profile!.gymId)
      .update({'assistantOn': on});

  DateTime? _locksAt;

  DateTime? get locksAt => _locksAt;

  /// True once the monthly fee is late past the grace days. The security rules
  /// then refuse the gym's data to everyone in it.
  bool get locked => switch (_locksAt) {
    final at? => !DateTime.now().isBefore(at),
    null => false,
  };

  /// Whether something changed without a connection reached Firebase after the
  /// gym had locked, and was refused.
  bool changesLost = false;

  void noteLostChanges() {
    if (!locked || changesLost) return;
    changesLost = true;
    notifyListeners();
  }

  String get email => _auth.currentUser?.email ?? '';

  void _onUser(User? user) {
    _profileSub?.cancel();
    _feeSub?.cancel();
    _modulesSub?.cancel();
    _lockTimer?.cancel();
    profile = null;
    fee = null;
    modules = null;
    _locksAt = null;
    changesLost = false;
    beforeSignOut = null;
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
            if (_savingRole || _deleting || doc.metadata.hasPendingWrites) {
              return;
            }
            final data = doc.data();
            if (data != null) {
              final found = Profile(
                gymId: data['gymId'],
                clientId: data['clientId'],
              );
              final locksAt = (data['gymLocksAt'] as Timestamp?)?.toDate();
              if (found == profile && locksAt == _locksAt) return;
              if (found != profile && found.isInstructor) {
                _watchFee(user.uid);
                _watchModules(user.uid);
              }
              profile = found;
              _locksAt = locksAt;
              if (!locked) changesLost = false;
              _waitForLock();
              _set(AccountStatus.ready);
            } else if (!doc.metadata.isFromCache) {
              // Only the server can say that a login has no role yet.
              _set(AccountStatus.needsRole);
            }
          },
          onError: (_) {
            if (_deleting) return;
            if (_auth.currentUser?.uid == user.uid) _set(AccountStatus.failed);
          },
        );
  }

  /// Nothing arrives from Firebase when the date passes, so the app watches the
  /// clock. It looks at least once an hour, because a timer stands still while
  /// the phone sleeps.
  void _waitForLock() {
    _lockTimer?.cancel();
    final at = _locksAt;
    if (at == null || locked) return;
    final left = at.difference(DateTime.now()) + const Duration(seconds: 1);
    const hour = Duration(hours: 1);
    _lockTimer = Timer(left < hour ? left : hour, checkLock);
  }

  /// Also called when the app comes back to the screen.
  void checkLock() {
    _waitForLock();
    if (locked) notifyListeners();
  }

  void _watchFee(String gymId) {
    var asked = false;
    _feeSub?.cancel();
    _feeSub = db.collection('billing').doc(gymId).snapshots().listen(
      (doc) {
        if (doc.data() case final data?) {
          fee = MonthlyFee.fromJson(data);
          notifyListeners();
        } else if (!doc.metadata.isFromCache && !asked) {
          asked = true;
          // Until the payment functions are in Firebase this fails, and the
          // gym simply stays open.
          _functions.httpsCallable('openBilling').call<void>().ignore();
        }
      },
      // Refused until the rules for it are in Firebase.
      onError: (_) {},
    );
  }

  void _watchModules(String gymId) {
    _modulesSub?.cancel();
    _modulesSub = db.collection('modules').doc(gymId).snapshots().listen(
      (doc) {
        modules = switch (doc.data()) {
          final data? => GymModules.fromJson(data),
          null => null,
        };
        notifyListeners();
      },
      // Refused until the rules for it are in Firebase, and then nothing shows.
      onError: (_) {},
    );
  }

  /// All a client can see while the gym is locked. Null without a plan.
  Future<String?> todaysWorkoutName() async {
    final answer = await _functions
        .httpsCallable('todaysWorkout')
        .call<Object?>()
        .timeout(const Duration(seconds: 20));
    return (answer.data as Map?)?['name'] as String?;
  }

  /// Asks the gym's web office, FitOffice, for this client's check-in: which
  /// ways their gym takes, an email code, or checking in or out. `checkin/` in
  /// Firebase does the work.
  Future<Map<String, Object?>> gymCheckIn(Map<String, Object?> data) async {
    try {
      final answer = await _functions
          .httpsCallable('memberCheckIn')
          .call<Object?>(data)
          .timeout(const Duration(seconds: 20));
      return Map<String, Object?>.from(answer.data as Map? ?? const {});
    } on TimeoutException {
      throw const AccountProblem(_offline);
    } on FirebaseFunctionsException catch (e, s) {
      throw AccountProblem(switch (e.code) {
        'failed-precondition' => e.message ?? "That didn't work. Try again.",
        'unavailable' || 'deadline-exceeded' => _offline,
        // Until `checkin/` is in Firebase.
        'not-found' => "Your gym doesn't take check-ins from the app yet.",
        _ => _unexpected(e, s, 'Checking in'),
      });
    }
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

  String get uid => _auth.currentUser!.uid;

  /// Tidies up while the login still works.
  Future<void> Function()? beforeSignOut;

  Future<void> signOut() async {
    try {
      await beforeSignOut?.call().timeout(const Duration(seconds: 4));
    } catch (e, s) {
      if (e is! TimeoutException) report('Logging out', e, s);
    }
    await _auth.signOut();
  }

  bool _deleting = false;

  /// Deletes this login and its data, then logs out. An instructor's login takes
  /// the whole gym with it. `accounts/` in Firebase does the work.
  Future<void> delete(String password) async {
    await _explain(() async {
      final user = _auth.currentUser!;
      await user.reauthenticateWithCredential(
        EmailAuthProvider.credential(email: user.email!, password: password),
      );
      // The function goes by when the password was last typed.
      await user.getIdToken(true);
    });
    // The profile goes before the login does. Without this the app would ask
    // the person to choose a role in between.
    _deleting = true;
    try {
      await _functions
          .httpsCallable(
            'deleteAccount',
            options: HttpsCallableOptions(timeout: const Duration(minutes: 5)),
          )
          .call<void>();
      if (profile?.clientId case final id? when !kIsWeb) {
        try {
          await const RouteFiles().forget(id);
        } catch (e, s) {
          report('Deleting routes', e.runtimeType, s);
        }
      }
      await signOut();
    } on FirebaseFunctionsException catch (e, s) {
      throw AccountProblem(switch (e.code) {
        'unavailable' || 'deadline-exceeded' => _offline,
        _ => _unexpected(e, s, 'Deleting an account'),
      });
    } finally {
      _deleting = false;
    }
  }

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

  static String _unexpected(
    FirebaseException e,
    StackTrace s, [
    String doing = 'Logging in or joining',
  ]) {
    report(doing, e, s);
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
    _feeSub?.cancel();
    _modulesSub?.cancel();
    _lockTimer?.cancel();
    super.dispose();
  }
}
