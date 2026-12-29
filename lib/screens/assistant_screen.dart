import 'package:material_ui/material_ui.dart';

import '../account.dart';
import '../app.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'clients_screen.dart';

// An add-on, paid for on the website on top of the monthly fee. The app shows
// it only once it is paid for, and, as on the billing screen, names the website
// without linking to where it is sold.

/// Where the instructor switches the Claude assistant on, once their gym has
/// paid for it. Reached from the account menu, which lists it only then.
class AssistantScreen extends StatefulWidget {
  const AssistantScreen({super.key});

  @override
  State<AssistantScreen> createState() => _AssistantScreenState();
}

class _AssistantScreenState extends State<AssistantScreen> {
  bool _saving = false;

  @override
  Widget build(BuildContext context) {
    final account = AccountScope.maybeOf(context);
    final modules = account?.modules;
    final paid = account?.assistantPaid ?? false;
    return Scaffold(
      appBar: AppBar(title: const Text('Claude assistant')),
      body: PageBody(
        bottom: 32,
        children: [
          if (account == null || modules == null || !paid)
            const EmptyNote(
              title: 'Not paid for',
              body: "Your gym's Claude assistant has ended. You can add more "
                  'months on the Gym Coach website.',
            )
          else ...[
            Text(
              'Paid until ${formatDate(modules.assistantPaidUntil!.toLocal())}',
              style: const TextStyle(fontSize: 16, color: inkSoft),
            ),
            const SizedBox(height: 12),
            Card(
              child: SwitchListTile(
                title: const Text('Let Claude use your gym'),
                subtitle: Text(
                  modules.assistantOn
                      ? 'On. Claude can read and change your clients, plans '
                            'and food plans when you ask it to.'
                      : 'Off. Nothing is shared with Claude.',
                ),
                value: modules.assistantOn,
                onChanged: _saving ? null : (on) => _set(account, on),
              ),
            ),
            if (modules.assistantOn) ...[
              const SectionTitle('Connecting it'),
              const Text(
                'In Claude, add a connector with the address '
                'gymcoach.ayopa.co.ke/mcp, then log in with your Gym Coach '
                'login. Claude can then see your clients\u2019 records, '
                'including injuries.',
                style: TextStyle(fontSize: 16),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Future<void> _set(Account account, bool on) async {
    setState(() => _saving = true);
    try {
      await account.setAssistantOn(on);
    } catch (_) {
      if (mounted) {
        showNote(
          context,
          "That didn't save. Check your connection and try again.",
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
}
