import 'package:material_ui/material_ui.dart';

import '../account.dart';
import '../motivations.dart';
import '../report.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// Says what goes, then asks for the password. Works while the gym is locked.
class DeleteAccountScreen extends StatefulWidget {
  const DeleteAccountScreen(this.account, {super.key});

  final Account account;

  @override
  State<DeleteAccountScreen> createState() => _DeleteAccountScreenState();
}

class _DeleteAccountScreenState extends State<DeleteAccountScreen> {
  final _password = TextEditingController();
  bool _busy = false;
  String? _problem;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    if (_password.text.isEmpty) {
      setState(() => _problem = 'Enter your password');
      return;
    }
    setState(() {
      _busy = true;
      _problem = null;
    });
    final forget = MotivationsScope.maybeOf(context)?.forgetOnThisPhone;
    try {
      // On success the app goes to the login by itself.
      await widget.account.delete(_password.text);
      // The online copies went with the account.
      await forget?.call().catchError((Object e, StackTrace s) {
        report('Deleting motivations from the phone', e, s);
      });
    } on AccountProblem catch (e) {
      if (mounted) setState(() => _problem = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: Scaffold(
      appBar: AppBar(title: const Text('Delete account')),
      body: PageBody(
        bottom: 32,
        children: [
          Text(
            'This deletes ${widget.account.email} for good. It can\'t be undone.',
            style: const TextStyle(fontSize: 17),
          ),
          for (final line in whatGoes(widget.account.profile)) ...[
            const SizedBox(height: 12),
            Text(line, style: const TextStyle(fontSize: 16, color: inkSoft)),
          ],
          const SizedBox(height: 22),
          TextField(
            controller: _password,
            obscureText: true,
            enabled: !_busy,
            autofillHints: const [AutofillHints.password],
            onSubmitted: (_) => _submit(),
            decoration: const InputDecoration(labelText: 'Your password'),
          ),
          if (_problem case final problem?) ...[
            const SizedBox(height: 14),
            NoteLine(problem, icon: Icons.error_outline),
          ],
          const SizedBox(height: 18),
          FilledButton(
            onPressed: _busy ? null : _submit,
            style: FilledButton.styleFrom(backgroundColor: warn),
            child: Text(_busy ? 'Deleting' : 'Delete my account'),
          ),
        ],
      ),
    ),
  );
}

@visibleForTesting
List<String> whatGoes(Profile? profile) => switch (profile) {
  null => const [],
  Profile(isInstructor: true) => const [
    'Your whole gym goes with it: all clients and their records, plans, '
        'exercises, videos and food plans. Your clients lose their plans too.',
    'Any paid days or money left over on your account are lost.',
    'We keep a record of payments you made, without your name.',
  ],
  _ => const [
    'Your details, workouts and food plan go with it. Your instructor can no '
        'longer see them.',
    'Your motivation recordings are deleted from this phone, along with any '
        'copies you backed up online.',
    'Walks you mapped on this phone are deleted too.',
  ],
};
