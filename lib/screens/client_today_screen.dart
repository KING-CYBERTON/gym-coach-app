import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../models.dart';
import '../motivations.dart';
import '../store.dart';
import '../theme.dart';
import '../widgets/account_button.dart';
import '../widgets/common.dart';
import '../widgets/move_figure.dart';
import '../widgets/plate.dart';
import 'check_in_screen.dart';
import 'food_screen.dart';
import 'motivations_screen.dart';
import 'reminders_screen.dart';
import 'video_screen.dart';

/// The client's side of the app: today's workout, and today's food.
class ClientShell extends StatefulWidget {
  const ClientShell({super.key, required this.clientId});

  final String clientId;

  @override
  State<ClientShell> createState() => _ClientShellState();
}

class _ClientShellState extends State<ClientShell> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final today = ClientTodayScreen(clientId: widget.clientId);
    if (StoreScope.of(context).client(widget.clientId) == null) return today;
    final motivations = MotivationsScope.maybeOf(context);
    final why = motivations != null && motivations.available;
    final tab = why || _tab < 2 ? _tab : 0;
    return Scaffold(
      body: IndexedStack(
        index: tab,
        children: [
          today,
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
                    describeTarget(other.target, timed: other.timed),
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

class _Finished extends StatelessWidget {
  const _Finished({required this.workout, required this.client});

  final Workout workout;
  final Client client;

  @override
  Widget build(BuildContext context) => PageBody(
    bottom: 24,
    children: [
      const SizedBox(height: 12),
      MilestoneOffer(clientId: client.id),
      Text('Done for today', style: Theme.of(context).textTheme.headlineMedium),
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
                subtitle: Text(describeTarget(item.target, timed: item.timed)),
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
    ],
  );
}
