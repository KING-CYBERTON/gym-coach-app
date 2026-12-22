import 'package:material_ui/material_ui.dart';

import 'board_screen.dart';
import 'clients_screen.dart';
import 'exercises_screen.dart';
import 'fee_screen.dart';
import 'plans_screen.dart';

class InstructorShell extends StatefulWidget {
  const InstructorShell({super.key});

  @override
  State<InstructorShell> createState() => _InstructorShellState();
}

class _InstructorShellState extends State<InstructorShell> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: IndexedStack(
      index: _tab,
      children: const [
        BoardScreen(),
        ClientsScreen(),
        PlansScreen(),
        ExercisesScreen(),
      ],
    ),
    bottomNavigationBar: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const FeeWarning(),
        NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: (i) => setState(() => _tab = i),
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.view_agenda_outlined),
              selectedIcon: Icon(Icons.view_agenda),
              label: 'Live',
            ),
            NavigationDestination(
              icon: Icon(Icons.people_outline),
              selectedIcon: Icon(Icons.people),
              label: 'Clients',
            ),
            NavigationDestination(
              icon: Icon(Icons.assignment_outlined),
              selectedIcon: Icon(Icons.assignment),
              label: 'Plans',
            ),
            NavigationDestination(
              icon: Icon(Icons.fitness_center),
              label: 'Exercises',
            ),
          ],
        ),
      ],
    ),
  );
}
