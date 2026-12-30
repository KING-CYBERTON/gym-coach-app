/// The exercises that come with the app, each with its animation.
library;

/// The movements the app can draw. See `widgets/figures.dart`. The names are
/// stored with each exercise, so they must not change.
enum Move {
  jumpingJack,
  skippingRope,
  run,
  highKnees,
  burpee,
  mountainClimber,
  cycle,
  rowMachine,
  boxJump,
  bodyweightSquat,
  squat,
  barbellSquat,
  wallSit,
  legPress,
  legExtension,
  legCurl,
  lunge,
  splitSquat,
  stepUp,
  calfRaise,
  hinge,
  deadlift,
  kettlebellSwing,
  hipThrust,
  gluteBridge,
  pushUp,
  kneePushUp,
  benchPress,
  dumbbellPress,
  inclinePress,
  chestFly,
  dips,
  row,
  barbellRow,
  seatedRow,
  pulldown,
  pullUp,
  facePull,
  superman,
  overheadPress,
  barbellPress,
  lateralRaise,
  frontRaise,
  uprightRow,
  shrug,
  curl,
  barbellCurl,
  pushdown,
  overheadExtension,
  plank,
  sidePlank,
  sitUp,
  crunch,
  bicycleCrunch,
  legRaise,
  hangingRaise;

  static Move? named(Object? name) =>
      values.where((m) => m.name == name).firstOrNull;
}

class LibraryExercise {
  const LibraryExercise(
    this.name,
    this.group,
    this.move, {
    this.words = '',
    this.timed = false,
    this.countsSteps = false,
  });

  final String name;

  /// The part of the body, which is also the heading it is listed under.
  final String group;
  final Move move;

  /// Other words people search for.
  final String words;

  /// Held for seconds instead of counted in reps.
  final bool timed;

  /// Walked, so the phone counts the steps.
  final bool countsSteps;

  /// True when every word typed starts a word of the name, the group or the
  /// other words. "pushup" finds "Push-up", and "rdl" doesn't find "Forward
  /// lunge".
  bool matches(String typed) {
    final all = _split('$name $group $words');
    final starts = [for (var i = 0; i < all.length; i++) all.skip(i).join()];
    return _split(typed)
        .map(
          (w) => w.length > 2 && w.endsWith('s')
              ? w.substring(0, w.length - 1)
              : w,
        )
        .every((w) => starts.any((s) => s.startsWith(w)));
  }
}

List<String> _split(String s) => s
    .toLowerCase()
    .split(RegExp('[^a-z0-9]+'))
    .where((w) => w.isNotEmpty)
    .toList();

String _plain(String s) => _split(s).join();

/// The library exercise with this name, however it is spaced or capitalised.
LibraryExercise? inLibrary(String name) =>
    library.where((e) => _plain(e.name) == _plain(name)).firstOrNull;

Move? libraryMove(String name) => inLibrary(name)?.move;

const library = [
  LibraryExercise(
    'Jumping jacks',
    'Whole body',
    Move.jumpingJack,
    words: 'star jumps',
  ),
  LibraryExercise(
    'Skipping rope',
    'Whole body',
    Move.skippingRope,
    words: 'jump rope',
  ),
  LibraryExercise(
    'Walking',
    'Whole body',
    Move.run,
    words: 'walk steps cardio',
    timed: true,
    countsSteps: true,
  ),
  LibraryExercise(
    'Treadmill walk',
    'Whole body',
    Move.run,
    words: 'walking incline steps cardio',
    timed: true,
    countsSteps: true,
  ),
  LibraryExercise(
    'Running',
    'Whole body',
    Move.run,
    words: 'treadmill jogging sprint',
  ),
  LibraryExercise('High knees', 'Whole body', Move.highKnees),
  LibraryExercise(
    'Marching on the spot',
    'Whole body',
    Move.highKnees,
    words: 'warm up',
  ),
  LibraryExercise('Burpees', 'Whole body', Move.burpee),
  LibraryExercise('Mountain climbers', 'Whole body', Move.mountainClimber),
  LibraryExercise(
    'Cycling',
    'Whole body',
    Move.cycle,
    words: 'stationary bike spinning',
  ),
  LibraryExercise(
    'Rowing machine',
    'Whole body',
    Move.rowMachine,
    words: 'erg cardio',
  ),
  LibraryExercise('Box jump', 'Whole body', Move.boxJump, words: 'plyometric'),
  LibraryExercise('Kettlebell swing', 'Whole body', Move.kettlebellSwing),
  LibraryExercise(
    'Bodyweight squat',
    'Legs',
    Move.bodyweightSquat,
    words: 'air squat',
  ),
  LibraryExercise(
    'Sumo squat',
    'Legs',
    Move.bodyweightSquat,
    words: 'wide squat',
  ),
  LibraryExercise(
    'Goblet squat',
    'Legs',
    Move.squat,
    words: 'dumbbell kettlebell squat',
  ),
  LibraryExercise(
    'Back squat',
    'Legs',
    Move.barbellSquat,
    words: 'barbell squat',
  ),
  LibraryExercise(
    'Front squat',
    'Legs',
    Move.barbellSquat,
    words: 'barbell squat',
  ),
  LibraryExercise('Smith machine squat', 'Legs', Move.barbellSquat),
  LibraryExercise('Wall sit', 'Legs', Move.wallSit, timed: true),
  LibraryExercise('Leg press', 'Legs', Move.legPress, words: 'machine quads'),
  LibraryExercise(
    'Leg extension',
    'Legs',
    Move.legExtension,
    words: 'machine quads',
  ),
  LibraryExercise(
    'Lying leg curl',
    'Legs',
    Move.legCurl,
    words: 'machine hamstring',
  ),
  LibraryExercise('Forward lunge', 'Legs', Move.lunge),
  LibraryExercise('Reverse lunge', 'Legs', Move.lunge),
  LibraryExercise('Walking lunge', 'Legs', Move.lunge),
  LibraryExercise(
    'Bulgarian split squat',
    'Legs',
    Move.splitSquat,
    words: 'single leg',
  ),
  LibraryExercise('Step-up', 'Legs', Move.stepUp, words: 'box'),
  LibraryExercise('Calf raise', 'Legs', Move.calfRaise),
  LibraryExercise(
    'Deadlift',
    'Legs',
    Move.deadlift,
    words: 'barbell conventional',
  ),
  LibraryExercise('Sumo deadlift', 'Legs', Move.deadlift, words: 'barbell'),
  LibraryExercise(
    'Romanian deadlift',
    'Legs',
    Move.hinge,
    words: 'rdl hamstring',
  ),
  LibraryExercise('Stiff-leg deadlift', 'Legs', Move.hinge, words: 'hamstring'),
  LibraryExercise('Good morning', 'Legs', Move.hinge, words: 'hamstring'),
  LibraryExercise(
    'Hip thrust',
    'Legs',
    Move.hipThrust,
    words: 'barbell glutes',
  ),
  LibraryExercise('Glute bridge', 'Legs', Move.gluteBridge, words: 'hip raise'),
  LibraryExercise('Push-up', 'Chest', Move.pushUp, words: 'press-up'),
  LibraryExercise('Wide push-up', 'Chest', Move.pushUp, words: 'press-up'),
  LibraryExercise(
    'Knee push-up',
    'Chest',
    Move.kneePushUp,
    words: 'press-up beginner',
  ),
  LibraryExercise('Bench press', 'Chest', Move.benchPress, words: 'barbell'),
  LibraryExercise(
    'Close-grip bench press',
    'Chest',
    Move.benchPress,
    words: 'barbell triceps',
  ),
  LibraryExercise('Dumbbell bench press', 'Chest', Move.dumbbellPress),
  LibraryExercise('Dumbbell floor press', 'Chest', Move.dumbbellPress),
  LibraryExercise(
    'Incline dumbbell press',
    'Chest',
    Move.inclinePress,
    words: 'bench',
  ),
  LibraryExercise(
    'Cable fly',
    'Chest',
    Move.chestFly,
    words: 'crossover flies',
  ),
  LibraryExercise(
    'Standing chest fly',
    'Chest',
    Move.chestFly,
    words: 'resistance band flies',
  ),
  LibraryExercise('Dips', 'Chest', Move.dips, words: 'triceps parallel bars'),
  LibraryExercise('Dumbbell row', 'Back', Move.row, words: 'bent over'),
  LibraryExercise('Barbell row', 'Back', Move.barbellRow, words: 'bent over'),
  LibraryExercise('T-bar row', 'Back', Move.barbellRow),
  LibraryExercise('Seated cable row', 'Back', Move.seatedRow, words: 'machine'),
  LibraryExercise(
    'Lat pulldown',
    'Back',
    Move.pulldown,
    words: 'cable machine',
  ),
  LibraryExercise(
    'Close-grip pulldown',
    'Back',
    Move.pulldown,
    words: 'cable machine',
  ),
  LibraryExercise('Pull-up', 'Back', Move.pullUp),
  LibraryExercise('Chin-up', 'Back', Move.pullUp, words: 'biceps'),
  LibraryExercise('Assisted pull-up', 'Back', Move.pullUp, words: 'beginner'),
  LibraryExercise('Face pull', 'Back', Move.facePull, words: 'cable rear delt'),
  LibraryExercise(
    'Superman',
    'Back',
    Move.superman,
    words: 'lower back extension',
  ),
  LibraryExercise(
    'Dumbbell shoulder press',
    'Shoulders',
    Move.overheadPress,
    words: 'overhead military',
  ),
  LibraryExercise(
    'Arnold press',
    'Shoulders',
    Move.overheadPress,
    words: 'dumbbell',
  ),
  LibraryExercise(
    'Barbell overhead press',
    'Shoulders',
    Move.barbellPress,
    words: 'shoulder military',
  ),
  LibraryExercise(
    'Push press',
    'Shoulders',
    Move.barbellPress,
    words: 'barbell overhead',
  ),
  LibraryExercise(
    'Lateral raise',
    'Shoulders',
    Move.lateralRaise,
    words: 'side raise dumbbell',
  ),
  LibraryExercise(
    'Front raise',
    'Shoulders',
    Move.frontRaise,
    words: 'dumbbell',
  ),
  LibraryExercise(
    'Upright row',
    'Shoulders',
    Move.uprightRow,
    words: 'barbell',
  ),
  LibraryExercise('Dumbbell shrug', 'Shoulders', Move.shrug, words: 'traps'),
  LibraryExercise('Dumbbell curl', 'Arms', Move.curl, words: 'biceps'),
  LibraryExercise('Hammer curl', 'Arms', Move.curl, words: 'biceps dumbbell'),
  LibraryExercise('Barbell curl', 'Arms', Move.barbellCurl, words: 'biceps'),
  LibraryExercise('EZ-bar curl', 'Arms', Move.barbellCurl, words: 'biceps'),
  LibraryExercise('Triceps pushdown', 'Arms', Move.pushdown, words: 'cable'),
  LibraryExercise(
    'Rope pushdown',
    'Arms',
    Move.pushdown,
    words: 'triceps cable',
  ),
  LibraryExercise(
    'Overhead triceps extension',
    'Arms',
    Move.overheadExtension,
    words: 'dumbbell',
  ),
  LibraryExercise('Plank', 'Core', Move.plank, words: 'abs', timed: true),
  LibraryExercise(
    'Side plank',
    'Core',
    Move.sidePlank,
    words: 'abs obliques',
    timed: true,
  ),
  LibraryExercise('Sit-up', 'Core', Move.sitUp, words: 'abs'),
  LibraryExercise('Crunch', 'Core', Move.crunch, words: 'abs'),
  LibraryExercise(
    'Bicycle crunch',
    'Core',
    Move.bicycleCrunch,
    words: 'abs obliques',
  ),
  LibraryExercise('Lying leg raise', 'Core', Move.legRaise, words: 'abs'),
  LibraryExercise('Hanging leg raise', 'Core', Move.hangingRaise, words: 'abs'),
];
