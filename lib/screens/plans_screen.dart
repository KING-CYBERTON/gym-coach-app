import 'package:material_ui/material_ui.dart';

import '../meal_library.dart';
import '../models.dart';
import '../store.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/move_figure.dart';
import 'exercises_screen.dart';
import 'meal_library_screen.dart';

class PlansScreen extends StatelessWidget {
  const PlansScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Plans')),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'add-plan',
        onPressed: () => _add(context, store),
        icon: const Icon(Icons.add),
        label: const Text('Add plan'),
      ),
      body: PageBody(
        children: [
          Card(
            child: ListTile(
              leading: const Icon(Icons.restaurant_menu),
              title: const Text('Meal plans'),
              subtitle: Text(
                '${mealLibrary.length} ready-made food plans for weight loss, '
                'body tone and muscle building',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => const MealLibraryScreen(),
                ),
              ),
            ),
          ),
          const SectionTitle('Workout plans'),
          if (store.plans.isEmpty)
            EmptyNote(
              title: 'No plans yet',
              body:
                  'Build your own, or start with four example plans, from '
                  'week 1 to month 3, and change them to suit your clients.',
              action: FilledButton(
                onPressed: store.addStarterPlans,
                child: const Text('Add the example plans'),
              ),
            )
          else
            for (final stage in Stage.values) ...[
              Padding(
                padding: const EdgeInsets.only(top: 14, bottom: 8),
                child: Row(
                  children: [
                    Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        color: stage.color,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      stage.label,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ],
                ),
              ),
              if (!store.plans.any((p) => p.stage == stage))
                const Text(
                  'No plan for this stage yet',
                  style: TextStyle(color: inkSoft),
                ),
              for (final p in store.plans.where((p) => p.stage == stage))
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Card(
                    child: ListTile(
                      title: Text(p.name),
                      subtitle: Text(
                        '${p.days.map((d) => d.name).join(', ')}\n'
                        '${_count(store.clientsOn(p).length)}',
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => _open(context, p),
                    ),
                  ),
                ),
            ],
        ],
      ),
    );
  }

  static String _count(int n) => switch (n) {
    0 => 'No clients on it',
    1 => '1 client on it',
    _ => '$n clients on it',
  };

  static void _open(BuildContext context, Plan p) => Navigator.push(
    context,
    MaterialPageRoute<void>(builder: (_) => PlanScreen(planId: p.id)),
  );

  Future<void> _add(BuildContext context, Store store) async {
    final p = Plan(
      id: store.newId(),
      name: '',
      stage: Stage.week1,
      days: [PlanDay(name: 'Day 1', items: [])],
    );
    final ok = await _editPlanDetails(context, p, isNew: true);
    if (!ok) return;
    store.savePlan(p);
    if (context.mounted) _open(context, p);
  }
}

Future<bool> _editPlanDetails(
  BuildContext context,
  Plan p, {
  bool isNew = false,
}) async {
  final form = GlobalKey<FormState>();
  var name = p.name;
  var stage = p.stage;
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(isNew ? 'Add plan' : 'Plan details'),
      content: Form(
        key: form,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 6),
              TextFormField(
                initialValue: name,
                autofocus: isNew,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Name',
                  hintText: 'First week',
                ),
                onChanged: (v) => name = v,
                validator: (v) => v!.trim().isEmpty ? 'Enter a name' : null,
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<Stage>(
                initialValue: stage,
                decoration: const InputDecoration(labelText: 'For clients in'),
                items: [
                  for (final s in Stage.values)
                    DropdownMenuItem(value: s, child: Text(s.label)),
                ],
                onChanged: (s) => stage = s!,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            if (form.currentState!.validate()) Navigator.pop(context, true);
          },
          child: Text(isNew ? 'Add plan' : 'Save'),
        ),
      ],
    ),
  );
  if (ok != true) return false;
  p
    ..name = name.trim()
    ..stage = stage;
  return true;
}

class PlanScreen extends StatelessWidget {
  const PlanScreen({super.key, required this.planId});

  final String planId;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final p = store.plan(planId);
    if (p == null) return const DeletedScreen('This plan was deleted');
    final clients = store.clientsOn(p);
    return Scaffold(
      appBar: AppBar(
        title: Text(p.name),
        actions: [
          TextButton(
            onPressed: () async {
              final edited = Plan(
                id: p.id,
                name: p.name,
                stage: p.stage,
                days: const [],
              );
              if (!await _editPlanDetails(context, edited)) return;
              store.updatePlan(
                p.id,
                (now) => now
                  ..name = edited.name
                  ..stage = edited.stage,
              );
            },
            child: const Text('Edit'),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: PageBody(
        bottom: 32,
        children: [
          Text(
            clients.isEmpty
                ? '${p.stage.label} · no clients on it'
                : '${p.stage.label} · ${clients.map((c) => c.name).join(', ')}',
            style: const TextStyle(fontSize: 16),
          ),
          if (p.days.length > 1)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                'Clients do the days in turn, one each time they check in.',
                style: TextStyle(color: inkSoft),
              ),
            ),
          for (final (d, day) in p.days.indexed) ...[
            SectionTitle(
              day.name,
              action: PopupMenuButton<String>(
                tooltip: 'Options for ${day.name}',
                onSelected: (v) => v == 'rename'
                    ? _renameDay(context, store, p, d)
                    : _deleteDay(context, store, p, d),
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'rename', child: Text('Rename')),
                  if (p.days.length > 1)
                    const PopupMenuItem(
                      value: 'delete',
                      child: Text('Delete day'),
                    ),
                ],
              ),
            ),
            Card(
              child: Column(
                children: [
                  ReorderableListView(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    buildDefaultDragHandles: false,
                    onReorderItem: (from, to) {
                      day.items.insert(to, day.items.removeAt(from));
                      store.savePlan(p);
                    },
                    children: [
                      for (final (i, item) in day.items.indexed)
                        _ItemTile(
                          key: ValueKey(item.id),
                          index: i,
                          plan: p,
                          day: day,
                          item: item,
                        ),
                    ],
                  ),
                  ListTile(
                    leading: const Icon(Icons.add),
                    title: const Text('Add an exercise'),
                    onTap: () => _addItem(context, store, p, d),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          OutlinedButton(
            onPressed: () {
              p.days.add(PlanDay(name: 'Day ${p.days.length + 1}', items: []));
              store.savePlan(p);
            },
            child: const Text('Add another day'),
          ),
          TextButton(
            onPressed: () => _deletePlan(context, store, p),
            child: const Text('Delete plan'),
          ),
        ],
      ),
    );
  }

  Future<void> _addItem(
    BuildContext context,
    Store store,
    Plan p,
    int d,
  ) async {
    final day = p.days[d];
    final e = await showModalBottomSheet<Exercise>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (_) => const _ExercisePicker(),
    );
    if (e == null || !context.mounted) return;
    final t = await editTarget(
      context,
      title: e.name,
      subtitle: '${p.name}, ${day.name}',
      target: e.countsSteps
          ? const Target(sets: 1, reps: 600, rest: 0, steps: 2000)
          : e.timed
          ? const Target(reps: 30)
          : const Target(),
      timed: e.timed,
      countsSteps: e.countsSteps,
    );
    if (t == null) return;
    final item = PlanItem(id: store.newId(), exerciseId: e.id, target: t);
    store.updatePlan(p.id, (now) => now.days[d].items.add(item));
  }

  Future<void> _renameDay(
    BuildContext context,
    Store store,
    Plan p,
    int d,
  ) async {
    final day = p.days[d];
    var name = day.name;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Rename day'),
        content: TextFormField(
          initialValue: name,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Name'),
          onChanged: (v) => name = v,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (ok != true || name.trim().isEmpty) return;
    store.updatePlan(p.id, (now) => now.days[d].name = name.trim());
  }

  Future<void> _deleteDay(
    BuildContext context,
    Store store,
    Plan p,
    int d,
  ) async {
    final day = p.days[d];
    final yes = await confirm(
      context,
      title: 'Delete ${day.name}?',
      body: 'Its exercises are removed from this plan.',
      action: 'Delete',
    );
    if (!yes) return;
    store.updatePlan(p.id, (now) => now.days.removeAt(d));
  }

  Future<void> _deletePlan(BuildContext context, Store store, Plan p) async {
    final clients = store.clientsOn(p);
    if (clients.isNotEmpty) {
      showNote(
        context,
        'Still used by ${clients.map((c) => c.name).join(', ')}. '
        'Move them to another plan first.',
      );
      return;
    }
    final yes = await confirm(
      context,
      title: 'Delete ${p.name}?',
      body: 'The plan and its days are deleted.',
      action: 'Delete',
    );
    if (!yes || !context.mounted) return;
    Navigator.pop(context);
    store.deletePlan(p);
  }
}

class _ItemTile extends StatelessWidget {
  const _ItemTile({
    super.key,
    required this.index,
    required this.plan,
    required this.day,
    required this.item,
  });

  final int index;
  final Plan plan;
  final PlanDay day;
  final PlanItem item;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final e = store.exercise(item.exerciseId);
    final timed = e?.timed ?? false;
    final countsSteps = e?.countsSteps ?? false;
    final name = e?.name ?? 'Exercise';
    return Material(
      color: Colors.white,
      shape: const Border(bottom: BorderSide(color: line)),
      child: ListTile(
        contentPadding: const EdgeInsets.only(left: 4, right: 4),
        leading: ReorderableDragStartListener(
          index: index,
          child: const SizedBox.square(
            dimension: 44,
            child: Icon(Icons.drag_indicator, color: inkSoft),
          ),
        ),
        horizontalTitleGap: 4,
        title: Row(
          children: [
            MoveFigure(e?.move, size: 40),
            const SizedBox(width: 8),
            Expanded(child: Text(name)),
          ],
        ),
        subtitle: Text(
          '${describeTarget(item.target, timed: timed, countsSteps: countsSteps)} · '
          '${item.target.rest} sec rest',
        ),
        trailing: IconButton(
          tooltip: 'Remove $name',
          icon: const Icon(Icons.close),
          onPressed: () {
            final at = day.items.indexOf(item);
            final d = plan.days.indexOf(day);
            day.items.remove(item);
            store.savePlan(plan);
            showNote(
              context,
              '$name removed from ${day.name}',
              action: SnackBarAction(
                label: 'Undo',
                onPressed: () {
                  store.updatePlan(plan.id, (now) {
                    if (d >= now.days.length) return;
                    final items = now.days[d].items;
                    items.insert(at.clamp(0, items.length), item);
                  });
                },
              ),
            );
          },
        ),
        onTap: () async {
          final t = await editTarget(
            context,
            title: name,
            subtitle: 'For everyone on ${plan.name}',
            target: item.target,
            timed: timed,
            countsSteps: countsSteps,
          );
          if (t == null) return;
          store.updatePlan(plan.id, (now) {
            for (final i in now.days.expand((d) => d.items)) {
              if (i.id == item.id) i.target = t;
            }
          });
        },
      ),
    );
  }
}

class _ExercisePicker extends StatefulWidget {
  const _ExercisePicker();

  @override
  State<_ExercisePicker> createState() => _ExercisePickerState();
}

class _ExercisePickerState extends State<_ExercisePicker> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final found = store.exercises
        .where((e) => e.name.toLowerCase().contains(_query))
        .toList();
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        0,
        16,
        MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            decoration: const InputDecoration(
              labelText: 'Find an exercise',
              prefixIcon: Icon(Icons.search),
            ),
            onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
          ),
          const SizedBox(height: 10),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.only(bottom: 20),
              children: [
                for (final e in found)
                  ListTile(
                    leading: MoveFigure(e.move),
                    title: Text(e.name),
                    onTap: () => Navigator.pop(context, e),
                  ),
                ListTile(
                  leading: const Icon(Icons.add),
                  title: const Text('Add a new exercise'),
                  onTap: () async {
                    final e = await addExercise(context, search: _query);
                    if (e != null && context.mounted) Navigator.pop(context, e);
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
