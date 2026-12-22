import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

typedef Json = Map<String, dynamic>;

/// Where records are kept. The collections and methods match Firestore, so a
/// Firebase version can replace [LocalRepository] without touching the screens.
abstract class Repository {
  Future<Map<String, List<Json>>> load();
  Future<void> put(String collection, String id, Json record);
  Future<void> remove(String collection, String id);
  Future<void> replaceAll(Map<String, List<Json>> data);
}

/// Keeps everything in memory. Used by tests.
class MemoryRepository implements Repository {
  final Map<String, Map<String, Json>> _data = {};

  // Records pass through JSON so callers never share live objects.
  static Json _copy(Json record) => jsonDecode(jsonEncode(record));

  @override
  Future<Map<String, List<Json>>> load() async => {
    for (final e in _data.entries) e.key: [...e.value.values.map(_copy)],
  };

  @override
  Future<void> put(String collection, String id, Json record) async =>
      (_data[collection] ??= {})[id] = _copy(record);

  @override
  Future<void> remove(String collection, String id) async =>
      _data[collection]?.remove(id);

  @override
  Future<void> replaceAll(Map<String, List<Json>> data) async {
    _data
      ..clear()
      ..addAll({
        for (final e in data.entries)
          e.key: {for (final r in e.value) r['id'] as String: _copy(r)},
      });
  }
}

/// Keeps everything on this device.
class LocalRepository extends MemoryRepository {
  static const _key = 'gym_coach_v1';

  @override
  Future<Map<String, List<Json>>> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_key);
      if (saved != null) {
        final all = jsonDecode(saved) as Map<String, dynamic>;
        await super.replaceAll({
          for (final e in all.entries) e.key: [...(e.value as List).cast()],
        });
      }
    } catch (_) {
      // Some browsers block storage, for example in private windows. The app
      // still works, but changes last only until it is closed.
    }
    return super.load();
  }

  Future<void> _save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, jsonEncode(await super.load()));
    } catch (_) {}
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

  @override
  Future<void> replaceAll(Map<String, List<Json>> data) async {
    await super.replaceAll(data);
    await _save();
  }
}
