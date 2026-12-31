import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../store.dart';
import '../theme.dart';
import '../widgets/account_button.dart';
import '../widgets/common.dart';
import '../widgets/move_figure.dart';
import '../widgets/plate.dart';
import 'clients_screen.dart' show formatDate;

/// The client's whole plan, every day of it, beside today's workout. A client
/// who trained but forgot to press Set done can tick the day as done here
/// later the same day.
class ClientPlanScreen extends StatelessWidget {
  const ClientPlanScreen({super.key, required this.clientId});

  final String clientId;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final c = store.client(clientId);
    final plan = store.plan(c?.planId);
    final days = c == null ? const <PlanDay>[] : store.planDays(c);
    return Scaffold(
      appBar: AppBar(
        leading: AccountButton.orBack(context),
        title: const Text('Full plan'),
        actions: [
          if (c != null) Center(child: StageLabel(c, fontSize: 16)),
          const SizedBox(width: 16),
        ],
      ),
      body: SafeArea(
        child: c == null || plan == null || days.isEmpty
            ? const Center(
                child: EmptyNote(
                  title: 'Your plan is on its way',
                  body: 'Your instructor still has to choose a plan for you.',
                ),
              )
            : PageBody(
                bottom: 24,
                children: [
                  Text(
                    plan.name,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${days.length} ${days.length == 1 ? 'day' : 'days'}, '
                    'done in order. Missing a session never skips a day.',
                    style: const TextStyle(fontSize: 16, color: inkSoft),
                  ),
                  for (final (i, day) in days.indexed)
                    _DayCard(client: c, index: i, day: day),
                ],
              ),
      ),
    );
  }
}

class _DayCard extends StatelessWidget {
  const _DayCard({
    required this.client,
    required this.index,
    required this.day,
  });

  final Client client;
  final int index;
  final PlanDay day;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final started = store.todaysWorkout(client.id);
    final today = started?.dayIndex == index ? started : null;
    final isToday = today != null;
    final doneToday = today?.finished ?? false;
    final isNext = started == null && store.nextDayIndex(client) == index;
    final badge = isToday
        ? (doneToday ? 'Done today' : 'Started today')
        : isNext
        ? 'Next'
        : null;
    final last = store.lastDone(client, index);
    final now = store.now();
    final yesterday = DateTime(now.year, now.month, now.day - 1);
    final lastLine = last == null || isToday
        ? null
        : dateOnly(last) == yesterday
        ? 'Last done yesterday'
        : 'Last done ${formatDate(last)}';
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.only(top: 12, bottom: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        day.name,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    if (badge != null)
                      Chip(
                        label: Text(badge),
                        avatar: doneToday
                            ? const Icon(Icons.check_circle, size: 18)
                            : null,
                        visualDensity: VisualDensity.compact,
                      ),
                  ],
                ),
              ),
              if (lastLine != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 2, 16, 0),
                  child: Text(
                    lastLine,
                    style: const TextStyle(fontSize: 14, color: inkSoft),
                  ),
                ),
              for (final item in day.items)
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
              if (store.canMarkDone(client, index))
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                  child: isToday
                      ? OutlinedButton.icon(
                          onPressed: () => _markDone(context, store, true),
                          icon: const Icon(Icons.done_all),
                          label: const Text('Mark the rest done'),
                        )
                      : isNext
                      ? FilledButton.tonalIcon(
                          onPressed: () => _markDone(context, store, false),
                          icon: const Icon(Icons.check),
                          label: const Text('I did this today'),
                        )
                      : TextButton.icon(
                          onPressed: () => _markDone(context, store, false),
                          icon: const Icon(Icons.check),
                          label: const Text('I did this one today'),
                        ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _markDone(
    BuildContext context,
    Store store,
    bool started,
  ) async {
    final yes = await confirm(
      context,
      title: 'Mark ${day.name} done for today?',
      body: started
          ? "The sets you haven't pressed are counted as done, and today's "
                'workout is finished.'
          : 'Every set is counted as done, and your instructor sees that you '
                'ticked it later. Your next workout is the day after this one.',
      action: 'Mark done',
    );
    if (!yes || !context.mounted) return;
    store.markDayDone(client, index);
    showNote(context, '${day.name} is marked done for today');
  }
}
