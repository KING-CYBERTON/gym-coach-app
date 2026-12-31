import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../store.dart';
import '../theme.dart';
import '../widgets/account_button.dart';
import '../widgets/common.dart';
import '../widgets/plate.dart';
import 'workout_sheet.dart';

/// Everyone in the session at once. Rows are short enough for eight or so to
/// fit on a phone without scrolling; wide screens get more columns.
class BoardScreen extends StatelessWidget {
  const BoardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final board = store.board;
    final training = board.where((w) => !w.finished).length;
    return Scaffold(
      appBar: AppBar(
        leading: AccountButton.orBack(context),
        title: Text(
          board.isEmpty
              ? 'Live session'
              : training == 0
              ? 'All finished'
              : '$training training now',
        ),
        actions: [
          TextButton.icon(
            onPressed: () => _checkIn(context),
            icon: const Icon(Icons.person_add_alt_1),
            label: const Text('Check in'),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: board.isEmpty
          ? Center(
              child: EmptyNote(
                title: 'Nobody has checked in yet',
                body:
                    'Check in the clients who are here and their exercises '
                    'and reps show up on this screen.',
                action: FilledButton(
                  onPressed: () => _checkIn(context),
                  child: const Text('Check in clients'),
                ),
              ),
            )
          : LayoutBuilder(
              builder: (context, box) {
                // Let the rows grow with the reader's text size.
                final scale = MediaQuery.textScalerOf(context).scale(15) / 15;
                return GridView.builder(
                  padding: const EdgeInsets.fromLTRB(10, 2, 10, 16),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: max(1, box.maxWidth ~/ 360),
                    mainAxisExtent: 76 * max(1, scale),
                    mainAxisSpacing: 6,
                    crossAxisSpacing: 6,
                  ),
                  itemCount: board.length,
                  itemBuilder: (context, i) =>
                      _BoardRow(key: ValueKey(board[i].id), workout: board[i]),
                );
              },
            ),
    );
  }

  void _checkIn(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    constraints: const BoxConstraints(maxWidth: 560),
    builder: (_) => const _CheckInSheet(),
  );
}

class _BoardRow extends StatelessWidget {
  const _BoardRow({super.key, required this.workout});

  final Workout workout;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final w = workout;
    final client = store.client(w.clientId);
    if (client == null) return const SizedBox.shrink();
    final item = w.currentItem;
    final stage = client.stageOn(store.now());
    return Card(
      child: InkWell(
        onTap: () => showWorkoutSheet(context, w.id),
        child: Padding(
          padding: const EdgeInsets.only(left: 8, right: 6),
          child: Row(
            children: [
              if (w.finished)
                const SizedBox.square(
                  dimension: 60,
                  child: Icon(Icons.check_circle, size: 40, color: inkSoft),
                )
              else
                Plate(item: item, stage: stage, size: 60),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            client.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 17,
                              height: 1.2,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        if (client.injuries.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(left: 5),
                            child: Icon(
                              Icons.healing,
                              size: 17,
                              color: warn,
                              semanticLabel: 'Injury: ${client.injuries}',
                            ),
                          ),
                        const SizedBox(width: 10),
                        StageLabel(client, fontSize: 13.5),
                      ],
                    ),
                    Text(
                      w.markedDone
                          ? 'Ticked as done in the app later'
                          : w.finished
                          ? 'Finished, ${w.setsDone} sets done'
                          : [
                              item.name,
                              if (item.target.kg > 0) formatKg(item.target.kg),
                            ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 16, height: 1.3),
                    ),
                    if (!w.finished)
                      RestClock(
                        until: w.restUntil,
                        builder: (_, time) => _small(
                          'Resting $time, then set ${item.done + 1} of '
                          '${item.target.sets}',
                        ),
                        after: _small(
                          [
                            'Set ${item.done + 1} of ${item.target.sets}',
                            if (item.countsSteps) describeSteps(item),
                          ].join(' · '),
                        ),
                      ),
                  ],
                ),
              ),
              if (!w.finished)
                IconButton.filled(
                  tooltip: 'Set done for ${client.name}',
                  style: IconButton.styleFrom(
                    minimumSize: const Size(52, 52),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onPressed: () => _done(context, store, client),
                  icon: const Icon(Icons.check, size: 28),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _small(String text) => Text(
    text,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: const TextStyle(fontSize: 14, height: 1.25, color: inkSoft),
  );

  void _done(BuildContext context, Store store, Client client) {
    final item = workout.currentItem;
    final set = item.done + 1;
    store.setDone(workout);
    showNote(
      context,
      '${client.name}: ${item.name}, set $set of '
      '${item.target.sets} done',
      action: SnackBarAction(
        label: 'Undo',
        onPressed: () => store.undoSet(workout, item),
      ),
    );
  }
}

class _CheckInSheet extends StatelessWidget {
  const _CheckInSheet();

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final waiting = store.clients
        .where((c) => store.todaysWorkout(c.id) == null)
        .toList();
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Who is here?',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 12),
          if (waiting.isEmpty)
            Text(
              store.clients.isEmpty
                  ? 'Add your clients first, under Clients.'
                  : 'Everyone is already checked in.',
              style: const TextStyle(fontSize: 16),
            )
          else
            Card(
              child: Column(
                children: [
                  for (final (i, c) in waiting.indexed) ...[
                    if (i > 0) const Divider(),
                    ListTile(
                      title: Text(c.name),
                      subtitle: Text(
                        store.nextDay(c) == null
                            ? 'Needs a plan with exercises first'
                            : '${c.timeInOn(store.now())} · '
                                  '${store.plan(c.planId)!.name}, '
                                  '${store.nextDay(c)!.name}',
                      ),
                      trailing: FilledButton(
                        onPressed: store.nextDay(c) == null
                            ? null
                            : () => store.checkIn(c),
                        child: const Text('Check in'),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }
}
