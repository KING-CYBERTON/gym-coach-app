import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

typedef Json = Map<String, dynamic>;

/// All records of one collection, as they are now.
typedef Snapshot = ({String collection, List<Json> records});

const collections = ['exercises', 'plans', 'clients', 'workouts', 'foodPlans'];

/// Where records are kept: on this device for the trial, or in Firestore for
/// people who are logged in.
abstract class Repository {
  /// Sends every collection once, then again whenever it changes.
  Stream<Snapshot> watch();
  Future<void> put(String collection, String id, Json record);
  Future<void> remove(String collection, String id);
}

/// Keeps everything in memory. Used by tests, and by the trial underneath
/// [LocalRepository].
class MemoryRepository implements Repository {
  MemoryRepository([Map<String, List<Json>> data = const {}]) {
    fill(data);
  }

  final Map<String, Map<String, Json>> _data = {};
  final _changes = StreamController<Snapshot>.broadcast(sync: true);

  // Records pass through JSON so callers never share live objects.
  static Json _copy(Json record) => jsonDecode(jsonEncode(record));

  Snapshot _snapshot(String collection) => (
    collection: collection,
    records: [...?_data[collection]?.values.map(_copy)],
  );

  Map<String, List<Json>> get everything => {
    for (final c in collections) c: _snapshot(c).records,
  };

  void fill(Map<String, List<Json>> data) {
    for (final c in collections) {
      _data[c] = {for (final r in data[c] ?? const []) r['id']: _copy(r)};
      _changes.add(_snapshot(c));
    }
  }

  @override
  Stream<Snapshot> watch() => Stream.multi((out) {
    for (final c in collections) {
      out.add(_snapshot(c));
    }
    final sub = _changes.stream.listen(out.add);
    out.onCancel = sub.cancel;
  });

  @override
  Future<void> put(String collection, String id, Json record) async {
    _data[collection]![id] = _copy(record);
    _changes.add(_snapshot(collection));
  }

  @override
  Future<void> remove(String collection, String id) async {
    _data[collection]!.remove(id);
    _changes.add(_snapshot(collection));
  }
}

/// The trial: made-up clients, kept on this device.
class LocalRepository extends MemoryRepository {
  LocalRepository._(super.data);

  static const _key = 'gym_coach_v3';

  static Future<LocalRepository> open(Map<String, List<Json>> samples) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_key);
      if (saved != null) {
        final all = jsonDecode(saved) as Map<String, dynamic>;
        return LocalRepository._({
          for (final e in all.entries) e.key: [...(e.value as List).cast()],
        });
      }
    } catch (_) {
      // Some browsers block storage, for example in private windows. The app
      // still works, but changes last only until it is closed.
    }
    return LocalRepository._(samples);
  }

  Future<void> _save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, jsonEncode(everything));
    } catch (_) {}
  }

  Future<void> startOver(Map<String, List<Json>> samples) async {
    fill(samples);
    await _save();
  }

  @override
  Future<void> put(String collection, String id, Json record) async {
    await super.put(collection, id, record);
    await _save();
  }

  @override
  Future<void> remove(String collection, String id) async {
    await super.remove(collection, id);
    await _save();
  }
}
