import 'package:material_ui/material_ui.dart';

import '../exercise_library.dart';
import '../models.dart';
import '../store.dart';
import '../widgets/move_figure.dart';
import 'exercises_screen.dart';

/// Where a new exercise starts: search the ones that come with the app, or
/// make a custom one. Closes with the saved exercise.
class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key, this.search = ''});

  final String search;

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  late final _search = TextEditingController(text: widget.search);

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Add exercise')),
    body: SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: TextField(
              controller: _search,
              textInputAction: TextInputAction.search,
              decoration: const InputDecoration(
                labelText: 'Search exercises',
                hintText: 'Squat, chest, dumbbell',
                prefixIcon: Icon(Icons.search),
              ),
            ),
          ),
          Expanded(
            child: ListenableBuilder(
              listenable: _search,
              builder: (context, _) => _results(context, _search.text.trim()),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _results(BuildContext context, String typed) {
    final store = StoreScope.of(context);
    final mine = {for (final e in store.exercises) e.name.toLowerCase(): e};
    final found = library.where((e) => e.matches(typed)).toList();
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 24),
      itemCount: found.length + 1,
      itemBuilder: (context, i) {
        if (i == 0) {
          return ListTile(
            leading: const MoveFigure(null),
            title: Text(
              typed.isEmpty ? 'Custom exercise' : 'Add "$typed" as custom',
            ),
            subtitle: Text(
              found.isEmpty
                  ? 'Not in the library, so add your own'
                  : 'For one that is not in the library',
            ),
            onTap: () => _open(name: typed),
          );
        }
        final e = found[i - 1];
        final tile = ListTile(
          leading: MoveFigure(e.move),
          title: Text(e.name),
          subtitle: switch (mine[e.name.toLowerCase()]) {
            null => null,
            _ => const Text('Already in your list'),
          },
          onTap: () => _open(from: e, exercise: mine[e.name.toLowerCase()]),
        );
        if (i > 1 && found[i - 2].group == e.group) return tile;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
              child: Text(
                e.group,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            tile,
          ],
        );
      },
    );
  }

  Future<void> _open({
    LibraryExercise? from,
    Exercise? exercise,
    String name = '',
  }) async {
    final saved = await openExerciseForm(
      context,
      exercise: exercise,
      from: from,
      name: name,
    );
    if (saved != null && mounted) Navigator.pop(context, saved);
  }
}
