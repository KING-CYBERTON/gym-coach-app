import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../theme.dart';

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
        null => Icon(
          Icons.fitness_center,
          size: widget.size * .5,
          color: inkSoft,
        ),
        final move => RepaintBoundary(
          child: CustomPaint(
            painter: _FigurePainter(_figures[move]!, _eased, widget.color),
          ),
        ),
      },
    ),
  );
}

/// Where the body is at one end of the movement, on a 100 by 100 grid with the
/// floor at 92. Knees and elbows are worked out from fixed limb lengths, so the
/// figure never stretches.
class _Pose {
  const _Pose({
    required this.neck,
    required this.hip,
    required this.feet,
    required this.hands,
  });

  final Offset neck;
  final Offset hip;

  /// The far side first, then the near side.
  final (Offset, Offset) feet;
  final (Offset, Offset) hands;

  static _Pose lerp(_Pose a, _Pose b, double t) {
    Offset mix(Offset x, Offset y) => Offset.lerp(x, y, t)!;
    return _Pose(
      neck: mix(a.neck, b.neck),
      hip: mix(a.hip, b.hip),
      feet: (mix(a.feet.$1, b.feet.$1), mix(a.feet.$2, b.feet.$2)),
      hands: (mix(a.hands.$1, b.hands.$1), mix(a.hands.$2, b.hands.$2)),
    );
  }
}

enum _Held { nothing, dumbbell, bar, cable }

class _Figure {
  const _Figure(
    this.start,
    this.end, {
    this.elbow = const Offset(0, 1),
    this.held = _Held.nothing,
    this.bench,
    this.facingUs = false,
  });

  final _Pose start;
  final _Pose end;

  /// Which way elbows point when the arm bends.
  final Offset elbow;
  final _Held held;

  /// Something to lie or sit on.
  final Rect? bench;

  /// Seen from the front, so limbs bend outwards to both sides.
  final bool facingUs;
}

(Offset, Offset) _both(double x, double y) => (Offset(x, y), Offset(x, y));

final _standing = _Pose(
  neck: const Offset(50, 25),
  hip: const Offset(50, 51),
  feet: (const Offset(47, 92), const Offset(52, 92)),
  hands: _both(54, 53),
);

final Map<Move, _Figure> _figures = {
  Move.jumpingJack: const _Figure(
    _Pose(
      neck: Offset(50, 25),
      hip: Offset(50, 51),
      feet: (Offset(45, 92), Offset(55, 92)),
      hands: (Offset(38, 51), Offset(62, 51)),
    ),
    _Pose(
      neck: Offset(50, 23),
      hip: Offset(50, 49),
      feet: (Offset(33, 87), Offset(67, 87)),
      hands: (Offset(35, -1), Offset(65, -1)),
    ),
    facingUs: true,
  ),
  Move.squat: _Figure(
    _Pose(
      neck: _standing.neck,
      hip: _standing.hip,
      feet: _standing.feet,
      hands: _both(61, 36),
    ),
    _Pose(
      neck: const Offset(52, 49),
      hip: const Offset(37, 71),
      feet: _standing.feet,
      hands: _both(63, 58),
    ),
    held: _Held.dumbbell,
  ),
  Move.hinge: _Figure(
    _standing,
    _Pose(
      neck: const Offset(65, 45),
      hip: const Offset(41, 54),
      feet: _standing.feet,
      hands: _both(62, 72),
    ),
    held: _Held.bar,
  ),
  Move.lunge: _Figure(
    _standing,
    _Pose(
      neck: const Offset(49, 45),
      hip: const Offset(48, 71),
      feet: (const Offset(28, 90), const Offset(67, 92)),
      hands: _both(51, 72),
    ),
  ),
  Move.pushUp: _Figure(
    _Pose(
      neck: const Offset(72, 62),
      hip: const Offset(48, 73),
      feet: _both(9, 90),
      hands: _both(73, 90),
    ),
    _Pose(
      neck: const Offset(74, 80),
      hip: const Offset(50, 85),
      feet: _both(9, 90),
      hands: _both(73, 91),
    ),
    elbow: const Offset(-1, -1),
  ),
  Move.plank: _Figure(
    _Pose(
      neck: const Offset(70, 76),
      hip: const Offset(45, 82),
      feet: _both(3, 90),
      hands: _both(84, 90),
    ),
    _Pose(
      neck: const Offset(70, 75),
      hip: const Offset(45, 79),
      feet: _both(3, 90),
      hands: _both(84, 90),
    ),
    elbow: const Offset(-1, 1),
  ),
  Move.benchPress: _Figure(
    _Pose(
      neck: const Offset(30, 66),
      hip: const Offset(56, 68),
      feet: _both(76, 92),
      hands: _both(33, 39),
    ),
    _Pose(
      neck: const Offset(30, 66),
      hip: const Offset(56, 68),
      feet: _both(76, 92),
      hands: _both(36, 58),
    ),
    held: _Held.bar,
    bench: const Rect.fromLTRB(16, 72, 62, 77),
  ),
  Move.row: _Figure(
    _Pose(
      neck: const Offset(65, 45),
      hip: const Offset(41, 54),
      feet: _standing.feet,
      hands: _both(66, 72),
    ),
    _Pose(
      neck: const Offset(65, 45),
      hip: const Offset(41, 54),
      feet: _standing.feet,
      hands: _both(57, 57),
    ),
    elbow: const Offset(-1, -1),
    held: _Held.dumbbell,
  ),
  Move.pulldown: _Figure(
    _Pose(
      neck: const Offset(46, 46),
      hip: const Offset(44, 72),
      feet: _both(62, 92),
      hands: _both(55, 20),
    ),
    _Pose(
      neck: const Offset(44, 46),
      hip: const Offset(44, 72),
      feet: _both(62, 92),
      hands: _both(57, 43),
    ),
    held: _Held.cable,
    bench: const Rect.fromLTRB(32, 76, 56, 81),
  ),
  Move.overheadPress: _Figure(
    _Pose(
      neck: _standing.neck,
      hip: _standing.hip,
      feet: _standing.feet,
      hands: _both(61, 24),
    ),
    _Pose(
      neck: _standing.neck,
      hip: _standing.hip,
      feet: _standing.feet,
      hands: _both(56, 0),
    ),
    elbow: const Offset(1, 1),
    held: _Held.dumbbell,
  ),
  Move.curl: _Figure(
    _standing,
    _Pose(
      neck: _standing.neck,
      hip: _standing.hip,
      feet: _standing.feet,
      hands: _both(62, 32),
    ),
    held: _Held.dumbbell,
  ),
  Move.sitUp: _Figure(
    _Pose(
      neck: const Offset(24, 86),
      hip: const Offset(50, 88),
      feet: _both(78, 92),
      hands: _both(18, 79),
    ),
    _Pose(
      neck: const Offset(37, 66),
      hip: const Offset(50, 88),
      feet: _both(78, 92),
      hands: _both(36, 56),
    ),
    elbow: const Offset(1, -1),
  ),
};

class _FigurePainter extends CustomPainter {
  _FigurePainter(this.figure, this.t, this.color) : super(repaint: t);

  final _Figure figure;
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

    final p = _Pose.lerp(figure.start, figure.end, t.value);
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
    if (figure.bench case final bench?) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(bench, const Radius.circular(2)),
        Paint()..color = kit.color,
      );
      canvas.drawLine(bench.bottomCenter, Offset(bench.center.dx, 95), kit);
    }
    if (figure.held == _Held.cable) {
      canvas.drawLine(p.hands.$2, Offset(p.hands.$2.dx, -4), stroke(line, 3));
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
    limb(p.hip, p.feet.$1, _leg, front ? left : right, front ? near : far);
    canvas.drawLine(p.neck, p.hip, stroke(color, 9));
    limb(p.hip, p.feet.$2, _leg, right, near);

    final up = p.neck - p.hip;
    canvas.drawCircle(
      p.neck + up / up.distance * 10,
      6.5,
      Paint()..color = color,
    );

    final hand = p.hands.$2;
    switch (figure.held) {
      case _Held.bar:
        // A bar seen from its end is the plate on it.
        canvas.drawCircle(hand, 9, Paint()..color = kit.color);
        canvas.drawCircle(hand, 2.5, Paint()..color = Colors.white);
      case _Held.dumbbell:
        canvas.drawLine(
          hand - const Offset(5, 0),
          hand + const Offset(5, 0),
          stroke(kit.color, 8)..strokeCap = StrokeCap.butt,
        );
      case _Held.cable:
        canvas.drawLine(
          hand - const Offset(8, 0),
          hand + const Offset(8, 0),
          kit,
        );
      case _Held.nothing:
    }
    limb(shoulder, hand, _arm, front ? right : figure.elbow, near);
  }

  @override
  bool shouldRepaint(_FigurePainter old) =>
      old.figure != figure || old.color != color;
}
