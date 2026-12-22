import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../report.dart';
import '../store.dart';
import '../theme.dart';
import '../video_queue.dart';
import '../videos.dart';
import '../widgets/common.dart';
import '../widgets/move_figure.dart';
import 'video_screen.dart';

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
                      trailing: _VideoMark(e),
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

  /// A new clip, sent once the exercise is saved.
  XFile? _newVideo;
  bool _removeVideo = false;

  // The id is needed before saving, because the video is stored under it.
  late final String _id = widget.exercise?.id ?? StoreScope.of(context).newId();

  /// How far shrinking the new clip is, from 0 to 1. Null when it isn't.
  double? _shrinking;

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
            if (store.videos != null) ...[
              _videoCard(store),
              const SizedBox(height: 14),
            ],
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
              onPressed: _shrinking != null
                  ? null
                  : () {
                      if (!_form.currentState!.validate()) return;
                      // The clip may have arrived since this page opened, so
                      // start from the exercise as it is now.
                      final e =
                          store.exercise(_id) ?? Exercise(id: _id, name: '');
                      final before = e.videoPath;
                      e
                        ..name = _name.text.trim()
                        ..note = _note.text.trim()
                        ..timed = _timed
                        ..move = _move;
                      if (_removeVideo) {
                        e.videoPath = '';
                        if (before.isNotEmpty) store.removeVideo(before);
                        store.waitingVideos?.remove(_id);
                      }
                      store.saveExercise(e);
                      if (_newVideo case final video?) {
                        _queue(store.waitingVideos!, video);
                      }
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

  Widget _videoCard(Store store) {
    if (_shrinking case final done?) {
      return _progressCard('Making the video smaller', done);
    }
    final remove = IconButton(
      tooltip: 'Remove the video',
      icon: const Icon(Icons.delete_outline),
      onPressed: () => setState(() {
        _newVideo = null;
        _removeVideo = true;
      }),
    );
    if (_newVideo != null) {
      return Card(
        child: ListTile(
          leading: const Icon(Icons.check_circle_outline),
          title: const Text('Video ready'),
          subtitle: const Text('It is sent after you save the exercise'),
          trailing: remove,
        ),
      );
    }
    final queue = store.waitingVideos!;
    return ListenableBuilder(
      listenable: queue,
      builder: (context, _) {
        final waiting = _removeVideo ? null : queue[_id];
        if (waiting != null) {
          if (waiting.sent case final sent?) {
            return _progressCard('Sending the video', sent, trailing: remove);
          }
          return Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.schedule_send_outlined),
                  title: const Text('Video saved on this phone'),
                  subtitle: Text(
                    waiting.problem ??
                        'It is sent when the internet is back and the app is '
                            'open',
                  ),
                  trailing: remove,
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: queue.retry,
                    child: const Text('Send now'),
                  ),
                ),
              ],
            ),
          );
        }
        final path = _removeVideo ? '' : store.exercise(_id)?.videoPath ?? '';
        if (path.isEmpty) return _addVideoCard();
        return Card(
          child: ListTile(
            leading: const Icon(Icons.play_circle_outline),
            title: const Text('Watch the video'),
            subtitle: const Text(
              'Opens for paid-up clients whose plan has this exercise',
            ),
            trailing: remove,
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => VideoScreen(title: _name.text, path: path),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _progressCard(String title, double done, {Widget? trailing}) => Card(
    child: ListTile(
      leading: const Icon(Icons.upload),
      title: Text(title),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 8),
        child: LinearProgressIndicator(value: done),
      ),
      trailing: trailing,
    ),
  );

  Widget _addVideoCard() => Card(
    child: Column(
      children: [
        ListTile(
          leading: const Icon(Icons.videocam_outlined),
          title: const Text('Record a video'),
          subtitle: Text(
            'About 30 seconds, ${maxVideoLength.inSeconds} at most: how to do '
            'it, and the muscles it works',
          ),
          onTap: () => _addVideo(ImageSource.camera),
        ),
        const Divider(),
        ListTile(
          leading: const Icon(Icons.video_library_outlined),
          title: const Text('Choose a video from this phone'),
          onTap: () => _addVideo(ImageSource.gallery),
        ),
      ],
    ),
  );

  Future<void> _addVideo(ImageSource source) async {
    try {
      final file = await ImagePicker().pickVideo(
        source: source,
        maxDuration: maxVideoLength,
      );
      if (file == null || !mounted) return;
      setState(() => _shrinking = 0);
      // The limit above applies to the camera only.
      var problem = await videoProblem(file);
      if (!mounted) return;
      if (problem == null) {
        final small = await shrink(
          file,
          onProgress: (done) {
            if (mounted) setState(() => _shrinking = done);
          },
        );
        final ready = small == null ? file : XFile(small.path);
        problem = sizeProblem(await ready.length());
        if (!mounted) return;
        if (problem == null) setState(() => _newVideo = ready);
      }
      if (problem != null) await _explain(problem);
    } on PlatformException catch (e, s) {
      if (e.code != 'camera_access_denied') report('Adding a video', e, s);
      if (!mounted) return;
      await _explain(
        e.code == 'camera_access_denied'
            ? "The app isn't allowed to use the camera. Open your phone's "
                  'settings, find Gym Coach under Apps, and allow the camera.'
            : "The phone couldn't give the app that video "
                  '(${e.message ?? e.code}).',
      );
    } catch (e, s) {
      report('Adding a video', e, s);
      if (mounted) await _explain("The phone couldn't read that video ($e).");
    } finally {
      if (mounted) setState(() => _shrinking = null);
    }
  }

  /// Stays until it is read, unlike a note at the bottom of the screen.
  Future<void> _explain(String problem) {
    setState(() => _shrinking = null);
    return showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("The video wasn't added"),
        content: Text(problem),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  /// This page closes at once, so a failure shows on the page underneath.
  void _queue(VideoQueue queue, XFile video) {
    final notes = ScaffoldMessenger.of(context);
    queue.add(_id, video).catchError((Object e, StackTrace s) {
      report('Keeping a video', e, s);
      notes.showSnackBar(
        const SnackBar(
          content: Text(
            "The video couldn't be saved on this phone. Check that it has "
            'free space, then add the video again.',
          ),
        ),
      );
    });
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

/// Whether an exercise has a video, or one that is still on its way.
class _VideoMark extends StatelessWidget {
  const _VideoMark(this.exercise);

  final Exercise exercise;

  @override
  Widget build(BuildContext context) {
    final queue = StoreScope.of(context).waitingVideos;
    Widget has() => exercise.hasVideo
        ? const Icon(Icons.play_circle_outline, semanticLabel: 'Has a video')
        : const SizedBox.shrink();
    if (queue == null) return has();
    return ListenableBuilder(
      listenable: queue,
      builder: (context, _) => switch (queue[exercise.id]) {
        null => has(),
        WaitingVideo(:final sent?) => SizedBox.square(
          dimension: 22,
          child: CircularProgressIndicator(
            value: sent,
            strokeWidth: 3,
            semanticsLabel: 'Sending the video',
          ),
        ),
        WaitingVideo(problem: null) => const Icon(
          Icons.schedule_send_outlined,
          semanticLabel: 'Video waiting for the internet',
        ),
        _ => const Icon(
          Icons.error_outline,
          color: warn,
          semanticLabel: "Video couldn't be sent",
        ),
      },
    );
  }
}
