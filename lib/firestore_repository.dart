import 'package:async/async.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import 'repository.dart';

/// One gym's records in Firestore. Firestore keeps its own copy on the phone,
/// so the app goes on working when the gym's connection drops and sends the
/// changes later.
///
/// A client's login passes [clientId]. The security rules refuse anything
/// wider, so the queries here must match `firestore.rules`.
class FirestoreRepository implements Repository {
  FirestoreRepository(
    FirebaseFirestore db, {
    required String gymId,
    this.clientId,
    this.now = DateTime.now,
  }) : _gym = db.collection('gyms').doc(gymId);

  final DocumentReference<Json> _gym;
  final String? clientId;
  final DateTime Function() now;

  @override
  Stream<Snapshot> watch() => StreamGroup.merge([
    _all('exercises', _gym.collection('exercises')),
    _all('plans', _gym.collection('plans')),
    if (clientId case final id?) ...[
      _one('clients', id),
      _one('foodPlans', id),
      _all(
        'workouts',
        _gym.collection('workouts').where('clientId', isEqualTo: id),
      ),
    ] else ...[
      _all('clients', _gym.collection('clients')),
      _all('foodPlans', _gym.collection('foodPlans')),
      // Older workouts aren't on any screen yet, and every one read costs.
      // Five weeks is enough to know which plan day comes next.
      _all(
        'workouts',
        _gym
            .collection('workouts')
            .where(
              'startedAt',
              isGreaterThan: now()
                  .subtract(const Duration(days: 35))
                  .toUtc()
                  .toIso8601String(),
            ),
      ),
    ],
  ]);

  Stream<Snapshot> _one(String name, String id) => _gym
      .collection(name)
      .doc(id)
      .snapshots()
      .map((d) => (collection: name, records: [?d.data()]));

  Stream<Snapshot> _all(String name, Query<Json> query) =>
      query.snapshots().map(
        (s) => (collection: name, records: [for (final d in s.docs) d.data()]),
      );

  @override
  Future<void> put(String collection, String id, Json record) =>
      _gym.collection(collection).doc(id).set(record);

  @override
  Future<void> remove(String collection, String id) =>
      _gym.collection(collection).doc(id).delete();
}
