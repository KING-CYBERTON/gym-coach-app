import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../models.dart';
import '../motivations.dart';
import '../step_counter.dart';
import '../store.dart';
import '../theme.dart';
import '../walk_route.dart';
import '../widgets/account_button.dart';
import '../widgets/common.dart';
import '../widgets/move_figure.dart';
import '../widgets/plate.dart';
import '../widgets/route_map.dart';
import 'check_in_screen.dart';
import 'client_plan_screen.dart';
import 'food_screen.dart';
import 'motivations_screen.dart';
import 'reminders_screen.dart';
import 'route_screen.dart';
import 'video_screen.dart';

/// The client's side of the app: today's workout, their whole plan, and
/// today's food.
class ClientShell extends StatefulWidget {
  const ClientShell({
    super.key,
    required this.clientId,
    this.steps = const PhoneSteps(),
    this.location = const PhoneLocation(),
    this.routes = const RouteFiles(),
  });

  final String clientId;

  /// Counts the client's steps during walking exercises.
  final StepSource steps;

  /// Maps the client's walk, if they ask for it.
  final LocationSource location;
  final RouteKeeper routes;

  @override
  State<ClientShell> createState() => _ClientShellState();
}

class _ClientShellState extends State<ClientShell> {
  int _tab = 0;
  StepTracker? _steps;
  RouteTracker? _routes;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final store = StoreScope.of(context);
    if (_steps?.store != store) {
      _steps?.dispose();
      _steps = StepTracker(store, widget.clientId, source: widget.steps);
      _routes?.dispose();
      _routes = RouteTracker(
        store,
        widget.clientId,
        source: widget.location,
        keeper: widget.routes,
      );
    }
  }

  @override
  void dispose() {
    _steps?.dispose();
    _routes?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => StepsScope(
    tracker: _steps!,
    child: RoutesScope(tracker: _routes!, child: _body(context)),
  );

  Widget _body(BuildContext context) {
    final today = ClientTodayScreen(clientId: widget.clientId);
    if (StoreScope.of(context).client(widget.clientId) == null) return today;
    final motivations = MotivationsScope.maybeOf(context);
    final why = motivations != null && motivations.available;
    final tab = why || _tab < 3 ? _tab : 0;
    return Scaffold(
      body: IndexedStack(
        index: tab,
        children: [
          today,
          ClientPlanScreen(clientId: widget.clientId),
          FoodMenuScreen(clientId: widget.clientId),
          if (why) MotivationsScreen(motivations: motivations),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.fitness_center),
            label: 'Workout',
          ),
          const NavigationDestination(
            icon: Icon(Icons.calendar_view_week_outlined),
            selectedIcon: Icon(Icons.calendar_view_week),
            label: 'Full plan',
          ),
          const NavigationDestination(
            icon: Icon(Icons.restaurant_outlined),
            selectedIcon: Icon(Icons.restaurant),
            label: 'Food',
          ),
          if (why)
            const NavigationDestination(
              icon: Icon(Icons.favorite_border),
              selectedIcon: Icon(Icons.favorite),
              label: 'My why',
            ),
        ],
      ),
    );
  }
}

/// What the client sees while training: their own exercises and reps for today, one at a
/// time, with one button to press after each set.
class ClientTodayScreen extends StatelessWidget {
  const ClientTodayScreen({super.key, required this.clientId});

  final String clientId;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final c = store.client(clientId);
    if (c == null) {
      return Scaffold(
        appBar: AppBar(leading: AccountButton.orBack(context)),
        body: const Center(
          child: EmptyNote(
            title: 'No plan here any more',
            body: 'Your instructor has removed you from their client list.',
          ),
        ),
      );
    }
    final w = store.todaysWorkout(c.id);
    return Scaffold(
      appBar: AppBar(
        leading: AccountButton.orBack(context),
        title: Text(c.name),
        actions: [
          // Only with a login: the trial has no gym to check in at.
          if (AccountScope.maybeOf(context) case final account?)
            IconButton(
              tooltip: 'Check in at the gym',
              icon: const Icon(Icons.how_to_reg_outlined),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => CheckInScreen(account),
                ),
              ),
            ),
          Center(child: StageLabel(c, fontSize: 16)),
          const SizedBox(width: 16),
        ],
      ),
      body: SafeArea(
        child: w == null
            ? _Preview(client: c)
            : w.finished
            ? _Finished(workout: w, client: c)
            : _Training(workout: w, client: c),
      ),
    );
  }
}

class _Preview extends StatelessWidget {
  const _Preview({required this.client});

  final Client client;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final day = store.nextDay(client);
    if (day == null) {
      return const Center(
        child: EmptyNote(
          title: 'Your plan is on its way',
          body: 'Your instructor still has to choose a plan for you.',
        ),
      );
    }
    return PageBody(
      bottom: 24,
      children: [
        const RemindersOffer(),
        const WhyOffer(),
        Text(
          "Today's workout: ${day.name}",
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 12),
        Card(
          child: Column(
            children: [
              for (final (i, item) in day.items.indexed) ...[
                if (i > 0) const Divider(),
                ListTile(
                  leading: MoveFigure(store.exercise(item.exerciseId)?.move),
                  title: Text(
                    store.exercise(item.exerciseId)?.name ?? 'Exercise',
                  ),
                  subtitle: Text(
                    describeTarget(
                      store.targetFor(client, item),
                      timed: store.exercise(item.exerciseId)?.timed ?? false,
                      countsSteps:
                          store.exercise(item.exerciseId)?.countsSteps ?? false,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: () => _start(context, store),
          child: const Text('Start workout'),
        ),
        const _MyWalksButton(),
      ],
    );
  }

  /// Puts them on the board, then plays what they recorded to start with.
  void _start(BuildContext context, Store store) {
    final navigator = Navigator.of(context);
    final motivations = MotivationsScope.maybeOf(context);
    final mix = motivations != null && motivations.available
        ? motivations.startMix
        : const <Motivation>[];
    store.checkIn(client);
    if (mix.isEmpty) return;
    unawaited(
      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => MotivationPlayerScreen(
            motivations: motivations!,
            items: mix,
            doneLabel: "Let's train",
          ),
        ),
      ),
    );
  }
}

/// Asks a member who has recorded nothing why they train, until they answer.
class WhyOffer extends StatelessWidget {
  const WhyOffer({super.key});

  @override
  Widget build(BuildContext context) {
    final m = MotivationsScope.maybeOf(context);
    if (m == null || !m.available || !m.isEmpty || m.askedWhy) {
      return const SizedBox.shrink();
    }
    return _Offer(
      title: 'What brought you here?',
      body:
          'Record why you started, in words, with your voice or on video. It '
          'stays on this phone, and plays when you start a workout, so you '
          'hear it from yourself.',
      motivations: m,
      onNotNow: m.dismissWhy,
    );
  }
}

/// Asks the member to record themselves at a milestone, once.
class MilestoneOffer extends StatelessWidget {
  const MilestoneOffer({super.key, required this.clientId});

  final String clientId;

  @override
  Widget build(BuildContext context) {
    final m = MotivationsScope.maybeOf(context);
    final done = StoreScope.of(context).workoutsDone(clientId);
    if (m == null || !m.available || !m.shouldAskAt(done)) {
      return const SizedBox.shrink();
    }
    return _Offer(
      title: done == 1
          ? 'Your first workout is done'
          : 'That makes $done workouts',
      body:
          "Record yourself now, while you can still feel it. When you start "
          "your next workouts, you'll hear how far you've come.",
      motivations: m,
      milestone: done,
      onNotNow: () => m.markAsked(done),
    );
  }
}

class _Offer extends StatelessWidget {
  const _Offer({
    required this.title,
    required this.body,
    required this.motivations,
    required this.onNotNow,
    this.milestone,
  });

  final String title;
  final String body;
  final Motivations motivations;
  final VoidCallback onNotNow;
  final int? milestone;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(body),
            const SizedBox(height: 12),
            AddMotivationButtons(
              motivations: motivations,
              milestone: milestone,
            ),
            TextButton(onPressed: onNotNow, child: const Text('Not now')),
          ],
        ),
      ),
    ),
  );
}

class _Training extends StatelessWidget {
  const _Training({required this.workout, required this.client});

  final Workout workout;
  final Client client;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final w = workout;
    final item = w.currentItem;
    final exercise = store.exercise(item.exerciseId);
    return PageBody(
      bottom: 24,
      children: [
        Text(
          item.name,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        const SizedBox(height: 14),
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 14,
          children: [
            MoveFigure(exercise?.move, size: 150),
            Plate(
              item: item,
              stage: client.stageOn(store.now()),
              size: 180,
              showUnit: true,
            ),
          ],
        ),
        const SizedBox(height: 14),
        Text(
          [
            'Set ${item.done + 1} of ${item.target.sets}',
            if (item.target.kg > 0) formatKg(item.target.kg),
          ].join(' · '),
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
        ),
        if (item.countsSteps) ...[
          const SizedBox(height: 12),
          _StepsCard(item: item),
          _RouteCard(workout: w, item: item),
        ],
        if (exercise != null && exercise.note.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            exercise.note,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 16, color: inkSoft),
          ),
        ],
        if (exercise != null && exercise.hasVideo && store.videos != null)
          Center(
            child: TextButton.icon(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => VideoScreen(
                    title: exercise.name,
                    path: exercise.videoPath,
                    client: client,
                  ),
                ),
              ),
              icon: Icon(
                client.paidOn(store.now())
                    ? Icons.play_circle_outline
                    : Icons.lock_outline,
              ),
              label: const Text('Watch how'),
            ),
          ),
        const SizedBox(height: 18),
        RestClock(
          until: w.restUntil,
          builder: (context, time) => FilledButton.tonal(
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(64),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            onPressed: () => store.endRest(w),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                children: [
                  Text('Rest $time', style: numerals(28)),
                  const SizedBox(width: 14),
                  const Text("I'm ready"),
                ],
              ),
            ),
          ),
          after: FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(64),
              textStyle: const TextStyle(
                fontFamily: 'Barlow',
                fontSize: 20,
                fontWeight: FontWeight.w700,
              ),
            ),
            onPressed: () => store.setDone(w),
            child: const Text('Set done'),
          ),
        ),
        // Always takes its space, so the list below doesn't jump.
        Visibility.maintain(
          visible: w.setsDone > 0,
          child: Center(
            child: TextButton(
              onPressed: () => _undoLast(store),
              child: const Text('Undo last set'),
            ),
          ),
        ),
        const SectionTitle("Today's exercises"),
        Card(
          child: Column(
            children: [
              for (final (i, other) in w.items.indexed) ...[
                if (i > 0) const Divider(),
                ListTile(
                  leading: MoveFigure(store.exercise(other.exerciseId)?.move),
                  title: Text(
                    other.name,
                    style: TextStyle(
                      fontWeight: other == item
                          ? FontWeight.w700
                          : FontWeight.w400,
                    ),
                  ),
                  subtitle: Text(
                    describeTarget(
                      other.target,
                      timed: other.timed,
                      countsSteps: other.countsSteps,
                    ),
                  ),
                  trailing: other.complete
                      ? const Icon(Icons.check_circle, semanticLabel: 'Done')
                      : other == item
                      ? const Text(
                          'Now',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        )
                      : TextButton(
                          onPressed: () => store.switchTo(w, other),
                          child: const Text('Do now'),
                        ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  /// The last set is on the current exercise, or on the one before it when
  /// that was just completed.
  void _undoLast(Store store) {
    final w = workout;
    for (var step = 0; step < w.items.length; step++) {
      final item = w.items[(w.current - step) % w.items.length];
      if (item.done > 0) {
        store.undoSet(w, item);
        return;
      }
    }
  }
}

/// How far the client has walked toward the instructor's step target, or
/// what the phone needs before it can count.
class _StepsCard extends StatelessWidget {
  const _StepsCard({required this.item});

  final WorkoutItem item;

  @override
  Widget build(BuildContext context) {
    final tracker = StepsScope.maybeOf(context);
    final steps = item.steps + (tracker?.unsavedFor(item) ?? 0);
    final target = item.hasStepTarget ? item.target.steps : 0;
    final reached = target > 0 && steps >= target;
    final count = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          target > 0
              ? '${formatNumber(steps)} of ${formatNumber(target)} steps'
              : '${formatNumber(steps)} ${steps == 1 ? 'step' : 'steps'}',
          textAlign: TextAlign.center,
          style: numerals(30),
        ),
        if (target > 0) ...[
          const SizedBox(height: 8),
          LinearProgressIndicator(
            value: (steps / target).clamp(0, 1).toDouble(),
            minHeight: 10,
            semanticsLabel: 'Steps walked',
          ),
        ],
        if (reached) ...[
          const SizedBox(height: 8),
          const Text(
            'Step target reached. Press Set done.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
        ],
      ],
    );
    final state = tracker?.state;
    final Widget? note = switch (state) {
      StepsState.counting ||
      StepsState.checking ||
      StepsState.notNeeded ||
      null => null,
      StepsState.unavailable => const Text(
        "This phone can't count steps. Walk until your instructor's time is "
        'up, then press Set done.',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 15, color: inkSoft),
      ),
      StepsState.notAllowed || StepsState.refused => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            state == StepsState.refused
                ? "Steps aren't being counted. If nothing opens when you "
                      "press below, open your phone's settings, find Gym "
                      'Coach under Apps, and allow Physical activity.'
                : "Gym Coach can count your steps with your phone's own "
                      'step counter while you walk. They are saved with '
                      "today's workout, so your instructor sees them too.",
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 15, color: inkSoft),
          ),
          const SizedBox(height: 4),
          Center(
            child: TextButton.icon(
              onPressed: tracker?.ask,
              icon: const Icon(Icons.directions_walk),
              label: const Text('Count my steps'),
            ),
          ),
        ],
      ),
    };
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            count,
            if (note != null) ...[const SizedBox(height: 10), note],
          ],
        ),
      ),
    );
  }
}

/// The walk so far on a map, or the offer to draw one. Says what is recorded
/// before the phone asks for the client's location, as Google Play requires.
class _RouteCard extends StatelessWidget {
  const _RouteCard({required this.workout, required this.item});

  final Workout workout;
  final WorkoutItem item;

  @override
  Widget build(BuildContext context) {
    final tracker = RoutesScope.maybeOf(context);
    final state = tracker?.state ?? RouteState.notNeeded;
    if (tracker == null || state == RouteState.notNeeded) {
      return const SizedBox.shrink();
    }
    final route = tracker.route(workout.id, item.id);
    final drawn = route != null && !route.isEmpty;
    final recording = state == RouteState.recording;
    final note = switch (state) {
      RouteState.recording when !drawn =>
        'Finding where you are. Start walking, and the line appears after a '
            'few metres. It works best outdoors.',
      RouteState.recording => null,
      RouteState.refused =>
        "Your walk isn't being mapped. If nothing opens when you press below, "
            "open your phone's settings, find Gym Coach under Apps, and allow "
            'Location.',
      RouteState.roughOnly =>
        "Gym Coach can only see roughly where you are. In your phone's "
            'settings, find Gym Coach under Apps, then Location, and turn on '
            'precise location.',
      RouteState.locationOff =>
        "Your phone's location is switched off. Turn it on, then press below.",
      RouteState.failed =>
        "Your phone couldn't map this walk. You can try again.",
      _ when drawn => null,
      _ =>
        'Walking outside? Gym Coach can use your location to draw your '
            'route on a map. It records from when you press the button until '
            'you stop or finish this exercise, even while your screen is off '
            'or the app is in the background. The route stays on this phone.',
    };
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (drawn) _RoutePreview(tracker, route),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
              child: Column(
                children: [
                  if (note != null)
                    Text(
                      note,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 15, color: inkSoft),
                    ),
                  TextButton.icon(
                    onPressed: recording ? tracker.stop : tracker.start,
                    icon: Icon(
                      recording
                          ? Icons.stop_circle_outlined
                          : Icons.map_outlined,
                    ),
                    label: Text(
                      recording
                          ? 'Stop mapping'
                          : drawn
                          ? 'Go on mapping'
                          : 'Map my walk',
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A small map with the distance under it. Opens the big one.
class _RoutePreview extends StatelessWidget {
  const _RoutePreview(this.tracker, this.route);

  final RouteTracker tracker;
  final WalkRoute route;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SizedBox(height: 220, child: RouteMap(route, still: true)),
      ListTile(
        title: Text(describeRoute(route)),
        subtitle: const Text('Open the map'),
        trailing: const Icon(Icons.open_in_full),
        onTap: () => openRoute(context, tracker, route),
      ),
    ],
  );
}

/// Shows once there is a walk to look back at.
class _MyWalksButton extends StatelessWidget {
  const _MyWalksButton();

  @override
  Widget build(BuildContext context) {
    final tracker = RoutesScope.maybeOf(context);
    if (tracker == null || tracker.routes.isEmpty) {
      return const SizedBox.shrink();
    }
    return Center(
      child: TextButton.icon(
        onPressed: () => Navigator.push(
          context,
          MaterialPageRoute<void>(builder: (_) => MyWalksScreen(tracker)),
        ),
        icon: const Icon(Icons.map_outlined),
        label: const Text('My walks'),
      ),
    );
  }
}

class _Finished extends StatelessWidget {
  const _Finished({required this.workout, required this.client});

  final Workout workout;
  final Client client;

  @override
  Widget build(BuildContext context) {
    final tracker = RoutesScope.maybeOf(context);
    final walks = [
      for (final item in workout.items)
        if (tracker?.route(workout.id, item.id) case final r? when !r.isEmpty)
          r,
    ];
    return PageBody(
      bottom: 24,
      children: [
        const SizedBox(height: 12),
        MilestoneOffer(clientId: client.id),
        Text(
          'Done for today',
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        const SizedBox(height: 4),
        Text(
          '${workout.setsDone} of ${workout.setsTotal} sets finished',
          style: const TextStyle(fontSize: 17, color: inkSoft),
        ),
        const SizedBox(height: 16),
        Card(
          child: Column(
            children: [
              for (final (i, item) in workout.items.indexed) ...[
                if (i > 0) const Divider(),
                ListTile(
                  title: Text(item.name),
                  subtitle: Text(
                    [
                      describeTarget(
                        item.target,
                        timed: item.timed,
                        countsSteps: item.countsSteps,
                      ),
                      if (item.countsSteps) 'Walked ${describeSteps(item)}',
                    ].join('\n'),
                  ),
                  trailing: Text(
                    '${item.done} of ${item.target.sets}',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        for (final r in walks) ...[
          SectionTitle('Where you walked: ${r.name}'),
          Card(child: _RoutePreview(tracker!, r)),
        ],
        const _MyWalksButton(),
      ],
    );
  }
}
