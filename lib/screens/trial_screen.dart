import 'package:material_ui/material_ui.dart';

import '../store.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/plate.dart';
import 'client_today_screen.dart';
import 'instructor_shell.dart';
import 'motivations_screen.dart';

/// The app on made-up clients, for trying both sides without a login.
class TrialScreen extends StatelessWidget {
  const TrialScreen({super.key, required this.onStartOver, this.onLeave});

  final VoidCallback onStartOver;

  /// Goes to the login. Null where logins aren't available.
  final VoidCallback? onLeave;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    void open(Widget screen) =>
        Navigator.of(context)
            .push(MaterialPageRoute<void>(builder: (_) => screen));

    return Scaffold(
      body: SafeArea(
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
            const SizedBox(height: 24),
            FilledButton(
              onPressed: () => open(const InstructorShell()),
              child: const Text('Open as the instructor'),
            ),
            const SectionTitle('Or open as a client'),
            Card(
              child: Column(
                children: [
                  for (final (i, c) in store.clients.indexed) ...[
                    if (i > 0) const Divider(),
                    ListTile(
                      title: Text(c.name),
                      trailing: StageLabel(c),
                      onTap: () => open(
                        TrialMotivations(
                          clientId: c.id,
                          child: ClientShell(clientId: c.id),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'These are made-up clients. Changes stay on this device.',
              style: TextStyle(fontSize: 14.5, color: inkSoft),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () async {
                  final yes = await confirm(
                    context,
                    title: 'Start over with the sample clients?',
                    body: 'Everything you changed on this device is removed.',
                    action: 'Start over',
                  );
                  if (yes) onStartOver();
                },
                child: const Text('Start over with the sample clients'),
              ),
            ),
            if (onLeave != null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: onLeave,
                  child: const Text('Leave the trial and log in'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
