import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../store.dart';
import '../videos.dart';
import '../widgets/common.dart';

/// Plays an exercise's video, over and over until it is closed.
class VideoScreen extends StatefulWidget {
  const VideoScreen({super.key, required this.title, required this.path});

  final String title;
  final String path;

  @override
  State<VideoScreen> createState() => _VideoScreenState();
}

class _VideoScreenState extends State<VideoScreen> {
  VideoPlayerController? _player;
  late Future<void> _loading;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _loading = _load(StoreScope.of(context).videos!);
  }

  Future<void> _load(Videos videos) async {
    final player = VideoPlayerController.networkUrl(
      await videos.open(widget.path),
    );
    if (!mounted) return player.dispose();
    _player = player;
    await player.initialize();
    if (!mounted) return;
    await player.setLooping(true);
    // Browsers may refuse to start sound by themselves. The play button is
    // there for that.
    await player.play().catchError((_) {});
  }

  @override
  void dispose() {
    _player?.dispose();
    super.dispose();
  }

  void _retry() {
    final old = _player;
    _player = null;
    setState(() => _loading = _load(StoreScope.of(context).videos!));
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
              return const EmptyNote(
                title: 'Not unlocked yet',
                body: 'This video opens when your plan includes the exercise.',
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
            return _Player(_player!);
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
