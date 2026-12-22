import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../exercise_library.dart';
import '../theme.dart';
import 'figures.dart';

/// A small figure that repeats the movement of an exercise.
class MoveFigure extends StatefulWidget {
  const MoveFigure(this.move, {super.key, this.size = 48, this.color = ink});

  final Move? move;
  final double size;
  final Color color;

  @override
  State<MoveFigure> createState() => _MoveFigureState();
}

class _MoveFigureState extends State<MoveFigure>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );
  late final _eased = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeInOut,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // People who turn animations off on their phone see the working position.
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller
        ..stop()
        ..value = 1;
    } else if (!_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _eased.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox.square(
      dimension: widget.size,
      child: switch (widget.move) {
        // Every custom exercise shares this one: a dumbbell being lifted.
        null => AnimatedBuilder(
          animation: _eased,
          builder: (context, child) => Transform.translate(
            offset: Offset(0, widget.size * .12 * (1 - 2 * _eased.value)),
            child: Transform.rotate(
              angle: .5 * _eased.value - .25,
              child: child,
            ),
          ),
          child: Icon(
            Icons.fitness_center,
            size: widget.size * .6,
            color: widget.color,
          ),
        ),
        final move => RepaintBoundary(
          child: CustomPaint(
            painter: _FigurePainter(figures[move]!, _eased, widget.color),
          ),
        ),
      },
    ),
  );
}

class _FigurePainter extends CustomPainter {
  _FigurePainter(this.figure, this.t, this.color) : super(repaint: t);

  final Figure figure;
  final Animation<double> t;
  final Color color;

  static const _leg = 20.5;
  static const _arm = 14.5;

  /// The knee or elbow between two ends, on the side that [towards] points to.
  static Offset _joint(Offset a, Offset b, double limb, Offset towards) {
    final line = b - a;
    final d = line.distance;
    final middle = a + line / 2;
    if (d >= limb * 2 || d == 0) return middle;
    final out = sqrt(limb * limb - d * d / 4);
    final side = Offset(-line.dy, line.dx) / d * out;
    final same = side.dx * towards.dx + side.dy * towards.dy >= 0;
    return same ? middle + side : middle - side;
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 100);
    // Room above for hands that reach over the head.
    canvas.translate(4, 6);
    canvas.scale(.92);

    final p = Pose.lerp(figure.start, figure.end, t.value);
    Paint stroke(Color c, double width) => Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final near = stroke(color, 7);
    final far = stroke(Color.lerp(color, Colors.white, .55)!, 7);
    final kit = stroke(const Color(0xFF8A9099), 4);

    canvas.drawLine(const Offset(2, 97), const Offset(98, 97), stroke(line, 3));
    for (final (from, to) in figure.props) {
      canvas.drawLine(from, to, kit);
    }
    final hands = [p.hands.$1, p.hands.$2];
    for (final (i, from) in figure.cables.reversed.indexed) {
      canvas.drawLine(from, hands[1 - i], stroke(line, 3));
    }
    if (figure.held == Held.rope) {
      // The rope passes under the feet at the top of the jump.
      final middle = Offset(50, 170 * t.value - 60);
      canvas.drawPath(
        Path()
          ..moveTo(hands[0].dx, hands[0].dy)
          ..quadraticBezierTo(middle.dx, middle.dy, hands[1].dx, hands[1].dy),
        stroke(kit.color, 3),
      );
    }
    if (figure.footplate) {
      final foot = p.feet.$2;
      final push = foot - p.hip;
      final across = Offset(-push.dy, push.dx) / push.distance * 13;
      final at = foot + push / push.distance * 5;
      canvas.drawLine(at - across, at + across, kit);
    }

    void limb(Offset from, Offset to, double length, Offset bend, Paint paint) {
      final joint = _joint(from, to, length, bend);
      canvas.drawPath(
        Path()
          ..moveTo(from.dx, from.dy)
          ..lineTo(joint.dx, joint.dy)
          ..lineTo(to.dx, to.dy),
        paint,
      );
    }

    final front = figure.facingUs;
    const left = Offset(-1, 0);
    const right = Offset(1, 0);
    final shoulder = p.neck + const Offset(0, 1);
    limb(
      shoulder,
      p.hands.$1,
      _arm,
      front ? left : figure.elbow,
      front ? near : far,
    );
    limb(
      p.hip,
      p.feet.$1,
      _leg,
      front ? left : figure.knee,
      front ? near : far,
    );
    canvas.drawLine(p.neck, p.hip, stroke(color, 9));
    limb(p.hip, p.feet.$2, _leg, front ? right : figure.knee, near);

    final up = p.neck - p.hip;
    canvas.drawCircle(
      p.neck + up / up.distance * 10,
      6.5,
      Paint()..color = color,
    );

    for (final hand in front ? hands : [p.hands.$2]) {
      _drawHeld(canvas, hand, kit, stroke);
    }
    limb(shoulder, p.hands.$2, _arm, front ? right : figure.elbow, near);
  }

  void _drawHeld(
    Canvas canvas,
    Offset hand,
    Paint kit,
    Paint Function(Color, double) stroke,
  ) {
    switch (figure.held) {
      case Held.bar:
        // A bar seen from its end is the plate on it.
        canvas.drawCircle(hand, 9, Paint()..color = kit.color);
        canvas.drawCircle(hand, 2.5, Paint()..color = Colors.white);
      case Held.dumbbell:
        canvas.drawLine(
          hand - const Offset(5, 0),
          hand + const Offset(5, 0),
          stroke(kit.color, 8)..strokeCap = StrokeCap.butt,
        );
      case Held.kettlebell:
        canvas.drawCircle(
          hand + const Offset(0, 6),
          7,
          Paint()..color = kit.color,
        );
      case Held.handle:
        canvas.drawLine(
          hand - const Offset(5, 0),
          hand + const Offset(5, 0),
          kit,
        );
      case Held.nothing || Held.rope:
    }
  }

  @override
  bool shouldRepaint(_FigurePainter old) =>
      old.figure != figure || old.color != color;
}
