import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:path_provider/path_provider.dart';

import 'models.dart';
import 'report.dart';
import 'store.dart';

/// One place the phone says it was. [accuracy] is how far off it may be, in
/// metres.
typedef Fix = ({double lat, double lon, double accuracy, DateTime at});

typedef RoutePoint = ({LatLng place, DateTime at});

const _distance = Distance(roundResult: false, calculator: Haversine());

/// Where a client walked during one exercise. It stays on their phone: it is
/// never put in the [Store], so neither the instructor nor the server gets it.
class WalkRoute {
  WalkRoute({
    required this.workoutId,
    required this.itemId,
    required this.name,
    required this.startedAt,
    List<List<RoutePoint>>? parts,
  }) : parts = parts ?? [];

  final String workoutId;
  final String itemId;
  final String name;
  final DateTime startedAt;

  /// A new part starts wherever the recording was stopped for a while, so the
  /// map doesn't draw a line through places nobody walked.
  final List<List<RoutePoint>> parts;

  String get id => '$workoutId-$itemId';

  /// The parts long enough to draw.
  List<List<LatLng>> get lines => [
    for (final part in parts)
      if (part.length > 1) [for (final p in part) p.place],
  ];

  bool get isEmpty => lines.isEmpty;

  double get metres {
    var sum = 0.0;
    for (final line in lines) {
      for (var i = 1; i < line.length; i++) {
        sum += _distance(line[i - 1], line[i]);
      }
    }
    return sum;
  }

  Duration get time => parts
      .where((p) => p.length > 1)
      .fold(Duration.zero, (t, p) => t + p.last.at.difference(p.first.at));

  /// Fixes worse than this would draw a zigzag through the houses.
  static const worstAccuracy = 35.0;

  /// Closer than this is the phone standing still.
  static const _nearest = 5.0;

  /// Metres a second. Faster than anyone runs, so the phone was wrong or the
  /// client got a lift.
  static const _fastest = 12.0;

  /// Returns whether the fix was good enough to keep.
  bool add(Fix fix) {
    if (fix.accuracy > worstAccuracy) return false;
    final point = (place: LatLng(fix.lat, fix.lon), at: fix.at);
    if (parts.isEmpty) parts.add([]);
    if (parts.last.lastOrNull case final last?) {
      final metres = _distance(last.place, point.place);
      if (metres < _nearest) return false;
      final seconds = point.at.difference(last.at).inMilliseconds / 1000;
      if (metres / max(seconds, 1) > _fastest) parts.add([]);
    }
    parts.last.add(point);
    return true;
  }

  void startPart() {
    if (parts.lastOrNull?.isNotEmpty ?? true) parts.add([]);
  }

  Map<String, dynamic> toJson() => {
    'workoutId': workoutId,
    'itemId': itemId,
    'name': name,
    'startedAt': startedAt.millisecondsSinceEpoch,
    'parts': [
      for (final part in parts)
        [
          for (final p in part)
            [p.place.latitude, p.place.longitude, p.at.millisecondsSinceEpoch],
        ],
    ],
  };

  factory WalkRoute.fromJson(Map<String, dynamic> j) => WalkRoute(
    workoutId: j['workoutId'],
    itemId: j['itemId'],
    name: j['name'],
    startedAt: DateTime.fromMillisecondsSinceEpoch(j['startedAt']),
    parts: [
      for (final part in j['parts'] as List)
        [
          for (final p in part as List)
            (
              place: LatLng((p[0] as num).toDouble(), (p[1] as num).toDouble()),
              at: DateTime.fromMillisecondsSinceEpoch(p[2] as int),
            ),
        ],
    ],
  );
}

/// "640 m", or "1.24 km".
String formatDistance(double metres) => metres < 1000
    ? '${metres.round()} m'
    : '${(metres / 1000).toStringAsFixed(2)} km';

/// "1.24 km · 14 min"
String describeRoute(WalkRoute r) => [
  formatDistance(r.metres),
  if (r.time.inMinutes > 0) '${r.time.inMinutes} min',
].join(' · ');

/// Where routes are kept.
abstract class RouteKeeper {
  Future<List<WalkRoute>> load(String clientId);
  Future<void> save(String clientId, WalkRoute route);
  Future<void> delete(String clientId, WalkRoute route);

  /// Deletes everything a client recorded on this phone.
  Future<void> forget(String clientId);
}

/// Keeps each route in a file inside the app. Android's backup leaves the
/// folder out: see `res/xml/backup_rules.xml`.
class RouteFiles implements RouteKeeper {
  const RouteFiles({this.folder = getApplicationSupportDirectory});

  final Future<Directory> Function() folder;

  // Each client's own, in case two people share a phone.
  Future<Directory> _of(String clientId) async => Directory(
    '${(await folder()).path}/routes/${Uri.encodeComponent(clientId)}',
  );

  Future<File> _file(String clientId, WalkRoute r) async =>
      File('${(await _of(clientId)).path}/${Uri.encodeComponent(r.id)}.json');

  @override
  Future<List<WalkRoute>> load(String clientId) async {
    final dir = await _of(clientId);
    if (!await dir.exists()) return [];
    final routes = <WalkRoute>[];
    await for (final f in dir.list()) {
      if (f is! File || !f.path.endsWith('.json')) continue;
      try {
        routes.add(WalkRoute.fromJson(jsonDecode(await f.readAsString())));
      } catch (e, s) {
        // One unreadable file mustn't hide the other walks.
        report('Reading a route', e.runtimeType, s);
      }
    }
    return routes;
  }

  @override
  Future<void> save(String clientId, WalkRoute route) async {
    final json = jsonEncode(route);
    final file = await _file(clientId, route);
    await file.parent.create(recursive: true);
    // Written beside it first, so the phone dying halfway loses nothing.
    final fresh = File('${file.path}.new');
    await fresh.writeAsString(json, flush: true);
    await fresh.rename(file.path);
  }

  @override
  Future<void> delete(String clientId, WalkRoute route) async {
    final file = await _file(clientId, route);
    if (await file.exists()) await file.delete();
  }

  @override
  Future<void> forget(String clientId) async {
    final dir = await _of(clientId);
    if (await dir.exists()) await dir.delete(recursive: true);
  }
}

enum LocationAccess {
  allowed,
  notAllowed,

  /// Only roughly where the phone is, which is too rough for a route.
  roughOnly,

  /// Location is switched off for the whole phone.
  off,
}

/// The phone's location.
abstract class LocationSource {
  /// Whether this phone can record a route at all.
  bool get available;

  /// With [ask], the phone asks the client first when it needs to.
  Future<LocationAccess> access({bool ask = false});

  /// Goes on while the screen is off, with a notification that says so.
  Stream<Fix> fixes();
}

class PhoneLocation implements LocationSource {
  const PhoneLocation();

  @override
  bool get available =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  Future<LocationAccess> access({bool ask = false}) async {
    var p = await Geolocator.checkPermission();
    if (ask && p == LocationPermission.denied) {
      p = await Geolocator.requestPermission();
    }
    if (p != LocationPermission.whileInUse && p != LocationPermission.always) {
      return LocationAccess.notAllowed;
    }
    if (await Geolocator.getLocationAccuracy() ==
        LocationAccuracyStatus.reduced) {
      return LocationAccess.roughOnly;
    }
    return await Geolocator.isLocationServiceEnabled()
        ? LocationAccess.allowed
        : LocationAccess.off;
  }

  @override
  Stream<Fix> fixes() =>
      Geolocator.getPositionStream(
        locationSettings: AndroidSettings(
          accuracy: LocationAccuracy.best,
          distanceFilter: 5,
          intervalDuration: const Duration(seconds: 3),
          // Without this Android stops sending places once the screen is off.
          // It needs no "all the time" permission, because the client starts
          // it while the app is open.
          foregroundNotificationConfig: const ForegroundNotificationConfig(
            notificationTitle: 'Mapping your walk',
            notificationText: 'Open Gym Coach to stop.',
            notificationChannelName: 'Walk being mapped',
            notificationIcon: AndroidResource(name: 'ic_reminder'),
            enableWakeLock: true,
            setOngoing: true,
          ),
        ),
      ).map(
        (p) => (
          lat: p.latitude,
          lon: p.longitude,
          accuracy: p.accuracy,
          at: p.timestamp,
        ),
      );
}

enum RouteState {
  /// The exercise under way isn't a walking one, or this isn't a phone that
  /// can record.
  notNeeded,

  /// The client hasn't asked for a map of this walk.
  off,
  refused,
  roughOnly,
  locationOff,
  recording,
  failed,
}

/// Records where the client walks, once they ask for it, until they press
/// Stop, move on from the walking exercise, or close the app.
class RouteTracker extends ChangeNotifier {
  RouteTracker(
    this.store,
    this.clientId, {
    this.source = const PhoneLocation(),
    this.keeper = const RouteFiles(),
    this.saveEvery = const Duration(seconds: 10),
    this.longest = const Duration(hours: 4),
  }) {
    if (!source.available) return;
    store.addListener(_check);
    _check();
    unawaited(_load());
  }

  final Store store;
  final String clientId;
  final LocationSource source;
  final RouteKeeper keeper;
  final Duration saveEvery;

  /// Stops by itself after this, so a forgotten walk doesn't drain the phone.
  final Duration longest;

  RouteState state = RouteState.notNeeded;

  final Map<String, WalkRoute> _routes = {};
  Workout? _workout;
  String? _itemId;
  WalkRoute? _recording;
  StreamSubscription<Fix>? _sub;
  Timer? _timer;
  Timer? _limit;
  bool _asking = false;
  bool _disposed = false;
  Future<void> _last = Future.value();

  /// Every walk with a line to draw, newest first.
  List<WalkRoute> get routes =>
      [..._routes.values.where((r) => !r.isEmpty)]
        ..sort((a, b) => b.startedAt.compareTo(a.startedAt));

  WalkRoute? route(String workoutId, String itemId) =>
      _routes['$workoutId-$itemId'];

  Future<void> _load() async {
    try {
      final saved = await keeper.load(clientId);
      if (_disposed) return;
      for (final r in saved) {
        // A walk started while this was loading goes on from what was saved.
        if (_routes[r.id] case final live?) {
          live.parts.insertAll(0, r.parts);
        } else {
          _routes[r.id] = r;
        }
      }
      notifyListeners();
    } catch (e, s) {
      report('Loading routes', e.runtimeType, s);
    }
  }

  void _check() {
    if (!store.ready) return;
    final today = store.todaysWorkout(clientId);
    final w = today == null || today.finished || !today.currentItem.countsSteps
        ? null
        : today;
    final itemId = w?.currentItem.id;
    if (w?.id == _workout?.id && itemId == _itemId) return;
    _stop();
    _workout = w;
    _itemId = itemId;
    _set(w == null ? RouteState.notNeeded : RouteState.off);
  }

  /// Has the phone ask for the client's location if it has to, then records.
  Future<void> start() async {
    final (w, itemId) = (_workout, _itemId);
    if (w == null || itemId == null || _sub != null || _asking) return;
    _asking = true;
    LocationAccess? access;
    try {
      access = await source.access(ask: true);
    } catch (e, s) {
      report('Asking for location', e.runtimeType, s);
    } finally {
      _asking = false;
    }
    if (_disposed || _workout?.id != w.id || _itemId != itemId) return;
    switch (access) {
      case LocationAccess.allowed:
        _record(w, itemId);
      case LocationAccess.notAllowed:
        _set(RouteState.refused);
      case LocationAccess.roughOnly:
        _set(RouteState.roughOnly);
      case LocationAccess.off:
        _set(RouteState.locationOff);
      case null:
        _set(RouteState.failed);
    }
  }

  void _record(Workout w, String itemId) {
    final route = _recording = _routes.putIfAbsent(
      '${w.id}-$itemId',
      () => WalkRoute(
        workoutId: w.id,
        itemId: itemId,
        name: w.items.firstWhere((i) => i.id == itemId).name,
        startedAt: store.now(),
      ),
    )..startPart();
    _sub = source.fixes().listen(
      (fix) {
        if (!route.add(fix)) return;
        notifyListeners();
        _timer ??= Timer(saveEvery, _save);
      },
      onError: (Object e, StackTrace s) {
        final off = e is LocationServiceDisabledException;
        if (!off) report('Mapping a walk', e.runtimeType, s);
        _stop();
        _set(off ? RouteState.locationOff : RouteState.failed);
      },
    );
    _limit = Timer(longest, stop);
    _set(RouteState.recording);
  }

  void stop() {
    if (_sub == null) return;
    _stop();
    _set(RouteState.off);
  }

  void _stop() {
    _limit?.cancel();
    unawaited(_sub?.cancel());
    _sub = null;
    _save();
    _recording = null;
  }

  void _save() {
    _timer?.cancel();
    _timer = null;
    final route = _recording;
    if (route == null || route.isEmpty) return;
    _then('Saving a route', () => keeper.save(clientId, route));
  }

  Future<void> delete(WalkRoute route) {
    if (route == _recording) {
      _recording = null;
      stop();
    }
    _routes.remove(route.id);
    notifyListeners();
    return _then('Deleting a route', () => keeper.delete(clientId, route));
  }

  /// One after another, so a save can't bring back a deleted route. Reports
  /// leave out the error's text, which could name a place.
  Future<void> _then(String doing, Future<void> Function() work) =>
      _last = _last.then((_) => work()).catchError((Object e, StackTrace s) {
        report(doing, e.runtimeType, s);
      });

  void _set(RouteState s) {
    if (_disposed || state == s) return;
    state = s;
    notifyListeners();
  }

  @override
  void dispose() {
    store.removeListener(_check);
    _stop();
    _disposed = true;
    super.dispose();
  }
}

class RoutesScope extends InheritedNotifier<RouteTracker> {
  const RoutesScope({
    super.key,
    required RouteTracker tracker,
    required super.child,
  }) : super(notifier: tracker);

  /// Null where nothing is recorded, like on the instructor's phone.
  static RouteTracker? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<RoutesScope>()?.notifier;
}
