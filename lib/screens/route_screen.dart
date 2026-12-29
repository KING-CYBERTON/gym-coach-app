import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../theme.dart';
import '../walk_route.dart';
import '../widgets/common.dart';
import '../widgets/route_map.dart';

Future<void> openRoute(
  BuildContext context,
  RouteTracker tracker,
  WalkRoute route,
) => Navigator.push(
  context,
  MaterialPageRoute<void>(builder: (_) => RouteScreen(tracker, route)),
);

/// "Tue 29 December"
String _day(DateTime d) =>
    '${weekdays[d.weekday - 1].substring(0, 3)} ${d.day} '
    '${_months[d.month - 1]}';

const _months = [
  'January', 'February', 'March', 'April', 'May', 'June', 'July', //
  'August', 'September', 'October', 'November', 'December',
];

/// One walk on a map that can be moved and zoomed.
class RouteScreen extends StatelessWidget {
  const RouteScreen(this.tracker, this.route, {super.key});

  final RouteTracker tracker;
  final WalkRoute route;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(route.name),
      actions: [
        IconButton(
          tooltip: 'Delete this route',
          icon: const Icon(Icons.delete_outline),
          onPressed: () async {
            final yes = await confirm(
              context,
              title: 'Delete this route?',
              body:
                  "It is only on this phone, so it can't be brought back. "
                  'Your steps and sets stay.',
              action: 'Delete',
            );
            if (!yes || !context.mounted) return;
            Navigator.pop(context);
            await tracker.delete(route);
          },
        ),
      ],
    ),
    body: SafeArea(
      child: ListenableBuilder(
        listenable: tracker,
        builder: (context, _) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Text(
                '${_day(route.startedAt)} · ${describeRoute(route)}',
                style: const TextStyle(fontSize: 17, color: inkSoft),
              ),
            ),
            if (!route.isEmpty) Expanded(child: RouteMap(route)),
          ],
        ),
      ),
    ),
  );
}

/// Every walk mapped on this phone.
class MyWalksScreen extends StatelessWidget {
  const MyWalksScreen(this.tracker, {super.key});

  final RouteTracker tracker;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('My walks')),
    body: ListenableBuilder(
      listenable: tracker,
      builder: (context, _) {
        final routes = tracker.routes;
        return PageBody(
          bottom: 24,
          children: [
            if (routes.isEmpty)
              const EmptyNote(
                title: 'No mapped walks',
                body: 'Press Map my walk during a walking exercise.',
              )
            else ...[
              const Text(
                'Only on this phone. Your instructor sees your steps, not '
                'where you walked.',
                style: TextStyle(fontSize: 15, color: inkSoft),
              ),
              const SizedBox(height: 12),
              Card(
                child: Column(
                  children: [
                    for (final (i, r) in routes.indexed) ...[
                      if (i > 0) const Divider(),
                      ListTile(
                        title: Text(_day(r.startedAt)),
                        subtitle: Text('${r.name} · ${describeRoute(r)}'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => openRoute(context, tracker, r),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ],
        );
      },
    ),
  );
}
