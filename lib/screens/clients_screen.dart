import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../models.dart';
import '../store.dart';
import '../theme.dart';
import '../widgets/client_login.dart';
import '../widgets/common.dart';
import '../widgets/move_figure.dart';
import '../widgets/plate.dart';
import 'food_screen.dart';

const _months = [
  'January', 'February', 'March', 'April', 'May', 'June', 'July', //
  'August', 'September', 'October', 'November', 'December',
];
String formatDate(DateTime d) => '${d.day} ${_months[d.month - 1]} ${d.year}';

const _attention = TextStyle(color: warn, fontWeight: FontWeight.w600);

class ClientsScreen extends StatelessWidget {
  const ClientsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final clients = store.clients;
    void add() => Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => const ClientForm()),
    );
    return Scaffold(
      appBar: AppBar(title: const Text('Clients')),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'add-client',
        onPressed: add,
        icon: const Icon(Icons.add),
        label: const Text('Add client'),
      ),
      body: PageBody(
        children: [
          if (clients.isEmpty)
            const EmptyNote(
              title: 'No clients yet',
              body:
                  'Add each person with the date they started. The app works '
                  'out their week or month.',
            )
          else
            Card(
              child: Column(
                children: [
                  for (final (i, c) in clients.indexed) ...[
                    if (i > 0) const Divider(),
                    ListTile(
                      title: Text(c.name),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            store.planMismatch(c) ??
                                store.plan(c.planId)?.name ??
                                'No plan yet',
                            style:
                                c.planId == null ||
                                    store.planMismatch(c) != null
                                ? _attention
                                : null,
                          ),
                          if (c.dueDate case final due?
                              when !c.paidOn(store.now()))
                            Text(
                              'Payment was due ${formatDate(due)}',
                              style: _attention,
                            ),
                        ],
                      ),
                      trailing: StageLabel(c),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => ClientScreen(clientId: c.id),
                        ),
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

/// One client: their details, their plan, and the numbers changed for them.
class ClientScreen extends StatelessWidget {
  const ClientScreen({super.key, required this.clientId});

  final String clientId;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final c = store.client(clientId);
    if (c == null) return const DeletedScreen('This client was deleted');
    final plan = store.plan(c.planId);
    final mismatch = store.planMismatch(c);
    return Scaffold(
      appBar: AppBar(
        title: Text(c.name),
        actions: [
          TextButton(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => ClientForm(client: c)),
            ),
            child: const Text('Edit'),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: PageBody(
        bottom: 32,
        children: [
          StageLabel(c, fontSize: 17),
          const SizedBox(height: 4),
          Text(
            [
              'Started ${formatDate(c.startDate)}',
              if (c.trainingDays.isNotEmpty)
                'Trains ${describeDays(c.trainingDays)}',
              if (c.goal.isNotEmpty) 'Goal: ${c.goal}',
            ].join('\n'),
            style: const TextStyle(fontSize: 16, height: 1.45),
          ),
          if (c.injuries.isNotEmpty) ...[
            const SizedBox(height: 10),
            NoteLine(c.injuries, icon: Icons.healing),
          ],
          if (AccountScope.maybeOf(context) case final account?)
            ClientLogin(client: c, account: account),
          _PaymentSection(client: c),
          _FoodSection(client: c),
          SectionTitle(
            'Workout plan',
            action: TextButton(
              onPressed: () => _choosePlan(context, store, c),
              child: Text(plan == null ? 'Choose a plan' : 'Change plan'),
            ),
          ),
          if (plan == null)
            const Text(
              'No plan yet. This client can check in once they have one.',
              style: TextStyle(fontSize: 16),
            )
          else ...[
            Text(
              '${plan.name} · ${plan.stage.label}',
              style: const TextStyle(fontSize: 16),
            ),
            if (mismatch != null) ...[
              const SizedBox(height: 8),
              NoteLine(mismatch, icon: Icons.update),
            ],
            const SizedBox(height: 6),
            Text(
              'Tap an exercise to change it for ${c.name} only.',
              style: const TextStyle(color: inkSoft),
            ),
            for (final day in plan.days) ...[
              SectionTitle(day.name),
              Card(
                child: Column(
                  children: [
                    for (final (i, item) in day.items.indexed) ...[
                      if (i > 0) const Divider(),
                      _PlanItemTile(client: c, item: item),
                    ],
                  ],
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Future<void> _choosePlan(BuildContext context, Store store, Client c) async {
    final stage = c.stageOn(store.now());
    final id = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (context) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Plan for ${c.name}',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 4),
            Text(
              c.overrides.isEmpty
                  ? 'Now in ${c.timeInOn(store.now())}'
                  : 'A new plan removes the numbers you changed for this '
                        'client.',
              style: const TextStyle(color: inkSoft),
            ),
            const SizedBox(height: 12),
            if (store.plans.isEmpty)
              const Text('Build a plan first, under Plans.')
            else
              Card(
                child: Column(
                  children: [
                    for (final (i, p) in store.plans.indexed) ...[
                      if (i > 0) const Divider(),
                      ListTile(
                        title: Text(p.name),
                        subtitle: Text(
                          p.stage == stage
                              ? '${p.stage.label} · fits this client now'
                              : p.stage.label,
                        ),
                        trailing: p.id == c.planId
                            ? const Icon(Icons.check, semanticLabel: 'Current')
                            : null,
                        onTap: () => Navigator.pop(context, p.id),
                      ),
                    ],
                  ],
                ),
              ),
          ],
        ),
      ),
    );
    if (id != null) store.assignPlan(c, id);
  }
}

class _PaymentSection extends StatelessWidget {
  const _PaymentSection({required this.client});

  final Client client;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final due = client.dueDate;
    final paid = client.paidOn(store.now());
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(
          'Payment',
          action: TextButton(
            onPressed: () => _chooseDate(context, store),
            child: const Text('Change date'),
          ),
        ),
        Card(
          child: ListTile(
            title: Text(
              due == null
                  ? 'Not marked as paid yet'
                  : paid
                  ? 'Paid. Next payment due ${formatDate(due)}'
                  : 'Payment was due ${formatDate(due)}',
              style: paid ? null : const TextStyle(color: warn),
            ),
            subtitle: Text(
              paid
                  ? 'Exercise videos are open to ${client.name}'
                  : 'Exercise videos are locked for ${client.name}',
            ),
          ),
        ),
        const SizedBox(height: 8),
        FilledButton.tonal(
          onPressed: () {
            store.markMonthPaid(client);
            showNote(
              context,
              'Marked as paid',
              action: SnackBarAction(
                label: 'Undo',
                onPressed: () => store.setDueDate(client, due),
              ),
            );
          },
          child: const Text('Mark a month as paid'),
        ),
      ],
    );
  }

  Future<void> _chooseDate(BuildContext context, Store store) async {
    final today = dateOnly(store.now());
    final d = await showDatePicker(
      context: context,
      helpText: 'Next payment due',
      initialDate: client.dueDate ?? monthAfter(today),
      firstDate: DateTime(2020),
      lastDate: DateTime(today.year + 5),
    );
    if (d != null) store.setDueDate(client, d);
  }
}

class _FoodSection extends StatelessWidget {
  const _FoodSection({required this.client});

  final Client client;

  @override
  Widget build(BuildContext context) {
    final food = StoreScope.of(context).foodPlan(client.id);
    final empty = food == null || food.isEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle('Food'),
        Card(
          child: ListTile(
            title: Text(
              empty
                  ? 'No food plan yet'
                  : food.calories == 0
                  ? 'No calorie target'
                  : '${formatNumber(food.calories)} calories a day',
            ),
            subtitle: Text(
              empty
                  ? 'Set calories, meals and advice'
                  : switch (food.meals.length) {
                      0 => 'No meals yet',
                      1 => '1 meal',
                      final n => '$n meals',
                    },
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => FoodPlanScreen(clientId: client.id),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _PlanItemTile extends StatelessWidget {
  const _PlanItemTile({required this.client, required this.item});

  final Client client;
  final PlanItem item;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final exercise = store.exercise(item.exerciseId);
    final timed = exercise?.timed ?? false;
    final steps = exercise?.countsSteps ?? false;
    final changed = client.overrides.containsKey(item.id);
    final target = store.targetFor(client, item);
    return ListTile(
      leading: MoveFigure(exercise?.move),
      title: Text(exercise?.name ?? 'Exercise'),
      subtitle: Text(
        changed
            ? '${describeTarget(target, timed: timed, countsSteps: steps)}\n'
                  'Changed from '
                  '${describeTarget(item.target, timed: timed, countsSteps: steps)}'
            : describeTarget(target, timed: timed, countsSteps: steps),
      ),
      trailing: const Icon(Icons.edit_outlined, size: 20),
      onTap: () async {
        final t = await editTarget(
          context,
          title: exercise?.name ?? 'Exercise',
          subtitle: 'For ${client.name} only, from their next check-in',
          target: target,
          timed: timed,
          countsSteps: steps,
          resetTo: item.target,
        );
        if (t != null) store.setOverride(client, item, t);
      },
    );
  }
}

class ClientForm extends StatefulWidget {
  const ClientForm({super.key, this.client});

  final Client? client;

  @override
  State<ClientForm> createState() => _ClientFormState();
}

class _ClientFormState extends State<ClientForm> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.client?.name);
  late final _goal = TextEditingController(text: widget.client?.goal);
  late final _injuries = TextEditingController(text: widget.client?.injuries);
  late final _days = {...?widget.client?.trainingDays};
  DateTime? _start;

  @override
  void dispose() {
    _name.dispose();
    _goal.dispose();
    _injuries.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final old = widget.client;
    final start = _start ??= old?.startDate ?? dateOnly(store.now());
    return Scaffold(
      appBar: AppBar(title: Text(old == null ? 'Add client' : 'Edit client')),
      body: Form(
        key: _form,
        child: PageBody(
          bottom: 32,
          children: [
            TextFormField(
              controller: _name,
              autofocus: old == null,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Name'),
              validator: (v) =>
                  v!.trim().isEmpty ? "Enter the client's name" : null,
            ),
            const SizedBox(height: 14),
            Card(
              child: ListTile(
                title: const Text('Started training'),
                subtitle: Text(formatDate(start)),
                trailing: const Icon(Icons.calendar_today, size: 20),
                onTap: () async {
                  final now = store.now();
                  final d = await showDatePicker(
                    context: context,
                    initialDate: start,
                    firstDate: DateTime(2000),
                    lastDate: DateTime(now.year + 1, now.month, now.day),
                  );
                  if (d != null) setState(() => _start = d);
                },
              ),
            ),
            const SectionTitle('Workout days'),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final (i, day) in weekdays.indexed)
                  FilterChip(
                    label: Text(day.substring(0, 3), semanticsLabel: day),
                    selected: _days.contains(i + 1),
                    onSelected: (on) => setState(
                      () => on ? _days.add(i + 1) : _days.remove(i + 1),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            const Text(
              'Their phone reminds them on these days, if they turn it on.',
              style: TextStyle(color: inkSoft),
            ),
            const SizedBox(height: 18),
            TextFormField(
              controller: _goal,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Goal',
                hintText: 'Lose 5 kg',
              ),
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _injuries,
              textCapitalization: TextCapitalization.sentences,
              minLines: 1,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Injuries or things to avoid',
                hintText: 'Left knee: no deep lunges',
              ),
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: () => _save(context, store),
              child: Text(old == null ? 'Add client' : 'Save'),
            ),
            if (old != null)
              TextButton(
                onPressed: () => _delete(context, store, old),
                child: const Text('Delete client'),
              ),
          ],
        ),
      ),
    );
  }

  void _save(BuildContext context, Store store) {
    if (!_form.currentState!.validate()) return;
    final old = widget.client;
    final c = old == null
        ? Client(id: store.newId(), name: '', startDate: _start!)
        : store.client(old.id) ?? old;
    c
      ..name = _name.text.trim()
      ..goal = _goal.text.trim()
      ..injuries = _injuries.text.trim()
      ..startDate = _start!
      ..trainingDays.clear()
      ..trainingDays.addAll(_days);
    if (old == null) {
      // Start on the plan written for their stage, if there is one.
      final stage = c.stageOn(store.now());
      c.planId = store.plans.where((p) => p.stage == stage).firstOrNull?.id;
    }
    store.saveClient(c);
    if (old != null) {
      Navigator.pop(context);
    } else {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute<void>(builder: (_) => ClientScreen(clientId: c.id)),
      );
    }
  }

  Future<void> _delete(BuildContext context, Store store, Client c) async {
    final yes = await confirm(
      context,
      title: 'Delete ${c.name}?',
      body: 'Their details and past workouts are deleted too.',
      action: 'Delete',
    );
    if (!yes || !context.mounted) return;
    final account = AccountScope.maybeOf(context);
    Navigator.of(context)
      ..pop()
      ..pop();
    store.deleteClient(c);
    if (c.inviteCode case final code?) {
      // Stops an unused code from opening an empty account.
      account?.deleteInvite(code).ignore();
    }
  }
}
