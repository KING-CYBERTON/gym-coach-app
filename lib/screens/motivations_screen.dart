import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:video_player/video_player.dart';

import '../motivations.dart';
import '../report.dart';
import '../theme.dart';
import '../videos.dart' show shrink;
import '../widgets/account_button.dart';
import '../widgets/common.dart';

/// The member's own reasons for training, and the buttons to add more.
class MotivationsScreen extends StatelessWidget {
  const MotivationsScreen({super.key, required this.motivations});

  final Motivations motivations;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: motivations,
    builder: (context, _) {
      final m = motivations;
      final mix = m.startMix;
      return Scaffold(
        appBar: AppBar(
          leading: AccountButton.orBack(context),
          title: const Text('My why'),
        ),
        body: SafeArea(
          child: PageBody(
            bottom: 32,
            children: [
              Text(
                'Why do you train?',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 6),
              const Text(
                'Say it in your own words, with your voice or on video. When '
                'you start a workout, you hear it from yourself first.',
                style: TextStyle(fontSize: 16, color: inkSoft),
              ),
              const SizedBox(height: 14),
              AddMotivationButtons(motivations: m),
              const SizedBox(height: 12),
              const _PrivacyLine(),
              if (!m.isEmpty) ...[
                const SectionTitle('Yours'),
                Card(
                  child: SwitchListTile(
                    title: const Text('Play when I start a workout'),
                    subtitle: Text(switch (mix.length) {
                      _ when !m.playAtStart => 'Off',
                      0 => 'Tick the ones to play below',
                      1 => '1 plays',
                      final n => '$n play, oldest first',
                    }),
                    value: m.playAtStart,
                    onChanged: m.setPlaysAtStart,
                  ),
                ),
                const SizedBox(height: 8),
                Card(
                  child: Column(
                    children: [
                      for (final (i, item) in m.all.indexed) ...[
                        if (i > 0) const Divider(),
                        _MotivationTile(motivations: m, motivation: item),
                      ],
                    ],
                  ),
                ),
                if (mix.isNotEmpty)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => playMotivations(context, m, mix),
                      icon: const Icon(Icons.play_arrow),
                      label: const Text('Play them now'),
                    ),
                  ),
              ],
              if (m.backup != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: () => _restore(context, m),
                    child: const Text('Get back my online copies'),
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}

class _PrivacyLine extends StatelessWidget {
  const _PrivacyLine();

  @override
  Widget build(BuildContext context) => const Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Icon(Icons.lock_outline, size: 18, color: inkSoft),
      SizedBox(width: 6),
      Expanded(
        child: Text(
          "Kept on this phone only. Your instructor can't see them. You can "
          'back one up online if you want a copy.',
          style: TextStyle(fontSize: 14.5, color: inkSoft),
        ),
      ),
    ],
  );
}

enum _Action { play, backUp, deleteBackup, delete }

class _MotivationTile extends StatelessWidget {
  const _MotivationTile({required this.motivations, required this.motivation});

  final Motivations motivations;
  final Motivation motivation;

  static const _icons = {
    MotivationKind.text: Icons.notes,
    MotivationKind.audio: Icons.mic_none,
    MotivationKind.video: Icons.videocam_outlined,
  };

  @override
  Widget build(BuildContext context) {
    final m = motivation;
    final online = motivations.backup != null;
    return ListTile(
      leading: Icon(_icons[m.kind]),
      title: Text(m.title, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        [
          formatDay(m.createdAt),
          if (m.kind == MotivationKind.text && m.milestone != null)
            'at ${m.milestone}',
          if (m.backedUp) 'Backed up',
        ].join(' · '),
      ),
      onTap: () => playMotivations(context, motivations, [m]),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (motivations.busy.contains(m.id))
            const SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                semanticsLabel: 'Sending',
              ),
            ),
          Checkbox(
            value: m.playAtStart,
            semanticLabel: 'Play when I start',
            onChanged: (on) => motivations.setPlayAtStart(m, on ?? false),
          ),
          PopupMenuButton<_Action>(
            tooltip: 'More',
            onSelected: (a) => switch (a) {
              _Action.play => playMotivations(context, motivations, [m]),
              _Action.backUp => _backUp(context, motivations, m),
              _Action.deleteBackup => _deleteBackup(context, motivations, m),
              _Action.delete => _delete(context, motivations, m),
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: _Action.play, child: Text('Play')),
              if (online && !m.backedUp)
                const PopupMenuItem(
                  value: _Action.backUp,
                  child: Text('Back up online'),
                ),
              if (online && m.backedUp)
                const PopupMenuItem(
                  value: _Action.deleteBackup,
                  child: Text('Delete the online copy'),
                ),
              const PopupMenuItem(value: _Action.delete, child: Text('Delete')),
            ],
          ),
        ],
      ),
    );
  }
}

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', //
  'Nov', 'Dec',
];

/// "29 Dec 2026"
String formatDay(DateTime d) => '${d.day} ${_months[d.month - 1]} ${d.year}';

String _what(Motivation m) => switch (m.kind) {
  MotivationKind.text => 'note',
  MotivationKind.audio => 'voice note',
  MotivationKind.video => 'video',
};

Future<void> _backUp(
  BuildContext context,
  Motivations motivations,
  Motivation m,
) async {
  final yes = await confirm(
    context,
    title: 'Back up this ${_what(m)} online?',
    body:
        'A copy goes to Gym Coach\'s online storage, so you can get it back '
        "on a new phone. Only your login can open it, not your instructor. "
        'You can delete the online copy at any time, and it goes when you '
        'delete your account.',
    action: 'Back it up',
  );
  if (!yes || !context.mounted) return;
  try {
    await motivations.backUp(m);
    if (context.mounted) showNote(context, 'Backed up');
  } catch (e, s) {
    if (!_isConnection(e)) report('Backing up a motivation', e, s);
    if (context.mounted) {
      showNote(
        context,
        "It couldn't be backed up. Check your connection, then try again.",
      );
    }
  }
}

bool _isConnection(Object e) =>
    e is SocketException ||
    (e is PlatformException && e.code == 'retry-limit-exceeded') ||
    '$e'.contains('retry-limit-exceeded');

Future<void> _deleteBackup(
  BuildContext context,
  Motivations motivations,
  Motivation m,
) async {
  final yes = await confirm(
    context,
    title: 'Delete the online copy?',
    body: 'The one on this phone stays.',
    action: 'Delete it',
  );
  if (!yes || !context.mounted) return;
  try {
    await motivations.deleteBackup(m);
  } catch (e, s) {
    if (!_isConnection(e)) report('Deleting a motivation backup', e, s);
    if (context.mounted) {
      showNote(
        context,
        "The online copy couldn't be deleted. Check your connection, then "
        'try again.',
      );
    }
  }
}

enum _Where { phone, everywhere }

Future<void> _delete(
  BuildContext context,
  Motivations motivations,
  Motivation m,
) async {
  final where = m.backedUp
      ? await showDialog<_Where>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text('Delete this ${_what(m)}?'),
            content: const Text(
              'You can take it off this phone and keep the online copy, or '
              'delete both.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, _Where.phone),
                child: const Text('This phone only'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, _Where.everywhere),
                child: const Text('Both'),
              ),
            ],
          ),
        )
      : await confirm(
              context,
              title: 'Delete this ${_what(m)}?',
              body: "It's only on this phone, so it can't be brought back.",
              action: 'Delete',
            )
      ? _Where.everywhere
      : null;
  if (where == null) return;
  try {
    await motivations.remove(m, backupToo: where == _Where.everywhere);
  } catch (e, s) {
    if (!_isConnection(e)) report('Deleting a motivation', e, s);
    if (context.mounted) {
      showNote(
        context,
        "It's off this phone, but the online copy couldn't be deleted. "
        'Check your connection and use Get back my online copies to try '
        'again.',
      );
    }
  }
}

Future<void> _restore(BuildContext context, Motivations motivations) async {
  showNote(context, 'Looking for your online copies');
  try {
    final n = await motivations.restore();
    if (!context.mounted) return;
    showNote(context, switch (n) {
      0 => 'Everything online is already on this phone',
      1 => 'Brought back 1',
      _ => 'Brought back $n',
    });
  } catch (e, s) {
    if (!_isConnection(e)) report('Restoring motivations', e, s);
    if (context.mounted) {
      showNote(
        context,
        "Your online copies couldn't be reached. Check your connection, then "
        'try again.',
      );
    }
  }
}

/// Write, Voice and Video. [milestone] is the number of workouts the member
/// just reached, when they are recording for it.
class AddMotivationButtons extends StatelessWidget {
  const AddMotivationButtons({
    super.key,
    required this.motivations,
    this.milestone,
  });

  final Motivations motivations;
  final int? milestone;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final (kind, icon, label) in const [
        (MotivationKind.text, Icons.edit_note, 'Write'),
        (MotivationKind.audio, Icons.mic_none, 'Voice'),
        (MotivationKind.video, Icons.videocam_outlined, 'Video'),
      ])
        FilledButton.tonalIcon(
          onPressed: () => addMotivation(
            context,
            motivations,
            kind,
            milestone: milestone,
          ),
          icon: Icon(icon),
          label: Text(label),
        ),
    ],
  );
}

/// Records or writes one, and keeps it on the phone. Returns whether one was
/// added.
Future<bool> addMotivation(
  BuildContext context,
  Motivations motivations,
  MotivationKind kind, {
  int? milestone,
}) async {
  final label = milestone == null ? null : milestoneLabel(milestone);
  try {
    switch (kind) {
      case MotivationKind.text:
        final words = await showDialog<String>(
          context: context,
          builder: (_) => const _WordsDialog(),
        );
        if (words == null || words.trim().isEmpty) return false;
        await motivations.addText(words, milestone: label);
      case MotivationKind.audio:
        final path = await Navigator.push<String>(
          context,
          MaterialPageRoute(
            fullscreenDialog: true,
            builder: (_) => const VoiceRecorderScreen(),
          ),
        );
        if (path == null) return false;
        await motivations.addRecording(kind, path, milestone: label);
      case MotivationKind.video:
        final file = await ImagePicker().pickVideo(
          source: ImageSource.camera,
          preferredCameraDevice: CameraDevice.front,
          maxDuration: maxMotivationLength,
        );
        if (file == null) return false;
        if (context.mounted) showNote(context, 'Saving the video');
        // About 10 MB for 30 seconds instead of several times that.
        final small = await shrink(file);
        await motivations.addRecording(
          kind,
          small?.path ?? file.path,
          milestone: label,
        );
    }
  } on PlatformException catch (e, s) {
    final denied = e.code.contains('access_denied');
    if (!denied) report('Adding a motivation', e, s);
    if (context.mounted) {
      showNote(
        context,
        denied
            ? "Gym Coach can't use the ${kind == MotivationKind.video ? 'camera' : 'microphone'}. "
                  "Allow it for Gym Coach in your phone's settings."
            : "It couldn't be saved. Try again.",
      );
    }
    return false;
  } catch (e, s) {
    report('Adding a motivation', e, s);
    if (context.mounted) showNote(context, "It couldn't be saved. Try again.");
    return false;
  }
  if (milestone != null) await motivations.markAsked(milestone);
  if (context.mounted) showNote(context, 'Saved on this phone');
  return true;
}

class _WordsDialog extends StatefulWidget {
  const _WordsDialog();

  @override
  State<_WordsDialog> createState() => _WordsDialogState();
}

class _WordsDialogState extends State<_WordsDialog> {
  final _words = TextEditingController();

  @override
  void dispose() {
    _words.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('In your own words'),
    content: TextField(
      controller: _words,
      autofocus: true,
      minLines: 3,
      maxLines: 6,
      maxLength: maxMotivationText,
      textCapitalization: TextCapitalization.sentences,
      decoration: const InputDecoration(
        hintText: 'Why did you start? How will it feel when you get there?',
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _words.text),
        child: const Text('Save'),
      ),
    ],
  );
}

/// Records a voice note into the app's temporary folder and returns its path.
class VoiceRecorderScreen extends StatefulWidget {
  const VoiceRecorderScreen({super.key});

  @override
  State<VoiceRecorderScreen> createState() => _VoiceRecorderScreenState();
}

class _VoiceRecorderScreenState extends State<VoiceRecorderScreen> {
  final _recorder = AudioRecorder();
  DateTime? _startedAt;
  Timer? _tick;
  bool _kept = false;
  bool _stopping = false;

  Duration get _elapsed => _startedAt == null
      ? Duration.zero
      : DateTime.now().difference(_startedAt!);

  Future<void> _start() async {
    try {
      if (!await _recorder.hasPermission()) {
        if (mounted) {
          showNote(
            context,
            "Gym Coach can't use the microphone. Allow it for Gym Coach in "
            "your phone's settings.",
          );
        }
        return;
      }
      final folder = await getTemporaryDirectory();
      final path =
          '${folder.path}/voice-${DateTime.now().millisecondsSinceEpoch}.m4a';
      await _recorder.start(const RecordConfig(), path: path);
      if (!mounted) return;
      setState(() => _startedAt = DateTime.now());
      _tick = Timer.periodic(const Duration(milliseconds: 250), (_) {
        if (_elapsed >= maxMotivationLength) {
          _stop();
        } else {
          setState(() {});
        }
      });
    } catch (e, s) {
      report('Recording a voice note', e, s);
      if (mounted) showNote(context, "The recording couldn't start.");
    }
  }

  Future<void> _stop() async {
    if (_stopping) return;
    _stopping = true;
    _tick?.cancel();
    try {
      final path = await _recorder.stop();
      _kept = path != null;
      if (mounted) Navigator.pop(context, path);
    } catch (e, s) {
      report('Recording a voice note', e, s);
      if (mounted) Navigator.pop(context);
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    final recorder = _recorder;
    // Leaving without saving throws the recording away.
    unawaited(
      (_kept ? Future<void>.value() : recorder.cancel())
          .catchError((_) {})
          .then((_) => recorder.dispose()),
    );
    super.dispose();
  }

  String _clock(Duration d) =>
      '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final recording = _startedAt != null;
    return Scaffold(
      appBar: AppBar(title: const Text('Voice note')),
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  recording
                      ? 'Tell yourself why you are doing this.'
                      : 'Up to ${maxMotivationLength.inMinutes} minutes. '
                            'Only you will hear it.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 17, color: inkSoft),
                ),
                const SizedBox(height: 28),
                Text(
                  '${_clock(_elapsed)} of ${_clock(maxMotivationLength)}',
                  style: numerals(40),
                ),
                const SizedBox(height: 28),
                IconButton.filled(
                  iconSize: 48,
                  tooltip: recording ? 'Stop and save' : 'Start recording',
                  onPressed: recording ? _stop : _start,
                  icon: Icon(recording ? Icons.stop : Icons.mic),
                ),
                const SizedBox(height: 10),
                Text(recording ? 'Stop and save' : 'Start'),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Opens the player on [items], one after another.
Future<void> playMotivations(
  BuildContext context,
  Motivations motivations,
  List<Motivation> items, {
  String doneLabel = 'Done',
}) => Navigator.push(
  context,
  MaterialPageRoute<void>(
    builder: (_) => MotivationPlayerScreen(
      motivations: motivations,
      items: items,
      doneLabel: doneLabel,
    ),
  ),
);

/// Plays the member's motivations in order. Words stay until they tap Next;
/// recordings move on by themselves when they end.
class MotivationPlayerScreen extends StatefulWidget {
  const MotivationPlayerScreen({
    super.key,
    required this.motivations,
    required this.items,
    this.doneLabel = 'Done',
  });

  final Motivations motivations;
  final List<Motivation> items;
  final String doneLabel;

  @override
  State<MotivationPlayerScreen> createState() => _MotivationPlayerScreenState();
}

class _MotivationPlayerScreenState extends State<MotivationPlayerScreen> {
  int _at = 0;

  bool get _last => _at >= widget.items.length - 1;

  void _next() {
    if (!mounted) return;
    if (_last) {
      Navigator.pop(context);
    } else {
      setState(() => _at++);
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.items[_at];
    final count = widget.items.length;
    return Scaffold(
      appBar: AppBar(
        title: Text(count == 1 ? 'Your why' : 'Your why, ${_at + 1} of $count'),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: Column(
            children: [
              Text(
                [
                  'You, on ${formatDay(m.createdAt)}',
                  if (m.milestone != null) 'at ${m.milestone}',
                ].join(', '),
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 16, color: inkSoft),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: KeyedSubtree(
                  key: ValueKey(_at),
                  child: m.kind == MotivationKind.text
                      ? Center(
                          child: SingleChildScrollView(
                            child: Text(
                              m.text,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 24,
                                height: 1.35,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        )
                      : _Recording(
                          path: widget.motivations.pathOf(m),
                          video: m.kind == MotivationKind.video,
                          onEnd: _next,
                        ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  if (!_last)
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Skip the rest'),
                    ),
                  const Spacer(),
                  FilledButton(
                    onPressed: _next,
                    child: Text(_last ? widget.doneLabel : 'Next'),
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

class _Recording extends StatefulWidget {
  const _Recording({
    required this.path,
    required this.video,
    required this.onEnd,
  });

  final Future<String?> path;
  final bool video;
  final VoidCallback onEnd;

  @override
  State<_Recording> createState() => _RecordingState();
}

class _RecordingState extends State<_Recording> {
  VideoPlayerController? _player;
  late final Future<void> _loading = _load();
  bool _ended = false;

  Future<void> _load() async {
    final path = await widget.path;
    if (path == null || !await File(path).exists()) {
      throw const FileSystemException('Not on this phone');
    }
    final player = VideoPlayerController.file(File(path));
    if (!mounted) return player.dispose();
    _player = player;
    await player.initialize();
    if (!mounted) return;
    player.addListener(_check);
    await player.play();
  }

  void _check() {
    final v = _player!.value;
    if (_ended || !v.isInitialized || v.duration == Duration.zero) return;
    if (!v.isPlaying && v.position >= v.duration) {
      _ended = true;
      widget.onEnd();
    }
  }

  @override
  void dispose() {
    _player?.removeListener(_check);
    _player?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _loading,
    builder: (context, result) {
      if (result.connectionState != ConnectionState.done) {
        return const Center(
          child: CircularProgressIndicator(semanticsLabel: 'Loading'),
        );
      }
      final player = _player;
      if (result.hasError || player == null) {
        return const Center(
          child: EmptyNote(
            title: "Can't play this one",
            body: 'It may have been deleted from this phone.',
          ),
        );
      }
      return ValueListenableBuilder(
        valueListenable: player,
        builder: (context, value, _) => Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (widget.video)
              Flexible(
                child: AspectRatio(
                  aspectRatio: value.aspectRatio,
                  child: VideoPlayer(player),
                ),
              )
            else
              const Icon(Icons.graphic_eq, size: 120, color: inkSoft),
            const SizedBox(height: 12),
            VideoProgressIndicator(player, allowScrubbing: true),
            const SizedBox(height: 8),
            IconButton.filled(
              iconSize: 36,
              tooltip: value.isPlaying ? 'Pause' : 'Play',
              onPressed: value.isPlaying ? player.pause : player.play,
              icon: Icon(value.isPlaying ? Icons.pause : Icons.play_arrow),
            ),
          ],
        ),
      );
    },
  );
}

/// The trial's made-up clients each get their own motivations, kept on the
/// device like a real member's, with no online copies.
class TrialMotivations extends StatefulWidget {
  const TrialMotivations({
    super.key,
    required this.clientId,
    required this.child,
  });

  final String clientId;
  final Widget child;

  @override
  State<TrialMotivations> createState() => _TrialMotivationsState();
}

class _TrialMotivationsState extends State<TrialMotivations> {
  Motivations? _motivations;

  @override
  void initState() {
    super.initState();
    if (kIsWeb) return;
    _motivations = Motivations(
      DeviceMotivationFiles('trial-${widget.clientId}'),
    );
    unawaited(_motivations!.load());
  }

  @override
  void dispose() {
    _motivations?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      MotivationsScope(notifier: _motivations, child: widget.child);
}
