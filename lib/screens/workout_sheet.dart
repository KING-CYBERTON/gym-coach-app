import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../store.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/move_figure.dart';
import '../widgets/plate.dart';

/// One client's whole workout, opened from the live board.
Future<void> showWorkoutSheet(BuildContext context, String workoutId) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (_) => _WorkoutSheet(workoutId),
    );

class _WorkoutSheet extends StatelessWidget {
  const _WorkoutSheet(this.workoutId);

  final String workoutId;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final w = store.workout(workoutId);
    final client = store.client(w?.clientId);
    if (w == null || client == null) return const SizedBox(height: 80);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  client.name,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
              ),
              StageLabel(client, fontSize: 15),
            ],
          ),
          Text(
            [
              w.dayName,
              '${w.setsDone} of ${w.setsTotal} sets done',
              if (w.markedDone) 'ticked as done later',
            ].join(' · '),
            style: const TextStyle(color: inkSoft),
          ),
          if (client.injuries.isNotEmpty) ...[
            const SizedBox(height: 10),
            NoteLine(client.injuries, icon: Icons.healing),
          ],
          const SizedBox(height: 14),
          for (final item in w.items) ...[
            _ItemCard(workout: w, item: item, client: client),
            const SizedBox(height: 8),
          ],
          const SizedBox(height: 6),
          if (!w.finished)
            OutlinedButton(
              onPressed: () {
                store.finish(w);
                Navigator.pop(context);
              },
              child: const Text('Finish workout early'),
            ),
          TextButton(
            onPressed: () async {
              final yes = await confirm(
                context,
                title: 'Take ${client.name} off the board?',
                body: "Today's sets for this client are deleted.",
                action: 'Take off',
              );
              if (!yes) return;
              if (context.mounted) Navigator.pop(context);
              store.removeFromBoard(w);
            },
            child: const Text('Checked in by mistake? Take off the board'),
          ),
        ],
      ),
    );
  }
}

class _ItemCard extends StatelessWidget {
  const _ItemCard({
    required this.workout,
    required this.item,
    required this.client,
  });

  final Workout workout;
  final WorkoutItem item;
  final Client client;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final isNow = !workout.finished && workout.currentItem == item;
    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: isNow ? const BorderSide(width: 2, color: ink) : BorderSide.none,
      ),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Plate(item: item, stage: client.stageOn(store.now()), size: 56),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.name,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  Text(
                    [
                      describeTarget(
                        item.target,
                        timed: item.timed,
                        countsSteps: item.countsSteps,
                      ),
                      '${item.done} done',
                      if (item.countsSteps) describeSteps(item),
                    ].join(' · '),
                    style: const TextStyle(color: inkSoft),
                  ),
                  Wrap(
                    spacing: 4,
                    children: [
                      if (isNow)
                        TextButton(
                          onPressed: () => store.setDone(workout),
                          child: const Text('Set done'),
                        )
                      else if (!item.complete && !workout.finished)
                        TextButton(
                          onPressed: () => store.switchTo(workout, item),
                          child: const Text('Do this now'),
                        ),
                      if (item.done > 0)
                        TextButton(
                          onPressed: () => store.undoSet(workout, item),
                          child: const Text('Undo a set'),
                        ),
                      TextButton(
                        onPressed: () async {
                          final t = await editTarget(
                            context,
                            title: item.name,
                            subtitle: 'For ${client.name}, today only',
                            target: item.target,
                            timed: item.timed,
                            countsSteps: item.countsSteps,
                          );
                          if (t != null) {
                            store.changeToday(workout, item, t);
                          }
                        },
                        child: const Text('Change'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            MoveFigure(store.exercise(item.exerciseId)?.move, size: 56),
          ],
        ),
      ),
    );
  }
}
