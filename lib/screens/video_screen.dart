import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../models.dart';
import '../report.dart';
import '../screen_guard.dart';
import '../store.dart';
import '../videos.dart';
import '../widgets/common.dart';

/// Plays an exercise's video, over and over until it is closed.
class VideoScreen extends StatefulWidget {
  const VideoScreen({
    super.key,
    required this.title,
    required this.path,
    this.client,
  });

  final String title;
  final String path;

  /// The client who is watching, or null for the instructor.
  final Client? client;

  @override
  State<VideoScreen> createState() => _VideoScreenState();
}

class _VideoScreenState extends State<VideoScreen> {
  LocalVideo? _video;
  late Future<void> _loading;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    blockScreenCapture(true);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _loading = _open(StoreScope.of(context).videos!);
  }

  Future<void> _open(Videos videos) async {
    try {
      await _load(videos);
    } catch (e, s) {
      if (e is! VideoLocked) report('Playing a video', e, s);
      rethrow;
    }
  }

  Future<void> _load(Videos videos) async {
    final video = await videos.open(widget.path);
    if (!mounted) return video.dispose();
    _video = video;
    await video.player.initialize();
    if (!mounted) return;
    await video.player.setLooping(true);
    // Browsers may refuse to start sound by themselves. The play button is
    // there for that.
    await video.player.play().catchError((_) {});
  }

  @override
  void dispose() {
    _video?.dispose();
    blockScreenCapture(false);
    super.dispose();
  }

  void _retry() {
    final old = _video;
    _video = null;
    setState(() => _loading = _open(StoreScope.of(context).videos!));
    old?.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.title)),
    body: SafeArea(
      child: Center(
        child: FutureBuilder(
          future: _loading,
          builder: (context, result) {
            if (result.connectionState != ConnectionState.done) {
              return const CircularProgressIndicator(
                semanticsLabel: 'Loading the video',
              );
            }
            if (result.error is VideoLocked) {
              // Google Play doesn't allow pointing people to a payment made
              // outside the app, so this doesn't mention paying.
              final paid = widget.client?.paidOn(StoreScope.of(context).now());
              return EmptyNote(
                title: 'This video is locked',
                body: paid ?? true
                    ? 'It opens when your plan includes the exercise.'
                    : 'Ask your instructor to open it for you.',
              );
            }
            if (result.hasError) {
              return EmptyNote(
                title: "Can't play the video",
                body: 'Check your connection, then try again.',
                action: FilledButton(
                  onPressed: _retry,
                  child: const Text('Try again'),
                ),
              );
            }
            return _Player(_video!.player);
          },
        ),
      ),
    ),
  );
}

class _Player extends StatelessWidget {
  const _Player(this.player);

  final VideoPlayerController player;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: player,
    builder: (context, value, _) => Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Flexible(
          child: AspectRatio(
            aspectRatio: value.aspectRatio,
            child: VideoPlayer(player),
          ),
        ),
        VideoProgressIndicator(player, allowScrubbing: true),
        const SizedBox(height: 8),
        IconButton.filled(
          iconSize: 36,
          tooltip: value.isPlaying ? 'Pause' : 'Play',
          onPressed: value.isPlaying ? player.pause : player.play,
          icon: Icon(value.isPlaying ? Icons.pause : Icons.play_arrow),
        ),
        const SizedBox(height: 12),
      ],
    ),
  );
}
