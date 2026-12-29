import 'package:material_ui/material_ui.dart';

import '../meal_library.dart';
import '../models.dart';
import '../store.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// Ready-made food plans by goal, for one client. Picking one fills that
/// client's food plan, which the instructor can then change.
class MealLibraryScreen extends StatefulWidget {
  const MealLibraryScreen({super.key, required this.clientId});

  final String clientId;

  @override
  State<MealLibraryScreen> createState() => _MealLibraryScreenState();
}

class _MealLibraryScreenState extends State<MealLibraryScreen> {
  MealGoal? _goal;
  bool _chosen = false;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final client = store.client(widget.clientId);
    if (client == null) return const DeletedScreen('This client was deleted');
    // Starts on the goal the instructor wrote for the client, if it fits one.
    if (!_chosen) _goal = mealGoalFor(client.goal);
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
/// that gives it to the client.
class MealPlanPreview extends StatelessWidget {
  const MealPlanPreview({
    super.key,
    required this.plan,
    required this.clientId,
  });

  final LibraryMealPlan plan;
  final String clientId;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final client = store.client(clientId);
    if (client == null) return const DeletedScreen('This client was deleted');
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
            onPressed: () => _use(context, store, client),
            child: Text('Use for ${client.name}'),
          ),
          for (final (label, weekday) in changes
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

  Future<void> _use(BuildContext context, Store store, Client client) async {
    final old = store.foodPlan(clientId);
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
    store.updateFood(clientId, (p) => plan.applyTo(p, store.newId));
    showNote(context, "${plan.name} is now ${client.name}'s food plan");
    // Back to the client's food plan.
    Navigator.of(context)
      ..pop()
      ..pop();
  }
}
