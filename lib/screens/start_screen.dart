import 'package:material_ui/material_ui.dart';

import '../store.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/plate.dart';
import 'client_today_screen.dart';
import 'instructor_shell.dart';

/// Stands in for the login until Firebase Authentication is connected.
class StartScreen extends StatelessWidget {
  const StartScreen({super.key});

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
                      onTap: () => open(ClientTodayScreen(clientId: c.id)),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'This is a trial version with made-up clients. Logins come '
              'next. Changes stay on this device.',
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
                  if (yes) await store.resetSamples();
                },
                child: const Text('Start over with the sample clients'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
