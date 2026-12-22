import 'package:material_ui/material_ui.dart';

import '../account.dart';
import '../app.dart';
import '../reminders.dart';
import '../screens/fee_screen.dart';
import '../screens/reminders_screen.dart';

/// Shows which login is open and lets the person log out.
class AccountButton extends StatelessWidget {
  const AccountButton(this.account, {super.key});

  final Account account;

  /// The account menu when logged in. In the trial, null, which leaves the
  /// app bar's own back arrow.
  static Widget? orBack(BuildContext context) {
    final account = AccountScope.maybeOf(context);
    return account == null ? null : AccountButton(account);
  }

  @override
  Widget build(BuildContext context) => PopupMenuButton<void>(
    tooltip: 'Your account',
    icon: const Icon(Icons.account_circle_outlined, size: 28),
    itemBuilder: (_) => [
      PopupMenuItem(enabled: false, child: Text(account.email)),
      if ((account.profile?.isInstructor ?? false) && !account.locked)
        PopupMenuItem(
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute<void>(builder: (_) => const BillingScreen()),
          ),
          child: const Text('Billing'),
        ),
      if (RemindersScope.maybeOf(context) case final reminders?)
        PopupMenuItem(
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) => RemindersScreen(clientId: reminders.clientId),
            ),
          ),
          child: const Text('Reminders'),
        ),
      PopupMenuItem(onTap: account.signOut, child: const Text('Log out')),
    ],
  );
}
