import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../store.dart';
import '../theme.dart';

/// A weight plate with the reps in the middle. The rim has one segment per
/// set and fills with the client's stage colour as sets are done.
class Plate extends StatelessWidget {
  const Plate({
    super.key,
    required this.item,
    required this.stage,
    required this.size,
    this.showUnit = false,
  });

  final WorkoutItem item;
  final Stage stage;
  final double size;
  final bool showUnit;

  @override
  Widget build(BuildContext context) {
    final unit = item.timed ? 'sec' : 'reps';
    return Semantics(
      label:
          '${item.target.reps} $unit, ${item.done} of ${item.target.sets} sets done',
      excludeSemantics: true,
      child: SizedBox.square(
        dimension: size,
        child: CustomPaint(
          painter: _PlatePainter(item.target.sets, item.done, stage.color),
          child: Padding(
            padding: EdgeInsets.all(size * .17),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('${item.target.reps}', style: numerals(size * .44)),
                  if (showUnit || item.timed)
                    Text(
                      unit,
                      style: TextStyle(
                        fontSize: max(12, size * .085),
                        height: 1.1,
                        fontWeight: FontWeight.w600,
                        color: inkSoft,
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
}

class _PlatePainter extends CustomPainter {
  _PlatePainter(this.sets, this.done, this.color);

  final int sets;
  final int done;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.width * .1;
    final rect = (Offset.zero & size).deflate(stroke / 2);
    final gap = sets > 1 ? min(.16, pi / sets * .4) : 0.0;
    final sweep = 2 * pi / sets;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    for (var i = 0; i < sets; i++) {
      paint.color = i < done ? color : const Color(0xFFD9DCE0);
      canvas.drawArc(
        rect,
        -pi / 2 + i * sweep + gap / 2,
        sweep - gap,
        false,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_PlatePainter old) =>
      old.sets != sets || old.done != done || old.color != color;
}

/// The client's week or month, with a dot in their stage colour.
class StageLabel extends StatelessWidget {
  const StageLabel(this.client, {super.key, this.fontSize = 14});

  final Client client;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final now = StoreScope.of(context).now();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: fontSize * .75,
          height: fontSize * .75,
          decoration: BoxDecoration(
            color: client.stageOn(now).color,
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 5),
        Text(
          client.timeInOn(now),
          style: TextStyle(
            fontSize: fontSize,
            fontWeight: FontWeight.w600,
            letterSpacing: 0,
            color: ink,
          ),
        ),
      ],
    );
  }
}

/// Counts down the rest between sets, then shows [after].
class RestClock extends StatefulWidget {
  const RestClock({
    super.key,
    required this.until,
    required this.builder,
    required this.after,
  });

  final DateTime? until;
  final Widget Function(BuildContext context, String time) builder;
  final Widget after;

  @override
  State<RestClock> createState() => _RestClockState();
}

class _RestClockState extends State<RestClock> {
  Timer? _timer;

  void _schedule(Duration left) {
    _timer?.cancel();
    // Wake just after the next whole second changes.
    final ms = left.inMilliseconds % 1000;
    _timer = Timer(Duration(milliseconds: ms + 20), () {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final now = StoreScope.of(context).now();
    final left = widget.until?.difference(now) ?? Duration.zero;
    if (left <= Duration.zero) {
      _timer?.cancel();
      return widget.after;
    }
    _schedule(left);
    final seconds = (left.inMilliseconds / 1000).ceil();
    return widget.builder(
      context,
      '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}',
    );
  }
}
