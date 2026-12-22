import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../reminders.dart';
import '../store.dart';
import '../widgets/common.dart';

/// Offers reminders once, and says why before the phone asks for permission.
class RemindersOffer extends StatelessWidget {
  const RemindersOffer({super.key});

  @override
  Widget build(BuildContext context) {
    final reminders = RemindersScope.maybeOf(context);
    if (reminders == null || !reminders.undecided) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Want a reminder?',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 4),
              const Text(
                'Your phone can remind you on workout days and tell you when '
                'your instructor changes your plan. It asks for your '
                'permission first.',
              ),
              const SizedBox(height: 4),
              Wrap(
                spacing: 8,
                children: [
                  TextButton(
                    onPressed: () => _turnOn(context, reminders),
                    child: const Text('Turn on'),
                  ),
                  TextButton(
                    onPressed: reminders.turnOff,
                    child: const Text('No thanks'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> _turnOn(BuildContext context, Reminders reminders) async {
  final allowed = await reminders.turnOn();
  if (allowed || !context.mounted) return;
  showNote(
    context,
    "Notifications are off for Gym Coach. Open your phone's settings, find "
    'Gym Coach under Apps, and allow them.',
  );
}

/// Opened from the account menu.
class RemindersScreen extends StatelessWidget {
  const RemindersScreen({super.key, required this.clientId});

  final String clientId;

  @override
  Widget build(BuildContext context) {
    final reminders = RemindersScope.maybeOf(context)!;
    final days = StoreScope.of(context).client(clientId)?.trainingDays ?? {};
    final time = TimeOfDay(
      hour: reminders.minutes ~/ 60,
      minute: reminders.minutes % 60,
    );
    final on = reminders.on ?? false;
    return Scaffold(
      appBar: AppBar(title: const Text('Reminders')),
      body: PageBody(
        bottom: 32,
        children: [
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  title: const Text('Reminders on this phone'),
                  subtitle: const Text(
                    'On workout days, and when your plan changes',
                  ),
                  value: on,
                  onChanged: (v) =>
                      v ? _turnOn(context, reminders) : reminders.turnOff(),
                ),
                const Divider(),
                ListTile(
                  enabled: on,
                  title: const Text('Time'),
                  subtitle: Text(time.format(context)),
                  trailing: const Icon(Icons.schedule, size: 20),
                  onTap: () async {
                    final t = await showTimePicker(
                      context: context,
                      initialTime: time,
                    );
                    if (t != null) {
                      await reminders.setTime(t.hour * 60 + t.minute);
                    }
                  },
                ),
                const Divider(),
                ListTile(
                  title: const Text('Your workout days'),
                  subtitle: Text(
                    days.isEmpty
                        ? "Your instructor hasn't set them yet"
                        : describeDays(days),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
