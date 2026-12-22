import 'package:material_ui/material_ui.dart';

import '../account.dart';
import '../app.dart';
import '../widgets/account_button.dart';
import '../widgets/common.dart';

/// Asked once, after creating a login: instructor or client?
class RoleScreen extends StatefulWidget {
  const RoleScreen({super.key});

  @override
  State<RoleScreen> createState() => _RoleScreenState();
}

class _RoleScreenState extends State<RoleScreen> {
  final _form = GlobalKey<FormState>();
  final _text = TextEditingController();
  bool _instructor = false;
  bool _busy = false;
  String? _problem;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    final account = AccountScope.maybeOf(context)!;
    setState(() {
      _busy = true;
      _problem = null;
    });
    try {
      _instructor
          ? await account.becomeInstructor(_text.text.trim())
          : await account.joinWithCode(_text.text);
    } on AccountProblem catch (e) {
      if (mounted) setState(() => _problem = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: AccountButton.orBack(context),
      title: const Text('How do you use the gym?'),
    ),
    body: Form(
      key: _form,
      child: PageBody(
        bottom: 32,
        children: [
          Card(
            child: RadioGroup<bool>(
              groupValue: _instructor,
              onChanged: (v) => setState(() {
                _instructor = v!;
                _problem = null;
                _text.clear();
                _form.currentState!.reset();
              }),
              child: const Column(
                children: [
                  RadioListTile(
                    value: false,
                    title: Text('I train here'),
                    subtitle: Text('Your instructor gave you a code'),
                  ),
                  Divider(),
                  RadioListTile(
                    value: true,
                    title: Text("I'm an instructor"),
                    subtitle: Text('You add clients and plan their workouts'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 18),
          TextFormField(
            key: ValueKey(_instructor),
            controller: _text,
            textCapitalization: _instructor
                ? TextCapitalization.words
                : TextCapitalization.characters,
            autocorrect: _instructor,
            onFieldSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              labelText: _instructor ? 'Gym name' : 'Code',
              hintText: _instructor ? null : 'ABCD-EFGH',
            ),
            validator: (v) => v!.trim().isNotEmpty
                ? null
                : _instructor
                ? "Enter your gym's name"
                : 'Enter the code',
          ),
          if (_problem != null) ...[
            const SizedBox(height: 14),
            NoteLine(_problem!, icon: Icons.error_outline),
          ],
          const SizedBox(height: 18),
          FilledButton(
            onPressed: _busy ? null : _submit,
            child: Text(_busy ? 'One moment' : 'Continue'),
          ),
        ],
      ),
    ),
  );
}
