/// The app's data. Each top-level class maps to one Firestore collection.
library;

import 'exercise_library.dart';

/// How far a client is in their training. Plans are written for a stage.
enum Stage {
  week1('Week 1'),
  weeks2to4('Weeks 2 to 4'),
  month2('Month 2'),
  month3('Month 3 and up');

  const Stage(this.label);
  final String label;
}

/// UTC to the millisecond, so a time reads and compares the same on every
/// phone. Browsers can't hold anything finer.
String _stamp(DateTime d) => DateTime.fromMillisecondsSinceEpoch(
  d.millisecondsSinceEpoch,
  isUtc: true,
).toIso8601String();

DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

int _daysBetween(DateTime a, DateTime b) => DateTime.utc(
  b.year,
  b.month,
  b.day,
).difference(DateTime.utc(a.year, a.month, a.day)).inDays;

int _fullMonthsBetween(DateTime a, DateTime b) {
  final months = (b.year - a.year) * 12 + b.month - a.month;
  // Someone who starts on the 31st completes a month on the last day of a
  // shorter month.
  final lastDay = DateTime(b.year, b.month + 1, 0).day;
  final anniversary = a.day > lastDay ? lastDay : a.day;
  return b.day >= anniversary ? months : months - 1;
}

/// The same day next month, or the month's last day when it is shorter.
DateTime monthAfter(DateTime d) {
  final lastDay = DateTime(d.year, d.month + 2, 0).day;
  return DateTime(d.year, d.month + 1, d.day > lastDay ? lastDay : d.day);
}

class Client {
  Client({
    required this.id,
    required this.name,
    required this.startDate,
    this.goal = '',
    this.injuries = '',
    this.planId,
    this.inviteCode,
    this.paidUntil,
    Map<String, Target>? overrides,
    Set<String>? unlocked,
    Set<int>? trainingDays,
  }) : overrides = overrides ?? {},
       unlocked = unlocked ?? {},
       trainingDays = trainingDays ?? {};

  final String id;
  String name;
  String goal;
  String injuries;
  DateTime startDate;
  String? planId;

  /// The code this client signs up with to see their own plan.
  String? inviteCode;

  /// When the last month the instructor marked as paid runs out: the end of
  /// [dueDate]. Null until the first payment. `storage.rules` keeps the
  /// exercise videos closed after it.
  DateTime? paidUntil;

  bool paidOn(DateTime moment) => paidUntil?.isAfter(moment) ?? false;

  /// The day the next payment is due, which is still paid for.
  DateTime? get dueDate => switch (paidUntil) {
    null => null,
    final d => DateTime(d.year, d.month, d.day - 1),
  };

  set dueDate(DateTime? day) => paidUntil = day == null
      ? null
      : DateTime(day.year, day.month, day.day + 1);

  /// Changes made for this client only, keyed by [PlanItem.id].
  final Map<String, Target> overrides;

  /// Exercises from every plan this client has been on. `storage.rules` opens
  /// only these exercises' videos to them, so earlier stages stay open.
  final Set<String> unlocked;

  /// The weekdays they train, 1 for Monday to 7 for Sunday, for reminders.
  final Set<int> trainingDays;

  Stage stageOn(DateTime day) {
    final months = _fullMonthsBetween(startDate, day);
    if (months >= 2) return Stage.month3;
    if (months == 1) return Stage.month2;
    return _daysBetween(startDate, day) < 7 ? Stage.week1 : Stage.weeks2to4;
  }

  /// "Week 1", "Week 4", "Month 3", worked out from the start date.
  String timeInOn(DateTime day) {
    final days = _daysBetween(startDate, day);
    if (days < 0) return 'Not started';
    final months = _fullMonthsBetween(startDate, day);
    return months >= 1 ? 'Month ${months + 1}' : 'Week ${days ~/ 7 + 1}';
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'goal': goal,
    'injuries': injuries,
    'startDate': startDate.toIso8601String(),
    'planId': planId,
    'inviteCode': inviteCode,
    // A number, so the security rules can compare it with the time.
    'paidUntil': paidUntil?.millisecondsSinceEpoch,
    'overrides': {for (final e in overrides.entries) e.key: e.value.toJson()},
    'unlocked': [...unlocked],
    'trainingDays': [...trainingDays]..sort(),
  };

  factory Client.fromJson(Map<String, dynamic> j) => Client(
    id: j['id'],
    name: j['name'],
    goal: j['goal'],
    injuries: j['injuries'],
    startDate: DateTime.parse(j['startDate']),
    planId: j['planId'],
    inviteCode: j['inviteCode'],
    paidUntil: switch (j['paidUntil']) {
      final int ms => DateTime.fromMillisecondsSinceEpoch(ms),
      _ => null,
    },
    overrides: {
      for (final e in (j['overrides'] as Map).entries)
        e.key as String: Target.fromJson(Map<String, dynamic>.from(e.value)),
    },
    unlocked: {...?(j['unlocked'] as List?)?.cast<String>()},
    trainingDays: {...?(j['trainingDays'] as List?)?.cast<int>()},
  );
}

class Exercise {
  Exercise({
    required this.id,
    required this.name,
    this.note = '',
    this.videoPath = '',
    this.timed = false,
    this.countsSteps = false,
    this.move,
  });

  final String id;
  String name;
  String note;

  /// Where the instructor's own clip is stored. Not a link: opening it goes
  /// through the security rules.
  String videoPath;

  bool get hasVideo => videoPath.isNotEmpty;

  /// Held for seconds instead of counted in reps, like a plank.
  bool timed;

  /// Walked, so the client's phone counts their steps toward
  /// [Target.steps] while they do it.
  bool countsSteps;

  /// The animation shown beside it. Null for a custom exercise, which gets
  /// the shared one.
  Move? move;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'move': move?.name,
    'note': note,
    'videoPath': videoPath,
    'timed': timed,
    'countsSteps': countsSteps,
  };

  factory Exercise.fromJson(Map<String, dynamic> j) => Exercise(
    id: j['id'],
    name: j['name'],
    note: j['note'],
    videoPath: j['videoPath'] ?? '',
    timed: j['timed'],
    // Exercises saved before steps were counted.
    countsSteps:
        j['countsSteps'] as bool? ??
        inLibrary(j['name'] as String)?.countsSteps ??
        false,
    // Also covers exercises saved before the library existed.
    move: Move.named(j['move']) ?? libraryMove(j['name']),
  );
}

/// What to do for one exercise: 3 sets of 8 at 20 kg, resting 60 seconds.
class Target {
  const Target({
    this.sets = 3,
    this.reps = 10,
    this.kg = 0,
    this.rest = 60,
    this.steps = 0,
  });

  final int sets;

  /// Reps, or seconds when the exercise is timed.
  final int reps;

  /// Zero means no added weight.
  final double kg;
  final int rest;

  /// The steps to walk, for an exercise that [Exercise.countsSteps]. Zero
  /// means no step target.
  final int steps;

  Target copyWith({int? sets, int? reps, double? kg, int? rest, int? steps}) =>
      Target(
        sets: sets ?? this.sets,
        reps: reps ?? this.reps,
        kg: kg ?? this.kg,
        rest: rest ?? this.rest,
        steps: steps ?? this.steps,
      );

  Map<String, dynamic> toJson() => {
    'sets': sets,
    'reps': reps,
    'kg': kg,
    'rest': rest,
    'steps': steps,
  };

  factory Target.fromJson(Map<String, dynamic> j) => Target(
    sets: j['sets'],
    reps: j['reps'],
    kg: (j['kg'] as num).toDouble(),
    rest: j['rest'],
    steps: j['steps'] ?? 0,
  );

  @override
  bool operator ==(Object other) =>
      other is Target &&
      other.sets == sets &&
      other.reps == reps &&
      other.kg == kg &&
      other.rest == rest &&
      other.steps == steps;

  @override
  int get hashCode => Object.hash(sets, reps, kg, rest, steps);
}

class PlanItem {
  PlanItem({required this.id, required this.exerciseId, required this.target});

  final String id;
  final String exerciseId;
  Target target;

  Map<String, dynamic> toJson() => {
    'id': id,
    'exerciseId': exerciseId,
    'target': target.toJson(),
  };

  factory PlanItem.fromJson(Map<String, dynamic> j) => PlanItem(
    id: j['id'],
    exerciseId: j['exerciseId'],
    target: Target.fromJson(Map<String, dynamic>.from(j['target'])),
  );
}

/// One day of a plan.
class PlanDay {
  PlanDay({required this.name, required this.items});

  String name;
  final List<PlanItem> items;

  Map<String, dynamic> toJson() => {
    'name': name,
    'items': [for (final i in items) i.toJson()],
  };

  factory PlanDay.fromJson(Map<String, dynamic> j) => PlanDay(
    name: j['name'],
    items: [
      for (final i in j['items'] as List)
        PlanItem.fromJson(Map<String, dynamic>.from(i)),
    ],
  );
}

class Plan {
  Plan({
    required this.id,
    required this.name,
    required this.stage,
    required this.days,
  });

  final String id;
  String name;
  Stage stage;
  final List<PlanDay> days;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'stage': stage.name,
    'days': [for (final d in days) d.toJson()],
  };

  factory Plan.fromJson(Map<String, dynamic> j) => Plan(
    id: j['id'],
    name: j['name'],
    stage: Stage.values.byName(j['stage']),
    days: [
      for (final d in j['days'] as List)
        PlanDay.fromJson(Map<String, dynamic>.from(d)),
    ],
  );
}

/// One exercise inside a workout, copied from the plan when the client checks
/// in, so later plan edits don't change a workout that is under way.
class WorkoutItem {
  WorkoutItem({
    required this.id,
    required this.exerciseId,
    required this.name,
    required this.timed,
    required this.target,
    this.countsSteps = false,
    this.done = 0,
    this.steps = 0,
  });

  final String id;
  final String exerciseId;
  final String name;
  final bool timed;
  Target target;

  /// Whether the client's phone counts their steps during this exercise.
  final bool countsSteps;
  int done;

  /// Steps the phone counted while this was the exercise under way.
  int steps;

  bool get complete => done >= target.sets;

  /// Whether there is a step target to walk toward.
  bool get hasStepTarget => countsSteps && target.steps > 0;
  bool get stepsReached => hasStepTarget && steps >= target.steps;

  Map<String, dynamic> toJson() => {
    'id': id,
    'exerciseId': exerciseId,
    'name': name,
    'timed': timed,
    'target': target.toJson(),
    'countsSteps': countsSteps,
    'done': done,
    'steps': steps,
  };

  factory WorkoutItem.fromJson(Map<String, dynamic> j) => WorkoutItem(
    id: j['id'],
    exerciseId: j['exerciseId'],
    name: j['name'],
    timed: j['timed'],
    target: Target.fromJson(Map<String, dynamic>.from(j['target'])),
    countsSteps: j['countsSteps'] ?? false,
    done: j['done'],
    steps: j['steps'] ?? 0,
  );
}

/// One client's workout on one day. The live board is today's workouts.
class Workout {
  Workout({
    required this.id,
    required this.clientId,
    required this.planId,
    required this.dayIndex,
    required this.dayName,
    required this.startedAt,
    required this.items,
    this.current = 0,
    this.restUntil,
    this.finishedAt,
    this.markedDone = false,
  });

  final String id;
  final String clientId;
  final String planId;

  /// Which day of the plan this was, so the next workout can take the next one.
  final int dayIndex;
  final String dayName;
  final DateTime startedAt;
  final List<WorkoutItem> items;
  int current;
  DateTime? restUntil;
  DateTime? finishedAt;

  /// Ticked as done from the client's plan after the session, instead of set
  /// by set. Only set when the workout is made that way.
  final bool markedDone;

  WorkoutItem get currentItem => items[current];
  bool get finished => finishedAt != null;
  int get setsDone => items.fold(0, (n, i) => n + i.done);
  int get setsTotal => items.fold(0, (n, i) => n + i.target.sets);

  /// Every step the phone counted in this workout.
  int get steps => items.fold(0, (n, i) => n + i.steps);

  Map<String, dynamic> toJson() => {
    'id': id,
    'clientId': clientId,
    'planId': planId,
    'dayIndex': dayIndex,
    'dayName': dayName,
    'startedAt': _stamp(startedAt),
    'items': [for (final i in items) i.toJson()],
    'current': current,
    'restUntil': restUntil == null ? null : _stamp(restUntil!),
    'finishedAt': finishedAt == null ? null : _stamp(finishedAt!),
    // Left out when false: Firestore refuses a client's change that adds a
    // field to a workout saved before this one existed.
    if (markedDone) 'markedDone': true,
  };

  factory Workout.fromJson(Map<String, dynamic> j) => Workout(
    id: j['id'],
    clientId: j['clientId'],
    planId: j['planId'],
    dayIndex: j['dayIndex'],
    dayName: j['dayName'],
    startedAt: DateTime.parse(j['startedAt']).toLocal(),
    items: [
      for (final i in j['items'] as List)
        WorkoutItem.fromJson(Map<String, dynamic>.from(i)),
    ],
    current: j['current'],
    restUntil: j['restUntil'] == null
        ? null
        : DateTime.parse(j['restUntil']).toLocal(),
    finishedAt: j['finishedAt'] == null
        ? null
        : DateTime.parse(j['finishedAt']).toLocal(),
    markedDone: j['markedDone'] ?? false,
  );
}

enum MealTime {
  breakfast('Breakfast'),
  morning('Morning snack'),
  lunch('Lunch'),
  afternoon('Afternoon snack'),
  dinner('Dinner');

  const MealTime(this.label);
  final String label;
}

class Meal {
  const Meal({
    required this.id,
    required this.time,
    required this.food,
    this.calories = 0,
    this.days = const {},
  });

  final String id;
  final MealTime time;
  final String food;

  /// Zero when the instructor didn't give a number.
  final int calories;

  /// Weekdays as in [DateTime.weekday], Monday is 1. Empty means every day.
  final Set<int> days;

  bool isOn(DateTime day) => days.isEmpty || days.contains(day.weekday);

  Map<String, dynamic> toJson() => {
    'id': id,
    'time': time.name,
    'food': food,
    'calories': calories,
    'days': [...days]..sort(),
  };

  factory Meal.fromJson(Map<String, dynamic> j) => Meal(
    id: j['id'],
    time: MealTime.values.byName(j['time']),
    food: j['food'],
    calories: j['calories'],
    days: {...(j['days'] as List).cast<int>()},
  );
}

/// What one client should eat. Has the same id as the client.
class FoodPlan {
  FoodPlan({
    required this.id,
    this.calories = 0,
    this.advice = '',
    List<Meal>? meals,
  }) : meals = meals ?? [];

  final String id;

  /// The daily target. Zero means none is set.
  int calories;
  String advice;
  final List<Meal> meals;

  bool get isEmpty => calories == 0 && advice.isEmpty && meals.isEmpty;

  /// That day's meals, from breakfast to dinner.
  List<Meal> mealsOn(DateTime day) => [
    for (final time in MealTime.values)
      ...meals.where((m) => m.time == time && m.isOn(day)),
  ];

  Map<String, dynamic> toJson() => {
    'id': id,
    'calories': calories,
    'advice': advice,
    'meals': [for (final m in meals) m.toJson()],
  };

  factory FoodPlan.fromJson(Map<String, dynamic> j) => FoodPlan(
    id: j['id'],
    calories: j['calories'],
    advice: j['advice'],
    meals: [
      for (final m in j['meals'] as List)
        Meal.fromJson(Map<String, dynamic>.from(m)),
    ],
  );
}

/// "1,800"
String formatNumber(int n) =>
    '$n'.replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ',');

String formatKg(double kg) =>
    '${kg == kg.roundToDouble() ? kg.toStringAsFixed(0) : kg.toStringAsFixed(1)} kg';

/// "3 sets of 8 · 20 kg", or "1 set of 600 sec · 2,000 steps".
String describeTarget(
  Target t, {
  required bool timed,
  bool countsSteps = false,
}) => [
  '${t.sets} ${t.sets == 1 ? 'set' : 'sets'} of ${t.reps}${timed ? ' sec' : ''}',
  if (t.kg > 0) formatKg(t.kg),
  if (countsSteps && t.steps > 0) '${formatNumber(t.steps)} steps',
].join(' · ');

/// "1,240 of 2,000 steps", or "1,240 steps" with no target.
String describeSteps(WorkoutItem item) => item.hasStepTarget
    ? '${formatNumber(item.steps)} of ${formatNumber(item.target.steps)} steps'
    : '${formatNumber(item.steps)} ${item.steps == 1 ? 'step' : 'steps'}';

const weekdays = [
  'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', //
  'Sunday',
];

/// "Mon, Wed, Fri".
String describeDays(Set<int> days) =>
    [for (final d in days.toList()..sort()) weekdays[d - 1].substring(0, 3)]
        .join(', ');
