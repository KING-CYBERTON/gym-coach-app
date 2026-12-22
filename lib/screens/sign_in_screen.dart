import 'package:material_ui/material_ui.dart';

import '../account.dart';
import '../app.dart';
import '../privacy.dart';
import '../theme.dart';
import '../widgets/common.dart';

class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key, required this.onTry});

  /// Opens the trial. Null leaves it out.
  final VoidCallback? onTry;

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _new = false;
  bool _busy = false;
  bool _show = false;
  String? _problem;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    final account = AccountScope.maybeOf(context)!;
    final email = _email.text.trim();
    setState(() {
      _busy = true;
      _problem = null;
    });
    try {
      _new
          ? await account.signUp(email, _password.text)
          : await account.signIn(email, _password.text);
    } on AccountProblem catch (e) {
      if (mounted) setState(() => _problem = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _forgot() async {
    final email = _email.text.trim();
    if (!email.contains('@')) {
      setState(() => _problem = 'Type your email above first.');
      return;
    }
    try {
      await AccountScope.maybeOf(context)!.resetPassword(email);
      if (!mounted) return;
      setState(() => _problem = null);
      showNote(context, 'If $email has a login, a reset link is on its way.');
    } on AccountProblem catch (e) {
      if (mounted) setState(() => _problem = e.message);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Form(
        key: _form,
        child: AutofillGroup(
          child: PageBody(
            bottom: 32,
            children: [
              const SizedBox(height: 28),
              Text('Gym Coach', style: numerals(48)),
              const SizedBox(height: 8),
              const Text(
                'Everyone in the session gets their own exercises and reps.',
                style: TextStyle(fontSize: 17, color: inkSoft),
              ),
              const SizedBox(height: 28),
              TextFormField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                autocorrect: false,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.email],
                decoration: const InputDecoration(labelText: 'Email'),
                validator: (v) =>
                    v!.contains('@') ? null : 'Enter a full email address',
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _password,
                obscureText: !_show,
                autofillHints: [
                  _new ? AutofillHints.newPassword : AutofillHints.password,
                ],
                onFieldSubmitted: (_) => _submit(),
                decoration: InputDecoration(
                  labelText: 'Password',
                  helperText: _new ? 'At least 8 characters' : null,
                  suffixIcon: IconButton(
                    tooltip: _show ? 'Hide password' : 'Show password',
                    onPressed: () => setState(() => _show = !_show),
                    icon: Icon(_show ? Icons.visibility_off : Icons.visibility),
                  ),
                ),
                validator: (v) => _new && v!.length < 8
                    ? 'Use at least 8 characters'
                    : v!.isEmpty
                    ? 'Enter your password'
                    : null,
              ),
              if (_problem != null) ...[
                const SizedBox(height: 14),
                NoteLine(_problem!, icon: Icons.error_outline),
              ],
              const SizedBox(height: 18),
              FilledButton(
                onPressed: _busy ? null : _submit,
                child: Text(
                  _busy
                      ? 'One moment'
                      : _new
                      ? 'Create login'
                      : 'Log in',
                ),
              ),
              const SizedBox(height: 6),
              TextButton(
                onPressed: () => setState(() {
                  _new = !_new;
                  _problem = null;
                }),
                child: Text(
                  _new ? 'I already have a login' : 'New here? Create a login',
                ),
              ),
              if (!_new)
                TextButton(
                  onPressed: _forgot,
                  child: const Text('Forgot your password?'),
                ),
              const SizedBox(height: 18),
              const Divider(),
              const SizedBox(height: 6),
              if (widget.onTry case final onTry?)
                TextButton(
                  onPressed: onTry,
                  child: const Text('Try it first with made-up clients'),
                ),
              const TextButton(
                onPressed: openPrivacyPolicy,
                child: Text('Privacy policy'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
