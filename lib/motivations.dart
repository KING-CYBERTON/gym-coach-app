/// A member's own reasons for training, in their own words, voice or face.
///
/// They are kept on the member's phone, in the app's private folder, which
/// other apps can't read and Android leaves out of its online backup. Nobody
/// else sees them, their instructor included. A member can copy one online so
/// they can get it back on a new phone, one recording at a time and only when
/// they ask. Only their own login can open that copy.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';

import 'report.dart';

enum MotivationKind {
  text('Words'),
  audio('Voice note'),
  video('Video');

  const MotivationKind(this.label);
  final String label;
}

/// The longest voice note or video. Long enough for a story, short enough to
/// listen to before every workout.
const maxMotivationLength = Duration(minutes: 2);

/// The most words one note can hold.
const maxMotivationText = 1000;

class Motivation {
  Motivation({
    required this.id,
    required this.kind,
    required this.createdAt,
    this.text = '',
    this.file,
    this.milestone,
    this.playAtStart = true,
    this.backup,
  });

  final String id;
  final MotivationKind kind;
  final DateTime createdAt;

  /// The words, for [MotivationKind.text]. Empty for a recording.
  final String text;

  /// The recording's name in the phone's private folder. Null for words.
  final String? file;

  /// Set when it was made at a milestone, like "25 workouts".
  final String? milestone;

  /// Plays when the member starts a workout.
  bool playAtStart;

  /// Where the online copy is. Null while it is on the phone only.
  String? backup;

  bool get backedUp => backup != null;

  /// What the list shows for it.
  String get title => switch (kind) {
    MotivationKind.text => text,
    _ => milestone == null ? kind.label : '${kind.label} at $milestone',
  };

  Map<String, dynamic> toJson() => {
    'id': id,
    'kind': kind.name,
    'createdAt': createdAt.toUtc().toIso8601String(),
    'text': text,
    'file': file,
    'milestone': milestone,
    'playAtStart': playAtStart,
    'backup': backup,
  };

  factory Motivation.fromJson(Map<String, dynamic> j) => Motivation(
    id: j['id'],
    kind: MotivationKind.values.byName(j['kind']),
    createdAt: DateTime.parse(j['createdAt']).toLocal(),
    text: j['text'] ?? '',
    file: j['file'],
    milestone: j['milestone'],
    playAtStart: j['playAtStart'] ?? true,
    backup: j['backup'],
  );
}

/// Finished workouts worth marking: the first, 5, 10, 25, 50 and 75, then
/// every 50.
bool isMilestone(int workouts) =>
    const {1, 5, 10, 25, 50, 75}.contains(workouts) ||
    (workouts >= 100 && workouts % 50 == 0);

String milestoneLabel(int workouts) =>
    workouts == 1 ? 'your first workout' : '$workouts workouts';

/// True when an online copy failed only because the phone is offline, which
/// sorts itself out. Anything else is worth a report.
bool isConnectionProblem(Object error) =>
    error is SocketException ||
    (error is FirebaseException && error.code == 'retry-limit-exceeded') ||
    '$error'.contains('retry-limit-exceeded');

/// Why an online copy couldn't be made, deleted or brought back, and what the
/// member can do: the second sentence of the message they see.
String backupProblem(Object error) {
  if (isConnectionProblem(error)) {
    return 'Check your connection, then try again.';
  }
  return switch (error is FirebaseException ? error.code : null) {
    'unauthenticated' => 'Log out and log in again, then try again.',
    'unauthorized' =>
      "Gym Coach's online storage refused it. The problem is on our side, "
          'not your phone, and it has been reported.',
    'quota-exceeded' =>
      "Gym Coach's online storage is full. The problem is on our side, and "
          'it has been reported.',
    _ =>
      'Something went wrong on our side, and it has been reported. Try again '
          'later.',
  };
}

/// The phone's private folder for one login's recordings.
abstract class MotivationFiles {
  /// The saved list, or null before anything was saved.
  Future<String?> read();
  Future<void> write(String index);

  /// Moves a new recording in from [from] and returns its name.
  Future<String> keep(String from, String name);

  /// The full path of a kept recording.
  Future<String> pathOf(String name);
  Future<void> delete(String name);

  /// Removes the folder and everything in it.
  Future<void> clear();
}

class DeviceMotivationFiles implements MotivationFiles {
  /// [folder] keeps two logins on one phone apart.
  DeviceMotivationFiles(this.folder);

  final String folder;

  // The support folder is the one Android calls "files". The backup rules in
  // `android/app/src/main/res/xml` keep `motivations/` out of Google's online
  // backup, so the recordings stay on the phone.
  late final Future<Directory> _dir = () async {
    final d = Directory(
      '${(await getApplicationSupportDirectory()).path}/motivations/$folder',
    );
    await d.create(recursive: true);
    return d;
  }();

  Future<File> _index() async => File('${(await _dir).path}/index.json');

  @override
  Future<String?> read() async {
    final f = await _index();
    return await f.exists() ? f.readAsString() : null;
  }

  @override
  Future<void> write(String index) async {
    // Written beside it first, so a phone that dies mid-write keeps the old one.
    final f = await _index();
    final next = File('${f.path}.new');
    await next.writeAsString(index, flush: true);
    await next.rename(f.path);
  }

  @override
  Future<String> keep(String from, String name) async {
    final to = await pathOf(name);
    try {
      await File(from).rename(to);
    } on FileSystemException {
      // A different storage area. Copied, then the original is cleared up.
      await File(from).copy(to);
      await File(from).delete().then((_) {}, onError: (_) {});
    }
    return name;
  }

  @override
  Future<String> pathOf(String name) async => '${(await _dir).path}/$name';

  @override
  Future<void> delete(String name) async {
    final f = File(await pathOf(name));
    if (await f.exists()) await f.delete();
  }

  @override
  Future<void> clear() async {
    final d = await _dir;
    if (await d.exists()) await d.delete(recursive: true);
  }
}

/// One online copy, as [MotivationBackup.list] finds it.
typedef BackedUp = ({Motivation motivation, String path});

/// The online copies. Each login has its own folder that only it can open.
abstract class MotivationBackup {
  /// Returns where the copy went. [filePath] is the recording, null for words.
  Future<String> upload(
    Motivation m, {
    String? filePath,
    void Function(double done)? onProgress,
  });
  Future<void> remove(String path);
  Future<List<BackedUp>> list();

  /// Writes a recording's copy to [toPath]. Returns the words of a note.
  Future<String> download(String path, {String? toPath});
}

/// `users/{uid}/motivations/{id}/{file}` in Firebase Storage. `storage.rules`
/// lets only that login open it.
class FirebaseMotivationBackup implements MotivationBackup {
  FirebaseMotivationBackup(this._storage, {required this.uid});

  final FirebaseStorage _storage;
  final String uid;

  Reference get _folder => _storage.ref('users/$uid/motivations');

  static const _names = {
    MotivationKind.text: 'words.txt',
    MotivationKind.audio: 'voice.m4a',
    MotivationKind.video: 'video.mp4',
  };
  static const _types = {
    MotivationKind.text: 'text/plain; charset=utf-8',
    MotivationKind.audio: 'audio/mp4',
    MotivationKind.video: 'video/mp4',
  };

  @override
  Future<String> upload(
    Motivation m, {
    String? filePath,
    void Function(double done)? onProgress,
  }) async {
    final ref = _folder.child('${m.id}/${_names[m.kind]}');
    final about = SettableMetadata(
      contentType: _types[m.kind],
      customMetadata: {
        'kind': m.kind.name,
        'createdAt': m.createdAt.toUtc().toIso8601String(),
        'milestone': ?m.milestone,
      },
    );
    final task = filePath == null
        ? ref.putData(utf8.encode(m.text), about)
        : ref.putFile(File(filePath), about);
    final sub = task.snapshotEvents.listen((s) {
      if (s.totalBytes > 0) onProgress?.call(s.bytesTransferred / s.totalBytes);
    }, onError: (_) {});
    try {
      await task;
    } finally {
      await sub.cancel();
    }
    return ref.fullPath;
  }

  @override
  Future<void> remove(String path) async {
    try {
      await _storage.ref(path).delete();
    } on FirebaseException catch (e) {
      // Already gone, perhaps from another phone.
      if (e.code != 'object-not-found') rethrow;
    }
  }

  @override
  Future<List<BackedUp>> list() async {
    final found = <BackedUp>[];
    for (final folder in (await _folder.listAll()).prefixes) {
      for (final item in (await folder.listAll()).items) {
        final about = (await item.getMetadata()).customMetadata ?? {};
        final kind = MotivationKind.values.asNameMap()[about['kind']];
        if (kind == null) continue;
        found.add((
          motivation: Motivation(
            id: folder.name,
            kind: kind,
            createdAt:
                DateTime.tryParse(about['createdAt'] ?? '')?.toLocal() ??
                DateTime.now(),
            milestone: about['milestone'],
            playAtStart: false,
            backup: item.fullPath,
          ),
          path: item.fullPath,
        ));
      }
    }
    return found;
  }

  @override
  Future<String> download(String path, {String? toPath}) async {
    final ref = _storage.ref(path);
    if (toPath == null) {
      return utf8.decode((await ref.getData(maxMotivationText * 8))!);
    }
    await ref.writeToFile(File(toPath));
    return '';
  }
}

/// The member's motivations, oldest first, and what they chose about them.
class Motivations extends ChangeNotifier {
  Motivations(this._files, {this.backup, DateTime Function()? now})
    : now = now ?? DateTime.now;

  final MotivationFiles _files;

  /// Null where there is nowhere to copy them, as in the trial.
  final MotivationBackup? backup;
  final DateTime Function() now;

  final List<Motivation> _all = [];

  /// False until [load] has finished, and for good where the phone gives the
  /// app no folder for them, as in a browser.
  bool available = false;

  /// The member's own switch for playing them at the start of a workout.
  bool playAtStart = true;

  /// Set once the member has answered the question of why they train, by
  /// recording or by "Not now".
  bool askedWhy = false;

  /// Milestones already offered, by number of workouts.
  final Set<int> _milestonesAsked = {};

  /// Ids of motivations being copied online or taken off.
  final Set<String> busy = {};

  bool _disposed = false;
  Future<void> _saving = Future.value();

  static final _random = Random();
  String _newId() =>
      '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}'
      '${_random.nextInt(1 << 30).toRadixString(36)}';

  /// Newest first, for the list.
  List<Motivation> get all => _all.reversed.toList();
  bool get isEmpty => _all.isEmpty;

  /// What plays when a workout starts, oldest first, so the story builds from
  /// the reason they started.
  List<Motivation> get startMix =>
      playAtStart ? _all.where((m) => m.playAtStart).toList() : const [];

  Future<void> load() async {
    try {
      final saved = await _files.read();
      if (saved != null) {
        final j = jsonDecode(saved) as Map<String, dynamic>;
        _all
          ..clear()
          ..addAll([
            for (final m in j['items'] as List)
              Motivation.fromJson(Map<String, dynamic>.from(m)),
          ]);
        playAtStart = j['playAtStart'] ?? true;
        askedWhy = j['askedWhy'] ?? false;
        _milestonesAsked
          ..clear()
          ..addAll((j['milestonesAsked'] as List? ?? const []).cast<int>());
      }
      available = true;
    } on MissingPluginException {
      // No private folder here, as in a browser or a test.
    } catch (e, s) {
      report('Opening motivations', e, s);
    }
    _changed();
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  Map<String, dynamic> _index() => {
    'version': 1,
    'playAtStart': playAtStart,
    'askedWhy': askedWhy,
    'milestonesAsked': [..._milestonesAsked]..sort(),
    'items': [for (final m in _all) m.toJson()],
  };

  /// Saves one change after another, so an older list never wins.
  Future<void> _save() {
    final index = jsonEncode(_index());
    _changed();
    return _saving = _saving.then((_) => _files.write(index)).catchError((
      Object e,
      StackTrace s,
    ) {
      report('Saving motivations', e, s);
    });
  }

  Future<Motivation> addText(String text, {String? milestone}) async {
    final m = Motivation(
      id: _newId(),
      kind: MotivationKind.text,
      createdAt: now(),
      text: text.trim(),
      milestone: milestone,
    );
    _all.add(m);
    askedWhy = true;
    await _save();
    return m;
  }

  /// Moves a finished recording at [path] into the private folder.
  Future<Motivation> addRecording(
    MotivationKind kind,
    String path, {
    String? milestone,
  }) async {
    final id = _newId();
    final name = await _files.keep(path, _fileName(id, kind));
    final m = Motivation(
      id: id,
      kind: kind,
      createdAt: now(),
      file: name,
      milestone: milestone,
    );
    _all.add(m);
    askedWhy = true;
    await _save();
    return m;
  }

  static String _fileName(String id, MotivationKind kind) =>
      '$id.${kind == MotivationKind.audio ? 'm4a' : 'mp4'}';

  Future<String?> pathOf(Motivation m) async =>
      m.file == null ? null : _files.pathOf(m.file!);

  Future<void> setPlayAtStart(Motivation m, bool on) {
    m.playAtStart = on;
    return _save();
  }

  Future<void> setPlaysAtStart(bool on) {
    playAtStart = on;
    return _save();
  }

  /// Takes it off the phone. [backupToo] also deletes the online copy.
  Future<void> remove(Motivation m, {bool backupToo = true}) async {
    _all.removeWhere((other) => other.id == m.id);
    await _save();
    if (m.file case final file?) {
      await _files.delete(file).catchError((Object e, StackTrace s) {
        report('Deleting a motivation', e, s);
      });
    }
    if (backupToo && m.backup != null) await deleteBackup(m);
  }

  /// Copies it online. Throws when it can't, for the screen to explain.
  Future<void> backUp(
    Motivation m, {
    void Function(double done)? onProgress,
  }) async {
    final online = backup;
    if (online == null || m.backedUp || !busy.add(m.id)) return;
    _changed();
    try {
      m.backup = await online.upload(
        m,
        filePath: await pathOf(m),
        onProgress: onProgress,
      );
    } finally {
      busy.remove(m.id);
    }
    await _save();
  }

  /// Deletes the online copy and keeps the one on the phone.
  Future<void> deleteBackup(Motivation m) async {
    final online = backup;
    final path = m.backup;
    if (online == null || path == null || !busy.add(m.id)) return;
    _changed();
    try {
      await online.remove(path);
      m.backup = null;
    } finally {
      busy.remove(m.id);
    }
    // The motivation may already be off the phone.
    if (_all.any((other) => other.id == m.id)) {
      await _save();
    } else {
      _changed();
    }
  }

  /// Brings back online copies that aren't on this phone, for example after
  /// a new phone. Returns how many came back.
  Future<int> restore() async {
    final online = backup;
    if (online == null) return 0;
    final here = {for (final m in _all) m.id};
    var count = 0;
    for (final found in await online.list()) {
      final copy = found.motivation;
      if (here.contains(copy.id)) continue;
      final Motivation m;
      if (copy.kind == MotivationKind.text) {
        m = Motivation(
          id: copy.id,
          kind: copy.kind,
          createdAt: copy.createdAt,
          text: await online.download(found.path),
          milestone: copy.milestone,
          playAtStart: false,
          backup: found.path,
        );
      } else {
        final name = _fileName(copy.id, copy.kind);
        await online.download(found.path, toPath: await _files.pathOf(name));
        m = Motivation(
          id: copy.id,
          kind: copy.kind,
          createdAt: copy.createdAt,
          file: name,
          milestone: copy.milestone,
          playAtStart: false,
          backup: found.path,
        );
      }
      _all.add(m);
      count++;
    }
    _all.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    if (count > 0) {
      askedWhy = true;
      await _save();
    }
    return count;
  }

  /// True when [workouts] is a milestone the member hasn't been asked about.
  bool shouldAskAt(int workouts) =>
      isMilestone(workouts) && !_milestonesAsked.contains(workouts);

  Future<void> markAsked(int workouts) {
    _milestonesAsked.add(workouts);
    return _save();
  }

  Future<void> dismissWhy() {
    askedWhy = true;
    return _save();
  }

  /// Takes every recording off this phone, for when the account is deleted.
  /// Works after this has been disposed.
  Future<void> Function() get forgetOnThisPhone => _files.clear;
}

class MotivationsScope extends InheritedNotifier<Motivations> {
  const MotivationsScope({super.key, super.notifier, required super.child});

  /// Null where the feature isn't offered. Check [Motivations.available].
  static Motivations? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<MotivationsScope>()
      ?.notifier;
}
