import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../store.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/move_figure.dart';

class ExercisesScreen extends StatelessWidget {
  const ExercisesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final exercises = store.exercises;
    return Scaffold(
      appBar: AppBar(title: const Text('Exercises')),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'add-exercise',
        onPressed: () => openExerciseForm(context),
        icon: const Icon(Icons.add),
        label: const Text('Add exercise'),
      ),
      body: PageBody(
        children: [
          if (exercises.isEmpty)
            const EmptyNote(
              title: 'No exercises yet',
              body: 'Add an exercise once, then use it in any plan.',
            )
          else
            Card(
              child: Column(
                children: [
                  for (final (i, e) in exercises.indexed) ...[
                    if (i > 0) const Divider(),
                    ListTile(
                      leading: MoveFigure(e.move),
                      title: Text(e.name),
                      subtitle: e.note.isEmpty ? null : Text(e.note),
                      trailing: e.videoUrl.isEmpty
                          ? null
                          : const Icon(
                              Icons.play_circle_outline,
                              semanticLabel: 'Has a video',
                            ),
                      onTap: () => openExerciseForm(context, exercise: e),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Returns the saved exercise, or null when closed without saving.
Future<Exercise?> openExerciseForm(
  BuildContext context, {
  Exercise? exercise,
}) => Navigator.push(
  context,
  MaterialPageRoute<Exercise>(builder: (_) => ExerciseForm(exercise: exercise)),
);

/// Accepts "youtu.be/abc" as well as full links. Returns null when it isn't a
/// web address.
String? normaliseLink(String text) {
  final t = text.trim();
  if (t.isEmpty) return '';
  final uri = Uri.tryParse(t.contains('://') ? t : 'https://$t');
  if (uri == null || !uri.host.contains('.') || t.contains(' ')) return null;
  return uri.scheme == 'https' || uri.scheme == 'http' ? '$uri' : null;
}

class ExerciseForm extends StatefulWidget {
  const ExerciseForm({super.key, this.exercise});

  final Exercise? exercise;

  @override
  State<ExerciseForm> createState() => _ExerciseFormState();
}

class _ExerciseFormState extends State<ExerciseForm> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.exercise?.name);
  late final _note = TextEditingController(text: widget.exercise?.note);
  late final _video = TextEditingController(text: widget.exercise?.videoUrl);
  late bool _timed = widget.exercise?.timed ?? false;
  late Move? _move = widget.exercise?.move;

  /// Comes first in the row, so it shows without scrolling.
  late Move? _suggested = _move;

  /// Until an animation is chosen by hand, it follows the name.
  late bool _moveChosen = widget.exercise != null;

  @override
  void dispose() {
    _name.dispose();
    _note.dispose();
    _video.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final old = widget.exercise;
    return Scaffold(
      appBar: AppBar(
        title: Text(old == null ? 'Add exercise' : 'Edit exercise'),
      ),
      body: Form(
        key: _form,
        child: PageBody(
          bottom: 32,
          children: [
            TextFormField(
              controller: _name,
              autofocus: old == null,
              textCapitalization: TextCapitalization.sentences,
              onChanged: (v) {
                if (!_moveChosen) {
                  setState(() => _move = _suggested = Move.guess(v));
                }
              },
              decoration: const InputDecoration(
                labelText: 'Name',
                hintText: 'Jumping jacks',
              ),
              validator: (v) {
                final name = v!.trim().toLowerCase();
                if (name.isEmpty) return 'Enter the exercise name';
                final taken = store.exercises.any(
                  (e) => e.id != old?.id && e.name.toLowerCase() == name,
                );
                return taken ? 'You already have this exercise' : null;
              },
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _note,
              textCapitalization: TextCapitalization.sentences,
              minLines: 1,
              maxLines: 4,
              decoration: const InputDecoration(
                labelText: 'Short note for the client',
                hintText: 'Keep your back straight',
              ),
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _video,
              keyboardType: TextInputType.url,
              autocorrect: false,
              decoration: const InputDecoration(labelText: 'Video link'),
              validator: (v) => normaliseLink(v!) == null
                  ? 'Enter a web link, such as youtube.com/…'
                  : null,
            ),
            const SizedBox(height: 14),
            Card(
              child: SwitchListTile(
                title: const Text('Held for time'),
                subtitle: const Text('Count seconds, not reps, like a plank'),
                value: _timed,
                onChanged: (v) => setState(() => _timed = v),
              ),
            ),
            const SectionTitle('Animation'),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                spacing: 8,
                children: [
                  for (final m in {_suggested, ...Move.values, null})
                    _MoveChoice(
                      move: m,
                      chosen: m == _move,
                      onTap: () => setState(() {
                        _move = m;
                        _moveChosen = true;
                      }),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: () {
                if (!_form.currentState!.validate()) return;
                final e = old ?? Exercise(id: store.newId(), name: '');
                e
                  ..name = _name.text.trim()
                  ..note = _note.text.trim()
                  ..videoUrl = normaliseLink(_video.text)!
                  ..timed = _timed
                  ..move = _move;
                store.saveExercise(e);
                Navigator.pop(context, e);
              },
              child: Text(old == null ? 'Add exercise' : 'Save'),
            ),
            if (old != null)
              TextButton(
                onPressed: () => _delete(context, store, old),
                child: const Text('Delete exercise'),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _delete(BuildContext context, Store store, Exercise e) async {
    final used = store.plansUsing(e);
    if (used.isNotEmpty) {
      showNote(
        context,
        'Used in ${used.map((p) => p.name).join(', ')}. '
        'Take it out of the plan first.',
      );
      return;
    }
    final yes = await confirm(
      context,
      title: 'Delete ${e.name}?',
      body: 'It is removed from your exercise list.',
      action: 'Delete',
    );
    if (!yes || !context.mounted) return;
    Navigator.pop(context);
    store.deleteExercise(e);
  }
}

class _MoveChoice extends StatelessWidget {
  const _MoveChoice({
    required this.move,
    required this.chosen,
    required this.onTap,
  });

  final Move? move;
  final bool chosen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: chosen,
    child: Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(width: chosen ? 2.5 : 1, color: chosen ? ink : line),
      ),
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          width: 104,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
            child: Column(
              children: [
                MoveFigure(move, size: 60),
                const SizedBox(height: 4),
                Text(
                  move?.label ?? 'None',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
