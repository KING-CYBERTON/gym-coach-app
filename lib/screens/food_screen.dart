import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../store.dart';
import '../theme.dart';
import '../widgets/account_button.dart';
import '../widgets/common.dart';
import 'meal_library_screen.dart';

const _dayNames = [
  'Monday', 'Tuesday', 'Wednesday', 'Thursday', //
  'Friday', 'Saturday', 'Sunday',
];

String _describeDays(Set<int> days) => days.isEmpty
    ? 'Every day'
    : [
        for (var d = 1; d <= 7; d++)
          if (days.contains(d)) _dayNames[d - 1].substring(0, 3),
      ].join(', ');

String _kcal(int calories) => '${formatNumber(calories)} cal';

/// The instructor's side: one client's calories, meals and advice.
class FoodPlanScreen extends StatelessWidget {
  const FoodPlanScreen({super.key, required this.clientId});

  final String clientId;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final client = store.client(clientId);
    if (client == null) return const DeletedScreen('This client was deleted');
    final food = store.foodPlan(clientId) ?? FoodPlan(id: clientId);
    final others = store.clients
        .where(
          (c) => c.id != clientId && !(store.foodPlan(c.id)?.isEmpty ?? true),
        )
        .toList();
    return Scaffold(
      appBar: AppBar(title: Text('Food for ${client.name}')),
      body: PageBody(
        bottom: 32,
        children: [
          OutlinedButton.icon(
            icon: const Icon(Icons.restaurant_menu),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => MealLibraryScreen(clientId: clientId),
              ),
            ),
            label: Text(
              food.isEmpty ? 'Start from a meal plan' : 'Choose another meal plan',
            ),
          ),
          const SizedBox(height: 8),
          if (food.isEmpty && others.isNotEmpty) ...[
            OutlinedButton(
              onPressed: () => _copy(context, store, others),
              child: const Text('Copy from another client'),
            ),
            const SizedBox(height: 12),
          ],
          Card(
            child: Column(
              children: [
                ListTile(
                  title: const Text('Calories a day'),
                  subtitle: Text(
                    food.calories == 0
                        ? 'Not set'
                        : formatNumber(food.calories),
                  ),
                  trailing: const Icon(Icons.edit_outlined, size: 20),
                  onTap: () => _editCalories(context, store, food),
                ),
                const Divider(),
                ListTile(
                  title: const Text('Advice'),
                  subtitle: Text(
                    food.advice.isEmpty ? 'None yet' : food.advice,
                  ),
                  trailing: const Icon(Icons.edit_outlined, size: 20),
                  onTap: () => _editAdvice(context, store, food),
                ),
              ],
            ),
          ),
          if (food.calories > 0 && food.calories < 1200) ...[
            const SizedBox(height: 10),
            const NoteLine(
              'Under 1,200 calories is very low for most adults. Check with a '
              'doctor or dietitian first.',
              icon: Icons.warning_amber,
            ),
          ],
          const SectionTitle('Meals'),
          Card(
            child: Column(
              children: [
                for (final time in MealTime.values)
                  for (final m in food.meals.where((m) => m.time == time)) ...[
                    ListTile(
                      title: Text(m.food),
                      subtitle: Text(
                        [
                          m.time.label,
                          _describeDays(m.days),
                          if (m.calories > 0) _kcal(m.calories),
                        ].join(' · '),
                      ),
                      trailing: IconButton(
                        tooltip: 'Remove ${m.food}',
                        icon: const Icon(Icons.close),
                        onPressed: () => _remove(context, store, m),
                      ),
                      onTap: () => _editMeal(context, store, m),
                    ),
                    const Divider(),
                  ],
                ListTile(
                  leading: const Icon(Icons.add),
                  title: const Text('Add a meal'),
                  onTap: () => _editMeal(context, store, null),
                ),
              ],
            ),
          ),
          if (food.meals.any((m) => m.calories > 0)) ...[
            const SectionTitle('Calories planned'),
            _WeekTotals(food),
          ],
        ],
      ),
    );
  }

  void _remove(BuildContext context, Store store, Meal m) {
    void drop(FoodPlan p) => p.meals.removeWhere((x) => x.id == m.id);
    store.updateFood(clientId, drop);
    showNote(
      context,
      '${m.time.label} removed',
      action: SnackBarAction(
        label: 'Undo',
        onPressed: () => store.updateFood(clientId, (p) {
          drop(p);
          p.meals.add(m);
        }),
      ),
    );
  }

  Future<void> _editMeal(BuildContext context, Store store, Meal? old) async {
    final m = await Navigator.push(
      context,
      MaterialPageRoute<Meal>(
        builder: (_) => MealForm(id: old?.id ?? store.newId(), meal: old),
      ),
    );
    if (m == null) return;
    store.updateFood(clientId, (p) {
      final at = p.meals.indexWhere((x) => x.id == m.id);
      at < 0 ? p.meals.add(m) : p.meals[at] = m;
    });
  }

  Future<void> _editCalories(
    BuildContext context,
    Store store,
    FoodPlan food,
  ) async {
    final text = await _ask(
      context,
      title: 'Calories a day',
      value: food.calories == 0 ? '' : '${food.calories}',
      number: true,
    );
    if (text == null) return;
    store.updateFood(clientId, (p) => p.calories = int.tryParse(text) ?? 0);
  }

  Future<void> _editAdvice(
    BuildContext context,
    Store store,
    FoodPlan food,
  ) async {
    final text = await _ask(context, title: 'Advice', value: food.advice);
    if (text == null) return;
    store.updateFood(clientId, (p) => p.advice = text.trim());
  }

  Future<void> _copy(
    BuildContext context,
    Store store,
    List<Client> others,
  ) async {
    final from = await showModalBottomSheet<String>(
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
              'Copy whose food plan?',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 12),
            Card(
              child: Column(
                children: [
                  for (final (i, c) in others.indexed) ...[
                    if (i > 0) const Divider(),
                    ListTile(
                      title: Text(c.name),
                      subtitle: Text(
                        store.foodPlan(c.id)!.calories == 0
                            ? 'No calorie target'
                            : '${formatNumber(store.foodPlan(c.id)!.calories)} '
                                  'calories a day',
                      ),
                      onTap: () => Navigator.pop(context, c.id),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
    if (from != null) store.copyFood(from: from, to: clientId);
  }
}

Future<String?> _ask(
  BuildContext context, {
  required String title,
  required String value,
  bool number = false,
}) {
  var text = value;
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: TextFormField(
        initialValue: value,
        autofocus: true,
        minLines: number ? 1 : 3,
        maxLines: number ? 1 : 6,
        keyboardType: number ? TextInputType.number : TextInputType.multiline,
        textCapitalization: TextCapitalization.sentences,
        inputFormatters: [
          if (number) ...[
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(5),
          ],
        ],
        decoration: InputDecoration(labelText: title),
        onChanged: (v) => text = v,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, text),
          child: const Text('Save'),
        ),
      ],
    ),
  );
}

/// Shows the days whose meals add up to more or less than the target.
class _WeekTotals extends StatelessWidget {
  const _WeekTotals(this.food);

  final FoodPlan food;

  @override
  Widget build(BuildContext context) {
    final monday = DateTime(2024); // Any Monday: only the weekday matters.
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
        child: Column(
          children: [
            for (var i = 0; i < 7; i++)
              () {
                final total = food
                    .mealsOn(DateTime(monday.year, 1, 1 + i))
                    .fold(0, (n, m) => n + m.calories);
                final off = total - food.calories;
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(
                    children: [
                      Expanded(child: Text(_dayNames[i])),
                      Text(
                        [
                          formatNumber(total),
                          if (food.calories > 0 && off != 0)
                            '${formatNumber(off.abs())} '
                                '${off > 0 ? 'over' : 'under'}',
                        ].join(' · '),
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                );
              }(),
          ],
        ),
      ),
    );
  }
}

class MealForm extends StatefulWidget {
  const MealForm({super.key, required this.id, this.meal});

  final String id;
  final Meal? meal;

  @override
  State<MealForm> createState() => _MealFormState();
}

class _MealFormState extends State<MealForm> {
  final _form = GlobalKey<FormState>();
  late final _food = TextEditingController(text: widget.meal?.food);
  late final _calories = TextEditingController(
    text: (widget.meal?.calories ?? 0) == 0 ? '' : '${widget.meal!.calories}',
  );
  late MealTime _time = widget.meal?.time ?? MealTime.breakfast;
  late final Set<int> _days = {...?widget.meal?.days};

  @override
  void dispose() {
    _food.dispose();
    _calories.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.meal == null ? 'Add meal' : 'Edit meal')),
    body: Form(
      key: _form,
      child: PageBody(
        bottom: 32,
        children: [
          const SizedBox(height: 4),
          DropdownButtonFormField<MealTime>(
            initialValue: _time,
            decoration: const InputDecoration(labelText: 'Meal'),
            items: [
              for (final t in MealTime.values)
                DropdownMenuItem(value: t, child: Text(t.label)),
            ],
            onChanged: (t) => _time = t!,
          ),
          const SizedBox(height: 14),
          TextFormField(
            controller: _food,
            minLines: 2,
            maxLines: 4,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Food',
              hintText: 'Githeri with avocado',
            ),
            validator: (v) => v!.trim().isEmpty ? 'Enter the food' : null,
          ),
          const SizedBox(height: 14),
          TextFormField(
            controller: _calories,
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(4),
            ],
            decoration: const InputDecoration(
              labelText: 'Calories, if you know them',
            ),
          ),
          const SectionTitle('Days'),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              FilterChip(
                label: const Text('Every day'),
                selected: _days.isEmpty,
                onSelected: (_) => setState(_days.clear),
              ),
              for (var d = 1; d <= 7; d++)
                FilterChip(
                  label: Text(_dayNames[d - 1].substring(0, 3)),
                  selected: _days.contains(d),
                  onSelected: (on) => setState(() {
                    on ? _days.add(d) : _days.remove(d);
                    if (_days.length == 7) _days.clear();
                  }),
                ),
            ],
          ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: () {
              if (!_form.currentState!.validate()) return;
              Navigator.pop(
                context,
                Meal(
                  id: widget.id,
                  time: _time,
                  food: _food.text.trim(),
                  calories: int.tryParse(_calories.text) ?? 0,
                  days: _days,
                ),
              );
            },
            child: Text(widget.meal == null ? 'Add meal' : 'Save'),
          ),
        ],
      ),
    ),
  );
}

/// The client's side: what to eat today.
class FoodMenuScreen extends StatelessWidget {
  const FoodMenuScreen({super.key, required this.clientId});

  final String clientId;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final food = store.foodPlan(clientId);
    final today = store.now();
    final meals = food?.mealsOn(today) ?? const <Meal>[];
    return Scaffold(
      appBar: AppBar(
        leading: AccountButton.orBack(context),
        title: Text("${_dayNames[today.weekday - 1]}'s food"),
      ),
      body: food == null || food.isEmpty
          ? const Center(
              child: EmptyNote(
                title: 'No food plan yet',
                body: 'Your instructor has not added your meals yet.',
              ),
            )
          : PageBody(
              bottom: 24,
              children: [
                if (food.calories > 0)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text(formatNumber(food.calories), style: numerals(64)),
                      const SizedBox(width: 8),
                      const Flexible(
                        child: Text(
                          'calories for the day',
                          style: TextStyle(fontSize: 17, color: inkSoft),
                        ),
                      ),
                    ],
                  ),
                if (food.advice.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    food.advice,
                    style: const TextStyle(fontSize: 17, height: 1.4),
                  ),
                ],
                const SizedBox(height: 16),
                if (meals.isEmpty)
                  const Text(
                    'No meals are planned for today.',
                    style: TextStyle(fontSize: 16, color: inkSoft),
                  )
                else
                  Card(
                    child: Column(
                      children: [
                        for (final (i, m) in meals.indexed) ...[
                          if (i > 0) const Divider(),
                          Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        m.time.label,
                                        style: const TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                    if (m.calories > 0)
                                      Text(
                                        _kcal(m.calories),
                                        style: const TextStyle(
                                          fontSize: 15,
                                          color: inkSoft,
                                        ),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  m.food,
                                  style: const TextStyle(
                                    fontSize: 18,
                                    height: 1.35,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}
