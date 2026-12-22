import 'dart:ui';

import '../exercise_library.dart';

/// Where the body is at one end of a movement, on a 100 by 100 grid with the
/// floor at 92. Knees and elbows are worked out from fixed limb lengths, so
/// the figure never stretches: an arm reaches 29 from the neck, and a leg 41
/// from the hip.
class Pose {
  const Pose(this.neck, this.hip, {required this.feet, required this.hands});

  final Offset neck;
  final Offset hip;

  /// The far side first, then the near side.
  final (Offset, Offset) feet;
  final (Offset, Offset) hands;

  static Pose lerp(Pose a, Pose b, double t) {
    Offset mix(Offset x, Offset y) => Offset.lerp(x, y, t)!;
    return Pose(
      mix(a.neck, b.neck),
      mix(a.hip, b.hip),
      feet: (mix(a.feet.$1, b.feet.$1), mix(a.feet.$2, b.feet.$2)),
      hands: (mix(a.hands.$1, b.hands.$1), mix(a.hands.$2, b.hands.$2)),
    );
  }

  Pose moved(Offset by) => Pose(
    neck + by,
    hip + by,
    feet: (feet.$1 + by, feet.$2 + by),
    hands: (hands.$1 + by, hands.$2 + by),
  );
}

enum Held { nothing, dumbbell, kettlebell, bar, handle, rope }

class Figure {
  const Figure(
    this.start,
    this.end, {
    this.elbow = const Offset(0, 1),
    this.knee = const Offset(1, 0),
    this.held = Held.nothing,
    this.props = const [],
    this.cables = const [],
    this.footplate = false,
    this.facingUs = false,
  });

  final Pose start;
  final Pose end;

  /// Which way elbows and knees point when they bend.
  final Offset elbow;
  final Offset knee;
  final Held held;

  /// Benches, bars and boxes that stay still, drawn as thick lines.
  final List<(Offset, Offset)> props;

  /// Where cables come from: the far hand's, then the near hand's. A single
  /// one goes to the near hand.
  final List<Offset> cables;

  /// A plate that the feet push.
  final bool footplate;

  /// Seen from the front, so limbs bend outwards to both sides.
  final bool facingUs;
}

Offset _o(double x, double y) => Offset(x, y);
(Offset, Offset) _two(double x, double y) => (Offset(x, y), Offset(x, y));
(Offset, Offset) _each(double x1, double y1, double x2, double y2) =>
    (Offset(x1, y1), Offset(x2, y2));

/// A bench with one leg in the middle.
List<(Offset, Offset)> _bench(double from, double to, double y) => [
  (_o(from, y), _o(to, y)),
  (_o((from + to) / 2, y), _o((from + to) / 2, 94)),
];

/// A solid box to step or jump on.
List<(Offset, Offset)> _box(double from, double to, double y) => [
  (_o(from, y), _o(to, y)),
  (_o(from, y), _o(from, 94)),
  (_o(to, y), _o(to, 94)),
];

final _feet = _each(47, 92, 52, 92);

Pose _stand((Offset, Offset) hands, {(Offset, Offset)? feet}) =>
    Pose(_o(50, 25), _o(50, 51), feet: feet ?? _feet, hands: hands);

Pose _front(
  (Offset, Offset) hands, {
  (Offset, Offset) feet = const (Offset(44, 92), Offset(56, 92)),
}) => Pose(_o(50, 25), _o(50, 51.5), feet: feet, hands: hands);

Pose _bentOver((Offset, Offset) hands) =>
    Pose(_o(65, 45), _o(41, 54), feet: _feet, hands: hands);

Pose _seated((Offset, Offset) hands, {double lean = 0}) =>
    Pose(_o(44 + lean, 46), _o(44, 72), feet: _two(62, 92), hands: hands);

final _seat = _bench(32, 56, 79);
const _up = Offset(0, -1);
const _back = Offset(-1, -1);
const _behind = Offset(-1, 0);

final Map<Move, Figure> figures = {
  // Whole body
  Move.jumpingJack: Figure(
    _front(_each(38, 51, 62, 51), feet: _each(45, 92, 55, 92)),
    Pose(
      _o(50, 23),
      _o(50, 49),
      feet: _each(33, 87, 67, 87),
      hands: _each(35, -1, 65, -1),
    ),
    facingUs: true,
  ),
  Move.skippingRope: Figure(
    _front(_each(30, 44, 70, 44)),
    _front(_each(30, 44, 70, 44)).moved(_o(0, -9)),
    held: Held.rope,
    facingUs: true,
  ),
  Move.run: Figure(
    Pose(
      _o(53, 25),
      _o(50, 51),
      feet: _each(30, 82, 62, 88),
      hands: _each(68, 34, 38, 46),
    ),
    Pose(
      _o(53, 23),
      _o(50, 49),
      feet: _each(62, 88, 30, 82),
      hands: _each(38, 46, 68, 34),
    ),
    elbow: _behind,
  ),
  Move.highKnees: Figure(
    Pose(
      _o(50, 25),
      _o(50, 51),
      feet: _each(48, 92, 66, 68),
      hands: _each(66, 32, 40, 48),
    ),
    Pose(
      _o(50, 25),
      _o(50, 51),
      feet: _each(66, 68, 48, 92),
      hands: _each(40, 48, 66, 32),
    ),
    elbow: _behind,
  ),
  Move.burpee: Figure(
    Pose(_o(50, 25), _o(50, 51), feet: _feet, hands: _two(54, -3)),
    Pose(_o(62, 64), _o(41, 72), feet: _feet, hands: _two(70, 91)),
  ),
  Move.mountainClimber: Figure(
    Pose(
      _o(72, 62),
      _o(46, 66),
      feet: _each(8, 90, 52, 86),
      hands: _two(74, 90),
    ),
    Pose(
      _o(72, 62),
      _o(46, 66),
      feet: _each(52, 86, 8, 90),
      hands: _two(74, 90),
    ),
    elbow: _back,
  ),
  Move.cycle: Figure(
    Pose(
      _o(56, 32),
      _o(38, 52),
      feet: _each(54, 88, 60, 70),
      hands: _two(76, 46),
    ),
    Pose(
      _o(56, 32),
      _o(38, 52),
      feet: _each(60, 70, 54, 88),
      hands: _two(76, 46),
    ),
    props: [
      (_o(29, 58), _o(43, 58)),
      (_o(36, 58), _o(42, 94)),
      (_o(76, 48), _o(72, 94)),
      (_o(42, 84), _o(72, 84)),
    ],
  ),
  Move.rowMachine: Figure(
    Pose(_o(50, 52), _o(42, 76), feet: _two(70, 80), hands: _two(78, 60)),
    Pose(_o(18, 53), _o(30, 76), feet: _two(70, 80), hands: _two(34, 62)),
    elbow: const Offset(-1, 1),
    knee: _up,
    held: Held.handle,
    cables: [_o(98, 66)],
    props: [(_o(14, 84), _o(92, 84)), (_o(72, 72), _o(78, 86))],
  ),
  Move.boxJump: Figure(
    Pose(_o(38, 46), _o(24, 68), feet: _two(30, 92), hands: _two(20, 58)),
    Pose(_o(74, 16), _o(70, 42), feet: _two(72, 78), hands: _two(94, 34)),
    props: _box(58, 88, 82),
  ),

  // Legs
  Move.bodyweightSquat: Figure(
    _stand(_two(74, 36)),
    Pose(_o(52, 49), _o(37, 71), feet: _feet, hands: _two(80, 52)),
  ),
  Move.squat: Figure(
    _stand(_two(61, 36)),
    Pose(_o(52, 49), _o(37, 71), feet: _feet, hands: _two(63, 58)),
    held: Held.dumbbell,
  ),
  Move.barbellSquat: Figure(
    _stand(_two(46, 27)),
    Pose(_o(52, 49), _o(37, 71), feet: _feet, hands: _two(48, 50)),
    held: Held.bar,
  ),
  Move.wallSit: Figure(
    Pose(_o(34, 45), _o(34, 71), feet: _two(54, 92), hands: _two(50, 68)),
    Pose(_o(34, 46), _o(34, 72), feet: _two(54, 92), hands: _two(50, 69)),
    props: [(_o(26, 14), _o(26, 94))],
  ),
  Move.legPress: Figure(
    Pose(_o(20, 58), _o(38, 80), feet: _two(56, 60), hands: _two(38, 84)),
    Pose(_o(20, 58), _o(38, 80), feet: _two(67, 52), hands: _two(38, 84)),
    knee: _back,
    footplate: true,
    props: [(_o(11, 60), _o(33, 87)), (_o(33, 87), _o(48, 87))],
  ),
  Move.legExtension: Figure(
    Pose(_o(38, 38), _o(40, 64), feet: _two(58, 84), hands: _two(40, 66)),
    Pose(_o(38, 38), _o(40, 64), feet: _two(80, 60), hands: _two(40, 66)),
    knee: const Offset(1, -1),
    props: [..._bench(28, 56, 72), (_o(28, 72), _o(27, 42))],
  ),
  Move.legCurl: Figure(
    Pose(_o(22, 68), _o(48, 69), feet: _two(88, 68), hands: _two(20, 82)),
    Pose(_o(22, 68), _o(48, 69), feet: _two(68, 48), hands: _two(20, 82)),
    knee: const Offset(1, 1),
    props: _bench(12, 66, 76),
  ),
  Move.lunge: Figure(
    _stand(_two(54, 53)),
    Pose(
      _o(49, 45),
      _o(48, 71),
      feet: _each(28, 90, 67, 92),
      hands: _two(51, 72),
    ),
  ),
  Move.splitSquat: Figure(
    Pose(
      _o(50, 28),
      _o(48, 53),
      feet: _each(16, 70, 60, 92),
      hands: _two(52, 56),
    ),
    Pose(
      _o(50, 45),
      _o(44, 70),
      feet: _each(16, 70, 60, 92),
      hands: _two(52, 73),
    ),
    held: Held.dumbbell,
    props: _bench(4, 24, 76),
  ),
  Move.stepUp: Figure(
    Pose(
      _o(48, 25),
      _o(46, 51),
      feet: _each(42, 92, 66, 76),
      hands: _two(50, 53),
    ),
    Pose(
      _o(68, 11),
      _o(67, 36),
      feet: _each(64, 76, 68, 76),
      hands: _two(71, 39),
    ),
    props: _box(56, 82, 81),
  ),
  Move.calfRaise: Figure(
    _stand(_two(54, 53)),
    _stand(_two(54, 53)).moved(_o(1, -9)),
    props: [(_o(42, 94), _o(62, 94))],
  ),
  Move.hinge: Figure(
    _stand(_two(54, 53)),
    _bentOver(_two(62, 72)),
    held: Held.bar,
  ),
  Move.deadlift: Figure(
    Pose(_o(63, 53), _o(38, 65), feet: _feet, hands: _two(60, 82)),
    _stand(_two(54, 53)),
    held: Held.bar,
  ),
  Move.kettlebellSwing: Figure(
    _bentOver(_two(46, 67)),
    _stand(_two(78, 29)),
    held: Held.kettlebell,
  ),
  Move.hipThrust: Figure(
    Pose(_o(28, 62), _o(48, 80), feet: _two(76, 92), hands: _two(50, 76)),
    Pose(_o(28, 62), _o(55, 62), feet: _two(76, 92), hands: _two(56, 57)),
    knee: const Offset(1, -1),
    held: Held.bar,
    props: _bench(12, 28, 70),
  ),
  Move.gluteBridge: Figure(
    Pose(_o(22, 88), _o(48, 88), feet: _two(72, 92), hands: _two(50, 91)),
    Pose(_o(22, 88), _o(47, 72), feet: _two(72, 92), hands: _two(50, 91)),
    knee: const Offset(1, -1),
  ),

  // Chest
  Move.pushUp: Figure(
    Pose(_o(72, 62), _o(48, 73), feet: _two(9, 90), hands: _two(73, 90)),
    Pose(_o(74, 80), _o(50, 85), feet: _two(9, 90), hands: _two(73, 91)),
    elbow: _back,
  ),
  Move.kneePushUp: Figure(
    Pose(_o(74, 62), _o(52, 74), feet: _two(18, 76), hands: _two(75, 90)),
    Pose(_o(76, 80), _o(52, 83), feet: _two(18, 76), hands: _two(75, 91)),
    elbow: _back,
    knee: const Offset(0, 1),
  ),
  Move.benchPress: Figure(
    Pose(_o(30, 66), _o(56, 68), feet: _two(76, 92), hands: _two(33, 38)),
    Pose(_o(30, 66), _o(56, 68), feet: _two(76, 92), hands: _two(36, 58)),
    held: Held.bar,
    props: _bench(16, 62, 75),
  ),
  Move.dumbbellPress: Figure(
    Pose(_o(30, 66), _o(56, 68), feet: _two(76, 92), hands: _two(33, 38)),
    Pose(_o(30, 66), _o(56, 68), feet: _two(76, 92), hands: _two(36, 58)),
    held: Held.dumbbell,
    props: _bench(16, 62, 75),
  ),
  Move.inclinePress: Figure(
    Pose(_o(32, 52), _o(50, 72), feet: _two(72, 92), hands: _two(42, 25)),
    Pose(_o(32, 52), _o(50, 72), feet: _two(72, 92), hands: _two(43, 46)),
    held: Held.dumbbell,
    props: [
      (_o(20, 48), _o(45, 79)),
      (_o(45, 79), _o(60, 79)),
      (_o(45, 79), _o(45, 94)),
    ],
  ),
  Move.chestFly: Figure(
    _front(_each(22, 30, 78, 30)),
    _front(_each(46, 44, 54, 44)),
    held: Held.handle,
    cables: [_o(2, 6), _o(98, 6)],
    facingUs: true,
  ),
  Move.dips: Figure(
    Pose(_o(50, 20), _o(50, 46), feet: _two(38, 78), hands: _two(54, 48)),
    Pose(_o(55, 38), _o(48, 63), feet: _two(34, 89), hands: _two(54, 48)),
    elbow: _back,
    props: [(_o(40, 51), _o(70, 51)), (_o(66, 51), _o(66, 94))],
  ),

  // Back
  Move.row: Figure(
    _bentOver(_two(66, 72)),
    _bentOver(_two(57, 57)),
    elbow: _back,
    held: Held.dumbbell,
  ),
  Move.barbellRow: Figure(
    _bentOver(_two(66, 73)),
    _bentOver(_two(56, 58)),
    elbow: _back,
    held: Held.bar,
  ),
  Move.seatedRow: Figure(
    Pose(_o(40, 48), _o(34, 73), feet: _two(72, 78), hands: _two(68, 56)),
    Pose(_o(32, 48), _o(34, 73), feet: _two(72, 78), hands: _two(46, 60)),
    elbow: const Offset(-1, 1),
    knee: _up,
    held: Held.handle,
    cables: [_o(98, 62)],
    props: [..._bench(22, 58, 81), (_o(74, 70), _o(78, 88))],
  ),
  Move.pulldown: Figure(
    _seated(_two(55, 20), lean: 2),
    _seated(_two(57, 43)),
    held: Held.handle,
    cables: [_o(57, -4)],
    props: _seat,
  ),
  Move.pullUp: Figure(
    Pose(_o(50, 32), _o(50, 58), feet: _two(38, 90), hands: _two(53, 4)),
    Pose(_o(47, 15), _o(47, 41), feet: _two(35, 73), hands: _two(53, 4)),
    elbow: const Offset(1, 1),
    props: [(_o(34, 2), _o(72, 2))],
  ),
  Move.facePull: Figure(
    _stand(_two(78, 23)),
    _stand(_two(60, 20)),
    elbow: const Offset(0, 1),
    held: Held.handle,
    cables: [_o(98, 20)],
  ),
  Move.superman: Figure(
    Pose(_o(32, 86), _o(56, 89), feet: _two(96, 90), hands: _two(4, 89)),
    Pose(_o(33, 76), _o(56, 88), feet: _two(94, 74), hands: _two(6, 66)),
  ),

  // Shoulders
  Move.overheadPress: Figure(
    _stand(_two(61, 24)),
    _stand(_two(56, -2)),
    elbow: const Offset(1, 1),
    held: Held.dumbbell,
  ),
  Move.barbellPress: Figure(
    _stand(_two(60, 25)),
    _stand(_two(53, -3)),
    elbow: const Offset(1, 1),
    held: Held.bar,
  ),
  Move.lateralRaise: Figure(
    _front(_each(38, 51, 62, 51)),
    _front(_each(21, 28, 79, 28)),
    held: Held.dumbbell,
    facingUs: true,
  ),
  Move.frontRaise: Figure(
    _stand(_two(54, 53)),
    _stand(_two(78, 27)),
    held: Held.dumbbell,
  ),
  Move.uprightRow: Figure(
    _stand(_two(55, 53)),
    _stand(_two(57, 32)),
    elbow: _up,
    held: Held.bar,
  ),
  Move.shrug: Figure(
    _stand(_two(54, 53)),
    Pose(_o(50, 20), _o(50, 51), feet: _feet, hands: _two(54, 47)),
    held: Held.dumbbell,
  ),

  // Arms
  Move.curl: Figure(
    _stand(_two(54, 53)),
    _stand(_two(62, 32)),
    held: Held.dumbbell,
  ),
  Move.barbellCurl: Figure(
    _stand(_two(54, 53)),
    _stand(_two(62, 32)),
    held: Held.bar,
  ),
  Move.pushdown: Figure(
    _stand(_two(63, 35)),
    _stand(_two(57, 53)),
    elbow: _behind,
    held: Held.handle,
    cables: [_o(63, -4)],
  ),
  Move.overheadExtension: Figure(
    _stand(_two(37, 15)),
    _stand(_two(52, -3)),
    elbow: const Offset(1, -1),
    held: Held.dumbbell,
  ),

  // Core
  Move.plank: Figure(
    Pose(_o(70, 76), _o(45, 82), feet: _two(3, 90), hands: _two(84, 90)),
    Pose(_o(70, 75), _o(45, 79), feet: _two(3, 90), hands: _two(84, 90)),
    elbow: const Offset(-1, 1),
  ),
  Move.sidePlank: Figure(
    Pose(
      _o(28, 64),
      _o(53, 80),
      feet: _two(92, 91),
      hands: _each(28, 91, 28, 36),
    ),
    Pose(
      _o(28, 63),
      _o(53, 74),
      feet: _two(92, 91),
      hands: _each(28, 91, 28, 35),
    ),
  ),
  Move.sitUp: Figure(
    Pose(_o(24, 86), _o(50, 88), feet: _two(78, 92), hands: _two(18, 79)),
    Pose(_o(37, 66), _o(50, 88), feet: _two(78, 92), hands: _two(36, 56)),
    elbow: const Offset(1, -1),
    knee: _up,
  ),
  Move.crunch: Figure(
    Pose(_o(24, 87), _o(50, 88), feet: _two(74, 92), hands: _two(18, 79)),
    Pose(_o(27, 78), _o(50, 88), feet: _two(74, 92), hands: _two(23, 69)),
    elbow: const Offset(1, -1),
    knee: _up,
  ),
  Move.bicycleCrunch: Figure(
    Pose(
      _o(27, 78),
      _o(50, 88),
      feet: _each(90, 80, 72, 70),
      hands: _two(23, 69),
    ),
    Pose(
      _o(28, 77),
      _o(50, 88),
      feet: _each(72, 70, 90, 80),
      hands: _two(24, 68),
    ),
    elbow: const Offset(1, -1),
    knee: _back,
  ),
  Move.legRaise: Figure(
    Pose(_o(22, 88), _o(48, 88), feet: _two(88, 88), hands: _two(50, 91)),
    Pose(_o(22, 88), _o(48, 88), feet: _two(54, 48), hands: _two(50, 91)),
  ),
  Move.hangingRaise: Figure(
    Pose(_o(50, 30), _o(48, 55), feet: _two(48, 95), hands: _two(51, 2)),
    Pose(_o(47, 30), _o(48, 55), feet: _two(86, 42), hands: _two(51, 2)),
    props: [(_o(34, 0), _o(70, 0))],
  ),
};
