import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:in_app_update/in_app_update.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'report.dart';

/// This version's number on Google Play. The builds set it:
/// `--dart-define=BUILD=<version code>`. 0 when nobody did.
const appBuild = int.fromEnvironment('BUILD');

/// How a newer version from Google Play goes on.
enum UpdateKind {
  /// Nothing to do.
  none,

  /// Downloads while the app is in use, then asks for a restart.
  flexible,

  /// Play's full-screen update, before anything else. For versions the old
  /// one can't work without.
  immediate,
}

/// What Play says about a newer version, in the few facts the choice needs.
class PlayOffer {
  const PlayOffer({
    required this.available,
    this.versionCode,
    this.priority = 0,
    this.flexibleAllowed = false,
    this.immediateAllowed = false,
    this.downloaded = false,
  });

  final bool available;
  final int? versionCode;

  /// 0 to 5, set when the version is published through the Play Developer API.
  final int priority;
  final bool flexibleAllowed;
  final bool immediateAllowed;

  /// A flexible update already downloaded and waiting for a restart.
  final bool downloaded;

  static const nothing = PlayOffer(available: false);
}

/// Priorities from this one up count as critical, as Google suggests.
const criticalPriority = 4;

/// After saying "Not now" to an update, the person isn't asked again for this
/// long.
const askAgainAfter = Duration(days: 3);

/// Chooses how to update. A version is critical when Play gives it a high
/// priority, or when this version is older than the lowest one that may still
/// be used (`appConfig/android.minimumBuild` in Firestore).
UpdateKind chooseUpdate(
  PlayOffer offer, {
  int build = appBuild,
  int minimumBuild = 0,
  DateTime? declinedAt,
  required DateTime now,
}) {
  if (!offer.available) return UpdateKind.none;
  final critical =
      offer.priority >= criticalPriority || (build > 0 && build < minimumBuild);
  if (critical && offer.immediateAllowed) return UpdateKind.immediate;
  if (!offer.flexibleAllowed) return UpdateKind.none;
  // A critical one is offered every time, even after "Not now".
  final waiting =
      !critical &&
      declinedAt != null &&
      now.difference(declinedAt) < askAgainAfter;
  return waiting ? UpdateKind.none : UpdateKind.flexible;
}

/// Google Play's side, kept apart so the rules can be tested without it.
abstract class UpdateSource {
  Future<PlayOffer> check();

  /// Play asks the person. False when they said no.
  Future<bool> startFlexible();

  /// Play's own screen. False when the person backed out of it.
  Future<bool> immediate();

  /// Restarts the app into the downloaded version.
  Future<void> install();

  /// Fires when a flexible update has finished downloading.
  Stream<void> get downloaded;

  /// The lowest version that may still be used, or 0.
  Future<int> minimumBuild();
}

/// The real one. Works only in a copy installed from Google Play: a test APK
/// gets an error from Play, which just means no updates.
class PlayUpdates implements UpdateSource {
  PlayUpdates({this.db});

  /// Null in the trial, which then has no minimum version.
  final FirebaseFirestore? db;

  @override
  Future<PlayOffer> check() async {
    final info = await InAppUpdate.checkForUpdate();
    return PlayOffer(
      available:
          info.updateAvailability == UpdateAvailability.updateAvailable ||
          info.installStatus == InstallStatus.downloaded,
      versionCode: info.availableVersionCode,
      priority: info.updatePriority,
      flexibleAllowed: info.flexibleUpdateAllowed,
      immediateAllowed: info.immediateUpdateAllowed,
      downloaded: info.installStatus == InstallStatus.downloaded,
    );
  }

  @override
  Future<bool> startFlexible() async =>
      await InAppUpdate.startFlexibleUpdate() == AppUpdateResult.success;

  @override
  Future<bool> immediate() async =>
      await InAppUpdate.performImmediateUpdate() == AppUpdateResult.success;

  @override
  Future<void> install() => InAppUpdate.completeFlexibleUpdate();

  @override
  Stream<void> get downloaded => InAppUpdate.installUpdateListener
      .where((s) => s == InstallStatus.downloaded)
      .map((_) {});

  @override
  Future<int> minimumBuild() async {
    final db = this.db;
    if (db == null) return 0;
    final doc = await db.collection('appConfig').doc('android').get();
    final value = doc.data()?['minimumBuild'];
    return value is num ? value.toInt() : 0;
  }
}

/// Where the app stands with updates. The prompt at the bottom of every screen
/// follows it.
enum UpdateState {
  /// Nothing to show.
  idle,

  /// Downloaded. "Restart" finishes it.
  readyToInstall,

  /// A critical version the person backed out of. The app waits for it.
  required,
}

/// Looks for a newer version when the app opens and each time it comes back,
/// at most once an hour.
class AppUpdater extends ChangeNotifier {
  AppUpdater(this._source, {this.now = DateTime.now, this.build = appBuild});

  final UpdateSource _source;
  final DateTime Function() now;
  final int build;

  static const _declinedKey = 'updateDeclinedAt';
  static const checkEvery = Duration(hours: 1);

  UpdateState _state = UpdateState.idle;
  UpdateState get state => _state;

  DateTime? _checkedAt;
  bool _busy = false;
  StreamSubscription<void>? _downloads;
  bool _disposed = false;

  void _set(UpdateState s) {
    if (_disposed || s == _state) return;
    _state = s;
    notifyListeners();
  }

  /// [force] skips the once-an-hour limit, for the "Update" button.
  Future<void> check({bool force = false}) async {
    if (_busy) return;
    final at = now();
    if (!force && _checkedAt != null && at.difference(_checkedAt!) < checkEvery) {
      return;
    }
    _busy = true;
    _checkedAt = at;
    try {
      await _check(at);
    } catch (e, stack) {
      // Mostly copies not installed from Play, or no connection. Nothing for
      // the person to do, and the app works as before.
      if (e is! PlatformException && e is! MissingPluginException) {
        report('checking for an update', e, stack);
      }
    } finally {
      _busy = false;
    }
  }

  Future<void> _check(DateTime at) async {
    final offer = await _source.check();
    if (offer.downloaded) {
      _set(UpdateState.readyToInstall);
      return;
    }
    if (!offer.available) {
      _set(UpdateState.idle);
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    final declined = prefs.getInt(_declinedKey);
    int minimum = 0;
    try {
      minimum = await _source.minimumBuild();
    } catch (e, stack) {
      report('reading the lowest version allowed', e, stack);
    }
    final kind = chooseUpdate(
      offer,
      build: build,
      minimumBuild: minimum,
      declinedAt: declined == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(declined),
      now: at,
    );
    switch (kind) {
      case UpdateKind.none:
        _set(UpdateState.idle);
      case UpdateKind.immediate:
        // Play's screen replaces the app until it's updated. Backing out of it
        // leaves the app waiting, with a button to try again.
        final done = await _source.immediate();
        _set(done ? UpdateState.idle : UpdateState.required);
      case UpdateKind.flexible:
        _downloads ??= _source.downloaded.listen(
          (_) => _set(UpdateState.readyToInstall),
        );
        final accepted = await _source.startFlexible();
        if (!accepted) {
          await prefs.setInt(_declinedKey, at.millisecondsSinceEpoch);
        }
    }
  }

  /// Restarts into the downloaded version.
  Future<void> install() async {
    try {
      await _source.install();
    } catch (e, stack) {
      report('installing an update', e, stack);
    }
  }

  /// Hides the restart prompt until the next check. Play installs the update
  /// by itself the next time the app is closed.
  void later() => _set(UpdateState.idle);

  @override
  void dispose() {
    _disposed = true;
    _downloads?.cancel();
    super.dispose();
  }
}

/// Phones from Google Play only. Browsers and the iPhone have no Play.
bool get updatesFromPlay =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

/// Hands the updater to every screen's prompt.
class UpdaterScope extends InheritedWidget {
  const UpdaterScope({super.key, required this.updater, required super.child});

  final AppUpdater? updater;

  static AppUpdater? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<UpdaterScope>()?.updater;

  @override
  bool updateShouldNotify(UpdaterScope old) => old.updater != updater;
}

/// Shows, under any screen, the restart prompt or the screen that waits for a
/// critical update.
class UpdatePrompt extends StatelessWidget {
  const UpdatePrompt({super.key, required this.updater, required this.child});

  final AppUpdater? updater;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final updater = this.updater;
    if (updater == null) return child;
    return ListenableBuilder(
      listenable: updater,
      builder: (context, _) => switch (updater.state) {
        UpdateState.idle => child,
        UpdateState.required => _UpdateNeeded(updater),
        UpdateState.readyToInstall => Column(
          children: [
            Expanded(child: child),
            _RestartBar(updater),
          ],
        ),
      },
    );
  }
}

class _RestartBar extends StatelessWidget {
  const _RestartBar(this.updater);

  final AppUpdater updater;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.secondaryContainer,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'A new version of Gym Coach is ready.',
                  style: TextStyle(color: scheme.onSecondaryContainer),
                ),
              ),
              TextButton(onPressed: updater.later, child: const Text('Later')),
              FilledButton(
                onPressed: updater.install,
                child: const Text('Restart'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _UpdateNeeded extends StatelessWidget {
  const _UpdateNeeded(this.updater);

  final AppUpdater updater;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.system_update, size: 48),
              const SizedBox(height: 16),
              Text(
                'Update Gym Coach to keep going',
                style: Theme.of(context).textTheme.titleLarge,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              const Text(
                'This version no longer works. The update is free and takes '
                'a minute.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: () => updater.check(force: true),
                child: const Text('Update'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
