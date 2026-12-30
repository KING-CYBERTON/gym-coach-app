import 'dart:async';

import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'account.dart';
import 'app_update.dart';
import 'firestore_repository.dart';
import 'motivations.dart';
import 'reminders.dart';
import 'repository.dart';
import 'sample_data.dart';
import 'screens/client_today_screen.dart';
import 'screens/fee_screen.dart';
import 'screens/instructor_shell.dart';
import 'screens/role_screen.dart';
import 'screens/sign_in_screen.dart';
import 'screens/trial_screen.dart';
import 'store.dart';
import 'theme.dart';
import 'videos.dart';
import 'widgets/common.dart';

class AccountScope extends InheritedNotifier<Account> {
  const AccountScope({super.key, super.notifier, required super.child});

  /// Null in the trial.
  static Account? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AccountScope>()?.notifier;
}

/// Connects to Firebase, then opens the app. In a browser this needs the
/// internet, so it can fail and be tried again.
class StartUp extends StatefulWidget {
  const StartUp({super.key, required this.connect});

  final Future<Account?> Function() connect;

  @override
  State<StartUp> createState() => _StartUpState();
}

class _StartUpState extends State<StartUp> {
  late Future<Account?> _account = widget.connect();

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _account,
    builder: (context, result) {
      if (result.connectionState != ConnectionState.done) {
        return _app('loading', const _Loading());
      }
      if (!result.hasError) return GymCoachApp(account: result.data);
      return _app(
        'offline',
        Scaffold(
          body: Center(
            child: EmptyNote(
              title: "Can't connect",
              body: 'Check your internet connection, then try again.',
              action: FilledButton(
                onPressed: () => setState(() {
                  _account = widget.connect();
                }),
                child: const Text('Try again'),
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// Chooses between the login, the trial and the gym's own data. Each has its
/// own navigator, so logging out never leaves someone's screens behind.
class GymCoachApp extends StatefulWidget {
  const GymCoachApp({super.key, required this.account});

  /// Null when logins aren't available, which leaves only the trial.
  final Account? account;

  @override
  State<GymCoachApp> createState() => _GymCoachAppState();
}

class _GymCoachAppState extends State<GymCoachApp> {
  late bool _trial = widget.account == null;
  late final AppLifecycleListener _resumed;

  /// Null where there is no Google Play.
  late final AppUpdater? _updater = updatesFromPlay
      ? AppUpdater(PlayUpdates(db: widget.account?.db))
      : null;

  @override
  void initState() {
    super.initState();
    _resumed = AppLifecycleListener(
      onResume: () {
        widget.account?.checkLock();
        _updater?.check();
      },
    );
    _updater?.check();
  }

  @override
  void dispose() {
    _resumed.dispose();
    _updater?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      UpdaterScope(updater: _updater, child: _build(context));

  Widget _build(BuildContext context) {
    final account = widget.account;
    if (_trial || account == null) {
      return _Trial(
        onLeave: account == null ? null : () => setState(() => _trial = false),
      );
    }
    return AccountScope(
      notifier: account,
      child: ListenableBuilder(
        listenable: account,
        builder: (context, _) => switch (account.status) {
          AccountStatus.loading => _app('loading', const _Loading()),
          AccountStatus.signedOut => _app(
            'signedOut',
            SignInScreen(
              onTry: _offersTrial ? () => setState(() => _trial = true) : null,
            ),
          ),
          AccountStatus.needsRole => _app('needsRole', const RoleScreen()),
          AccountStatus.failed => _app(
            'failed',
            Scaffold(
              body: Center(
                child: EmptyNote(
                  title: "Can't open your account",
                  body: 'Check your connection, then try again.',
                  action: Column(
                    children: [
                      FilledButton(
                        onPressed: account.retry,
                        child: const Text('Try again'),
                      ),
                      TextButton(
                        onPressed: account.signOut,
                        child: const Text('Log out'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          // Takes the gym's data off the phone's screen and out of its memory.
          AccountStatus.ready when account.locked => _app(
            'locked',
            account.profile!.isInstructor
                ? LockedGymScreen(account)
                : PausedClientScreen(account),
          ),
          AccountStatus.ready => _Session(
            key: ValueKey(account.profile),
            account: account,
            profile: account.profile!,
          ),
        },
      ),
    );
  }
}

Widget _app(String key, Widget home) => MaterialApp(
  key: ValueKey(key),
  title: 'Gym Coach',
  debugShowCheckedModeBanner: false,
  theme: buildTheme(),
  // The restart prompt for a downloaded update, under every screen.
  builder: (context, child) => UpdatePrompt(
    updater: UpdaterScope.maybeOf(context),
    child: child ?? const SizedBox(),
  ),
  home: home,
);

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) => const Scaffold(
    body: Center(child: CircularProgressIndicator(semanticsLabel: 'Loading')),
  );
}

/// Development versions let anyone look around with made-up clients. The version
/// on Google Play doesn't.
const _offersTrial = bool.fromEnvironment('TRIAL');

/// Phones only. In a browser Firebase fetches files through a link that works
/// anywhere, and the page can't stop anyone saving the video. Browser tests
/// against the emulator still play them.
const _playsVideos = !kIsWeb || bool.hasEnvironment('EMULATOR');

/// Browsers have no reminders, and the iPhone app isn't set up yet.
bool get _reminds => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

/// The gym's own data, for whoever is logged in.
class _Session extends StatefulWidget {
  const _Session({super.key, required this.account, required this.profile});

  final Account account;
  final Profile profile;

  @override
  State<_Session> createState() => _SessionState();
}

class _SessionState extends State<_Session> {
  late Store _store = _open();
  Reminders? _reminders;
  Motivations? _motivations;
  AppLifecycleListener? _resumed;

  @override
  void initState() {
    super.initState();
    final clientId = widget.profile.clientId;
    if (clientId != null && !kIsWeb) {
      final uid = widget.account.uid;
      _motivations = Motivations(
        DeviceMotivationFiles(uid),
        backup: FirebaseMotivationBackup(FirebaseStorage.instance, uid: uid),
      );
      unawaited(_motivations!.load());
    }
    if (clientId == null || !_reminds) return;
    final account = widget.account;
    final reminders = _reminders = Reminders(
      AndroidAlerts(account.db, uid: account.uid),
      clientId: clientId,
    );
    account.beforeSignOut = reminders.forget;
    account.addListener(_remind);
    _resumed = AppLifecycleListener(onResume: _remind);
    unawaited(reminders.open());
  }

  /// Keeps the phone's reminders in step with the client's workout days.
  void _remind() {
    final reminders = _reminders;
    if (reminders == null || !_store.ready) return;
    reminders.update(
      _store.client(reminders.clientId),
      trainedToday: _store.todaysWorkout(reminders.clientId) != null,
      locksAt: widget.account.locksAt,
    );
  }

  Store _open() => Store(
    FirestoreRepository(
      widget.account.db,
      gymId: widget.profile.gymId,
      clientId: widget.profile.clientId,
    ),
    videos: _playsVideos
        ? FirebaseVideos(FirebaseStorage.instance, gymId: widget.profile.gymId)
        : null,
    onRefusedLate: widget.account.noteLostChanges,
  )..addListener(_remind);

  @override
  void dispose() {
    widget.account.removeListener(_remind);
    _resumed?.dispose();
    _store.dispose();
    _reminders?.dispose();
    _motivations?.dispose();
    super.dispose();
  }

  void _reopen() {
    final old = _store;
    setState(() => _store = _open());
    old.dispose();
  }

  @override
  Widget build(BuildContext context) => StoreScope(
    store: _store,
    child: RemindersScope(
      notifier: _reminders,
      child: MotivationsScope(
        notifier: _motivations,
        child: _app('session', _SessionHome(widget.profile, _reopen)),
      ),
    ),
  );
}

class _SessionHome extends StatelessWidget {
  const _SessionHome(this.profile, this.onReopen);

  final Profile profile;
  final VoidCallback onReopen;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    if (store.problem case final problem?) {
      if (!store.ready) {
        return Scaffold(
          body: Center(
            child: EmptyNote(
              title: problem,
              body: 'Check your connection, then try again.',
              action: FilledButton(
                onPressed: onReopen,
                child: const Text('Try again'),
              ),
            ),
          ),
        );
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted || store.problem == null) return;
        showNote(context, problem);
        store.clearProblem();
      });
    }
    if (!store.ready) return const _Loading();
    return switch (profile.clientId) {
      final id? => ClientShell(clientId: id),
      null => const InstructorShell(),
    };
  }
}

class _Trial extends StatefulWidget {
  const _Trial({this.onLeave});

  final VoidCallback? onLeave;

  @override
  State<_Trial> createState() => _TrialState();
}

class _TrialState extends State<_Trial> {
  LocalRepository? _repo;
  Store? _store;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final repo = await LocalRepository.open(sampleData(DateTime.now()));
    if (!mounted) return;
    setState(() {
      _repo = repo;
      _store = Store(repo);
    });
  }

  @override
  void dispose() {
    _store?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = _store;
    if (store == null) return _app('loading', const _Loading());
    return StoreScope(
      store: store,
      child: _app(
        'trial',
        TrialScreen(
          onStartOver: () => _repo!.startOver(sampleData(DateTime.now())),
          onLeave: widget.onLeave,
        ),
      ),
    );
  }
}
