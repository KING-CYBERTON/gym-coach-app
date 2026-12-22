import 'package:material_ui/material_ui.dart';

import '../account.dart';
import '../app.dart';
import '../models.dart';
import '../store.dart';
import '../theme.dart';
import '../widgets/account_button.dart';
import '../widgets/common.dart';
import 'clients_screen.dart';

// Google Play doesn't let an app sell its own use any other way than through
// Google, or link to where it is sold. Naming the website is allowed. So these
// screens show what has been paid, but no price, Paybill, button or address:
// https://support.google.com/googleplay/android-developer/answer/10281818

/// What the gym has paid and how it has used the app, for the instructor to
/// open at any time.
class BillingScreen extends StatelessWidget {
  const BillingScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Billing')),
    body: PageBody(
      bottom: 32,
      children: [
        if (AccountScope.maybeOf(context)?.fee case final fee?)
          FeeDetails(fee)
        else
          const Text(
            "Your gym's monthly fee hasn't started yet.",
            style: TextStyle(fontSize: 16, color: inkSoft),
          ),
        const SectionTitle('Your last 30 days'),
        const GymUse(),
      ],
    ),
  );
}

class GymUse extends StatelessWidget {
  const GymUse({super.key});

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final use = store.lastMonth;
    return Card(
      child: Column(
        children: [
          _Row('Workouts done', formatNumber(use.sessions)),
          const Divider(),
          _Row(
            'Clients who trained',
            '${use.clients} of ${store.clients.length}',
          ),
          const Divider(),
          _Row('Sets marked', formatNumber(use.sets)),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => ListTile(
    title: Text(label),
    trailing: Text(value, style: numerals(24)),
  );
}

/// All the instructor sees while the gym is locked. It opens by itself when a
/// payment arrives.
class LockedGymScreen extends StatelessWidget {
  const LockedGymScreen(this.account, {super.key});

  final Account account;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(leading: AccountButton(account)),
    body: PageBody(
      bottom: 32,
      children: [
        Text(
          'Your gym is locked',
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        const SizedBox(height: 8),
        const Text(
          "The monthly fee hasn't been paid. You and your clients can't open "
          'plans, exercises, videos or food until it is. Nothing has been '
          'deleted, and the app opens by itself once the payment arrives.',
          style: TextStyle(fontSize: 16, color: inkSoft),
        ),
        if (account.changesLost) ...[
          const SizedBox(height: 14),
          const _ChangesLost(),
        ],
        const SizedBox(height: 18),
        if (account.fee case final fee?)
          FeeDetails(fee)
        else
          const Center(
            child: CircularProgressIndicator(semanticsLabel: 'Loading'),
          ),
        const SizedBox(height: 18),
        TextButton(onPressed: account.signOut, child: const Text('Log out')),
      ],
    ),
  );
}

class _ChangesLost extends StatelessWidget {
  const _ChangesLost();

  @override
  Widget build(BuildContext context) => const NoteLine(
    'Some changes made without internet reached us after the lock, so they '
    "weren't saved.",
    icon: Icons.sync_problem,
  );
}

/// Shown above the instructor's tabs from the due date until the lock.
class FeeWarning extends StatelessWidget {
  const FeeWarning({super.key});

  @override
  Widget build(BuildContext context) {
    final fee = AccountScope.maybeOf(context)?.fee;
    if (fee == null || DateTime.now().isBefore(fee.paidUntil)) {
      return const SizedBox.shrink();
    }
    return Material(
      color: Colors.white,
      child: InkWell(
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute<void>(builder: (_) => const BillingScreen()),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: NoteLine(_lockNote(fee), icon: Icons.lock_clock_outlined),
        ),
      ),
    );
  }
}

String _lockNote(MonthlyFee fee) =>
    'Your monthly fee is late. The app locks for you and your clients on '
    '${formatDate(fee.locksAt.toLocal())}.';

class FeeDetails extends StatelessWidget {
  const FeeDetails(this.fee, {super.key});

  final MonthlyFee fee;

  static String _kes(int cents) => 'KES ${formatNumber(cents ~/ 100)}';

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final late = !now.isBefore(fee.paidUntil);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (late && now.isBefore(fee.locksAt)) ...[
          NoteLine(_lockNote(fee), icon: Icons.lock_clock_outlined),
          const SizedBox(height: 14),
        ],
        Card(
          child: Column(
            children: [
              ListTile(
                title: const Text('Status'),
                subtitle: Text(late ? 'Late' : 'Active'),
              ),
              const Divider(),
              ListTile(
                title: Text(late ? 'Was due' : 'Next due date'),
                subtitle: Text(formatDate(fee.paidUntil.toLocal())),
              ),
              const Divider(),
              ListTile(
                title: const Text('Your account number'),
                subtitle: SelectableText(
                  fee.account,
                  style: numerals(30).copyWith(letterSpacing: 2),
                ),
              ),
              if (fee.creditCents > 0) ...[
                const Divider(),
                ListTile(
                  title: const Text('Left over'),
                  subtitle: Text(
                    '${_kes(fee.creditCents)}, counted towards the next month',
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        const Text(
          'Manage your subscription on the Gym Coach website.',
          style: TextStyle(fontSize: 16, color: inkSoft),
        ),
        const SectionTitle('Past payments'),
        if (fee.payments.isEmpty)
          const Text('None yet', style: TextStyle(fontSize: 16, color: inkSoft))
        else
          Card(
            child: Column(
              children: [
                for (final (i, p) in fee.payments.indexed) ...[
                  if (i > 0) const Divider(),
                  ListTile(
                    title: Text(_kes(p.cents)),
                    subtitle: Text(
                      '${formatDate(p.at.toLocal())}, code ${p.code}',
                    ),
                  ),
                ],
              ],
            ),
          ),
        const SectionTitle('Paid with a wrong account number?'),
        const _ClaimPayment(),
      ],
    );
  }
}

class _ClaimPayment extends StatefulWidget {
  const _ClaimPayment();

  @override
  State<_ClaimPayment> createState() => _ClaimPaymentState();
}

class _ClaimPaymentState extends State<_ClaimPayment> {
  final _code = TextEditingController();
  bool _busy = false;
  String? _problem;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _problem = null;
    });
    try {
      await AccountScope.maybeOf(context)!.claimPayment(_code.text);
      if (!mounted) return;
      _code.clear();
      showNote(context, 'Payment found and added to your gym');
    } on AccountProblem catch (e) {
      if (mounted) setState(() => _problem = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      TextField(
        controller: _code,
        autocorrect: false,
        textCapitalization: TextCapitalization.characters,
        onSubmitted: (_) => _submit(),
        decoration: const InputDecoration(
          labelText: 'Code from the M-Pesa message',
        ),
      ),
      if (_problem case final problem?) ...[
        const SizedBox(height: 10),
        NoteLine(problem, icon: Icons.error_outline),
      ],
      const SizedBox(height: 10),
      OutlinedButton(
        onPressed: _busy ? null : _submit,
        child: Text(_busy ? 'One moment' : 'Find my payment'),
      ),
    ],
  );
}

/// All a client sees while the gym is locked: the name of today's workout. The
/// reason is between the instructor and us, so it isn't given here.
class PausedClientScreen extends StatefulWidget {
  const PausedClientScreen(this.account, {super.key});

  final Account account;

  @override
  State<PausedClientScreen> createState() => _PausedClientScreenState();
}

class _PausedClientScreenState extends State<PausedClientScreen> {
  late Future<String?> _name = widget.account.todaysWorkoutName();
  late final AppLifecycleListener _resumed;

  @override
  void initState() {
    super.initState();
    // It may be another day by then.
    _resumed = AppLifecycleListener(onResume: _load);
  }

  @override
  void dispose() {
    _resumed.dispose();
    super.dispose();
  }

  void _load() => setState(() {
    _name = widget.account.todaysWorkoutName();
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(leading: AccountButton(widget.account)),
    body: Center(
      child: SingleChildScrollView(
        child: Column(
          children: [
            FutureBuilder(
              future: _name,
              builder: (context, result) {
                if (result.connectionState != ConnectionState.done) {
                  return const CircularProgressIndicator(
                    semanticsLabel: 'Loading',
                  );
                }
                if (result.hasError) {
                  return TextButton(
                    onPressed: _load,
                    child: const Text("Show the name of today's workout"),
                  );
                }
                return switch (result.data) {
                  null => const SizedBox.shrink(),
                  final name => Column(
                    children: [
                      const Text(
                        "Today's workout",
                        style: TextStyle(fontSize: 16, color: inkSoft),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        name,
                        textAlign: TextAlign.center,
                        style: numerals(44),
                      ),
                    ],
                  ),
                };
              },
            ),
            const EmptyNote(
              title: 'Your plan is paused',
              body: 'Please speak to your instructor.',
            ),
            if (widget.account.changesLost)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 24),
                child: _ChangesLost(),
              ),
          ],
        ),
      ),
    ),
  );
}
