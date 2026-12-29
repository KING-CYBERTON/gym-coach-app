import 'package:material_ui/material_ui.dart';

import '../meal_library.dart';
import '../models.dart';
import '../store.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'food_screen.dart';

/// Ready-made food plans by goal. Picking one fills a client's food plan,
/// which the instructor can then change.
class MealLibraryScreen extends StatefulWidget {
  const MealLibraryScreen({super.key, this.clientId});

  /// Null when opened from the Plans tab, to browse before choosing a client.
  final String? clientId;

  @override
  State<MealLibraryScreen> createState() => _MealLibraryScreenState();
}

class _MealLibraryScreenState extends State<MealLibraryScreen> {
  MealGoal? _goal;
  bool _chosen = false;

  @override
  Widget build(BuildContext context) {
    if (widget.clientId case final id?) {
      final client = StoreScope.of(context).client(id);
      if (client == null) return const DeletedScreen('This client was deleted');
      // Starts on the goal the instructor wrote for the client, if it fits one.
      if (!_chosen) _goal = mealGoalFor(client.goal);
    }
    final shown = [
      for (final goal in MealGoal.values)
        if (_goal == null || _goal == goal)
          (goal, mealLibrary.where((p) => p.goal == goal).toList()),
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('Meal plans')),
      body: PageBody(
        bottom: 32,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              ChoiceChip(
                label: const Text('All'),
                selected: _goal == null,
                onSelected: (_) => setState(() {
                  _chosen = true;
                  _goal = null;
                }),
              ),
              for (final goal in MealGoal.values)
                ChoiceChip(
                  label: Text(goal.label),
                  selected: _goal == goal,
                  onSelected: (_) => setState(() {
                    _chosen = true;
                    _goal = goal;
                  }),
                ),
            ],
          ),
          for (final (goal, plans) in shown) ...[
            SectionTitle(goal.label),
            Card(
              child: Column(
                children: [
                  for (final (i, plan) in plans.indexed) ...[
                    if (i > 0) const Divider(),
                    ListTile(
                      title: Text(plan.name),
                      subtitle: Text(
                        '${formatNumber(plan.calories)} calories a day · '
                        '${plan.mealsOn(1).length} meals',
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => MealPlanPreview(
                            plan: plan,
                            clientId: widget.clientId,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          const Text(
            mealLibraryNote,
            style: TextStyle(fontSize: 14, color: inkSoft),
          ),
        ],
      ),
    );
  }
}

/// One plan's meals, Monday and Tuesday side by side in turn, with the button
/// that gives it to a client.
class MealPlanPreview extends StatelessWidget {
  const MealPlanPreview({super.key, required this.plan, this.clientId});

  final LibraryMealPlan plan;

  /// Null when the instructor has yet to choose who it is for.
  final String? clientId;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final client = store.client(clientId);
    if (clientId != null && client == null) {
      return const DeletedScreen('This client was deleted');
    }
    final changes = plan.meals.any((m) => m.days.isNotEmpty);
    return Scaffold(
      appBar: AppBar(title: Text(plan.name)),
      body: PageBody(
        bottom: 32,
        children: [
          Text(
            '${plan.goal.label} · about ${formatNumber(plan.calories)} '
            'calories a day',
            style: const TextStyle(fontSize: 16, color: inkSoft),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: () => client == null
                ? _choose(context, store)
                : _use(context, store, client),
            child: Text(
              client == null ? 'Use for a client' : 'Use for ${client.name}',
            ),
          ),
          for (final (label, weekday)
              in changes
                  ? const [
                      ('Monday, Wednesday, Friday and Sunday', 1),
                      ('Tuesday, Thursday and Saturday', 2),
                    ]
                  : const [('Every day', 1)]) ...[
            SectionTitle(label),
            Card(
              child: Column(
                children: [
                  for (final (i, m) in plan.mealsOn(weekday).indexed) ...[
                    if (i > 0) const Divider(),
                    ListTile(
                      title: Text(m.food),
                      subtitle: Text(
                        '${m.time.label} · ${formatNumber(m.calories)} cal',
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
          const SectionTitle('Advice'),
          Text(plan.advice, style: const TextStyle(fontSize: 16)),
          const SizedBox(height: 16),
          const Text(
            mealLibraryNote,
            style: TextStyle(fontSize: 14, color: inkSoft),
          ),
        ],
      ),
    );
  }

  Future<void> _choose(BuildContext context, Store store) async {
    if (store.clients.isEmpty) {
      showNote(context, 'Add a client in the Clients tab first');
      return;
    }
    final client = await showModalBottomSheet<Client>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (context) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Who is it for?',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 12),
            Card(
              child: Column(
                children: [
                  for (final (i, c) in store.clients.indexed) ...[
                    if (i > 0) const Divider(),
                    ListTile(
                      title: Text(c.name),
                      subtitle: Text(
                        store.foodPlan(c.id)?.isEmpty ?? true
                            ? 'No food plan yet'
                            : 'Has a food plan',
                      ),
                      onTap: () => Navigator.pop(context, c),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
    if (client != null && context.mounted) await _use(context, store, client);
  }

  Future<void> _use(BuildContext context, Store store, Client client) async {
    final old = store.foodPlan(client.id);
    if (old != null && !old.isEmpty) {
      final replace = await confirm(
        context,
        title: "Replace ${client.name}'s food plan?",
        body:
            'Their calories, meals and advice change to "${plan.name}". You '
            'can change any of it afterwards.',
        action: 'Replace',
      );
      if (!replace || !context.mounted) return;
    }
    store.updateFood(client.id, (p) => plan.applyTo(p, store.newId));
    showNote(context, "${plan.name} is now ${client.name}'s food plan");
    if (clientId == null) {
      // On to the client's food plan, with the library behind it.
      Navigator.pushReplacement(
        context,
        MaterialPageRoute<void>(
          builder: (_) => FoodPlanScreen(clientId: client.id),
        ),
      );
      return;
    }
    // Back to the client's food plan.
    Navigator.of(context)
      ..pop()
      ..pop();
  }
}
