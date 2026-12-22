import 'exercise_library.dart';
import 'models.dart';
import 'repository.dart';

/// Made-up people and plans, so the app can be tried before real clients are
/// added. Eight clients at different stages are part-way through a session.
Map<String, List<Json>> sampleData(DateTime now) {
  final exercises = [
    Exercise(
      id: 'jacks',
      name: 'Jumping jacks',
      note: 'Land softly on the balls of your feet.',
    ),
    Exercise(
      id: 'squat',
      name: 'Goblet squat',
      note: 'Hold the weight at your chest and sit between your knees.',
    ),
    Exercise(
      id: 'backsquat',
      name: 'Back squat',
      note: 'Brace first. Keep your whole foot on the floor.',
    ),
    Exercise(
      id: 'pushup',
      name: 'Push-up',
      note: 'Straight line from head to heels. Drop to your knees if your hips sag.',
    ),
    Exercise(
      id: 'bench',
      name: 'Bench press',
      note: 'Shoulder blades back and down. Always use a spotter.',
    ),
    Exercise(
      id: 'row',
      name: 'Dumbbell row',
      note: 'Pull your elbow towards your hip.',
    ),
    Exercise(
      id: 'pulldown',
      name: 'Lat pulldown',
      note: 'Bring the bar to your upper chest without leaning back.',
    ),
    Exercise(
      id: 'deadlift',
      name: 'Romanian deadlift',
      note: 'Push your hips back with a flat back.',
    ),
    Exercise(
      id: 'lunge',
      name: 'Walking lunge',
      note: 'Long step, front knee over your foot.',
    ),
    Exercise(
      id: 'plank',
      name: 'Plank',
      note: 'Squeeze your glutes and keep breathing.',
      timed: true,
    ),
  ];

  for (final e in exercises) {
    e.move = libraryMove(e.name);
  }

  var n = 0;
  PlanItem item(
    String exercise,
    int sets,
    int reps, [
    double kg = 0,
    int rest = 60,
  ]) => PlanItem(
    id: 'item${n++}',
    exerciseId: exercise,
    target: Target(sets: sets, reps: reps, kg: kg, rest: rest),
  );

  final plans = [
    Plan(
      id: 'starter',
      name: 'First week',
      stage: Stage.week1,
      days: [
        PlanDay(
          name: 'Full body',
          items: [
            item('jacks', 2, 10, 0, 45),
            item('squat', 3, 3, 4, 90),
            item('pushup', 2, 3, 0, 90),
            item('row', 2, 6, 4),
            item('plank', 2, 15),
          ],
        ),
      ],
    ),
    Plan(
      id: 'base',
      name: 'Build the base',
      stage: Stage.weeks2to4,
      days: [
        PlanDay(
          name: 'Day A',
          items: [
            item('jacks', 2, 20, 0, 30),
            item('squat', 3, 8, 10, 75),
            item('pushup', 3, 6, 0, 75),
            item('plank', 3, 25, 0, 45),
          ],
        ),
        PlanDay(
          name: 'Day B',
          items: [
            item('lunge', 3, 8, 0, 60),
            item('pulldown', 3, 10, 25),
            item('deadlift', 3, 8, 20, 75),
          ],
        ),
      ],
    ),
    Plan(
      id: 'volume',
      name: 'More reps',
      stage: Stage.month2,
      days: [
        PlanDay(
          name: 'Upper body',
          items: [
            item('bench', 4, 10, 30, 90),
            item('row', 3, 12, 14),
            item('pulldown', 3, 12, 35),
            item('pushup', 3, 12, 0, 45),
          ],
        ),
        PlanDay(
          name: 'Lower body',
          items: [
            item('backsquat', 4, 10, 40, 90),
            item('deadlift', 3, 10, 40, 90),
            item('lunge', 3, 12, 8),
            item('plank', 3, 45, 0, 45),
          ],
        ),
      ],
    ),
    Plan(
      id: 'strong',
      name: 'Strength and stamina',
      stage: Stage.month3,
      days: [
        PlanDay(
          name: 'Legs and core',
          items: [
            item('jacks', 3, 30, 0, 30),
            item('squat', 4, 20, 20, 60),
            item('backsquat', 4, 8, 60, 120),
            item('plank', 3, 60, 0, 45),
          ],
        ),
        PlanDay(
          name: 'Push and pull',
          items: [
            item('pushup', 4, 20, 0, 60),
            item('bench', 4, 8, 50, 120),
            item('pulldown', 4, 12, 45, 75),
          ],
        ),
      ],
    ),
  ];

  final today = dateOnly(now);
  DateTime ago(int days) => DateTime(today.year, today.month, today.day - days);
  final clients = [
    Client(
      id: 'brian',
      name: 'Brian Otieno',
      goal: 'Get fit',
      startDate: ago(2),
      planId: 'starter',
    ),
    Client(
      id: 'faith',
      name: 'Faith Wanjiru',
      goal: 'Build strength',
      startDate: ago(96),
      planId: 'strong',
    ),
    Client(
      id: 'kevin',
      name: 'Kevin Mwangi',
      goal: 'Lose 8 kg',
      injuries: 'Left knee: no deep lunges',
      startDate: ago(16),
      planId: 'base',
    ),
    Client(
      id: 'amina',
      name: 'Amina Hassan',
      goal: 'Lose 5 kg',
      startDate: ago(41),
      planId: 'volume',
    ),
    Client(
      id: 'dennis',
      name: 'Dennis Kiprop',
      goal: 'Run a half marathon',
      startDate: ago(4),
      planId: 'starter',
    ),
    Client(
      id: 'joy',
      name: 'Joy Akinyi',
      goal: 'Tone up',
      startDate: ago(23),
      planId: 'base',
    ),
    Client(
      id: 'peter',
      name: 'Peter Njoroge',
      goal: 'Build muscle',
      injuries: 'Right shoulder: light pressing only',
      startDate: ago(130),
      planId: 'strong',
    ),
    Client(
      id: 'mercy',
      name: 'Mercy Chebet',
      goal: 'Stay active',
      startDate: ago(48),
      planId: 'volume',
    ),
    Client(
      id: 'samuel',
      name: 'Samuel Mutua',
      goal: 'Get back in shape',
      startDate: ago(9),
      planId: 'starter',
    ),
    Client(
      id: 'grace',
      name: 'Grace Njeri',
      goal: 'Build strength',
      startDate: ago(0),
    ),
  ];

  // Everyone has paid except Grace, who is new. Amina is three days late.
  for (final c in clients) {
    if (c.id == 'grace') continue;
    c.dueDate = c.id == 'amina' ? ago(3) : ago(-12);
  }

  // How far each person is: exercises finished, then sets done on the next one.
  const progress = {
    'brian': (1, 0),
    'faith': (1, 2),
    'kevin': (1, 1),
    'amina': (0, 3),
    'dennis': (2, 1),
    'joy': (2, 0),
    'peter': (1, 1),
    'mercy': (2, 2),
  };
  var order = 0;
  final workouts = [
    for (final MapEntry(key: id, value: (finished, sets)) in progress.entries)
      () {
        final client = clients.firstWhere((c) => c.id == id);
        final day = plans.firstWhere((p) => p.id == client.planId).days.first;
        // Milliseconds apart, which is enough to keep the check-in order.
        final started = now.subtract(Duration(milliseconds: 100 - order++));
        return Workout(
          id: 'today-$id',
          clientId: id,
          planId: client.planId!,
          dayIndex: 0,
          dayName: day.name,
          startedAt: started,
          current: finished,
          items: [
            for (final (i, item) in day.items.indexed)
              WorkoutItem(
                id: item.id,
                exerciseId: item.exerciseId,
                name: exercises.firstWhere((e) => e.id == item.exerciseId).name,
                timed: exercises
                    .firstWhere((e) => e.id == item.exerciseId)
                    .timed,
                target: item.target,
                done: i < finished
                    ? item.target.sets
                    : i == finished
                    ? sets
                    : 0,
              ),
          ],
        );
      }(),
  ];

  final foodPlans = [
    FoodPlan(
      id: 'brian',
      calories: 2200,
      advice: 'Drink water through the day. Eat within two hours of training.',
      meals: const [
        Meal(
          id: 'b1',
          time: MealTime.breakfast,
          food: '2 boiled eggs, 2 slices of brown bread, tea with little sugar',
          calories: 420,
        ),
        Meal(
          id: 'b2',
          time: MealTime.morning,
          food: '1 banana and a handful of groundnuts',
          calories: 280,
        ),
        Meal(
          id: 'b3',
          time: MealTime.lunch,
          food: 'Githeri with avocado and kachumbari',
          calories: 620,
          days: {1, 3, 5, 7},
        ),
        Meal(
          id: 'b4',
          time: MealTime.lunch,
          food: 'Rice, beans and sukuma wiki',
          calories: 600,
          days: {2, 4, 6},
        ),
        Meal(
          id: 'b5',
          time: MealTime.afternoon,
          food: 'Plain yoghurt and a mango',
          calories: 230,
        ),
        Meal(
          id: 'b6',
          time: MealTime.dinner,
          food: 'Small ugali, grilled tilapia and sukuma wiki',
          calories: 610,
        ),
      ],
    ),
    FoodPlan(
      id: 'kevin',
      calories: 1900,
      advice:
          'Half the plate vegetables at lunch and dinner. No soda on weekdays.',
      meals: const [
        Meal(
          id: 'k1',
          time: MealTime.breakfast,
          food: 'Oat porridge with a banana',
          calories: 380,
        ),
        Meal(
          id: 'k2',
          time: MealTime.lunch,
          food: 'Chapati, ndengu and cabbage',
          calories: 640,
        ),
        Meal(
          id: 'k3',
          time: MealTime.afternoon,
          food: '2 boiled eggs',
          calories: 150,
        ),
        Meal(
          id: 'k4',
          time: MealTime.dinner,
          food: 'Grilled chicken, sweet potato and spinach',
          calories: 600,
        ),
      ],
    ),
  ];

  return {
    'foodPlans': [for (final f in foodPlans) f.toJson()],
    'exercises': [for (final e in exercises) e.toJson()],
    'plans': [for (final p in plans) p.toJson()],
    'clients': [for (final c in clients) c.toJson()],
    'workouts': [for (final w in workouts) w.toJson()],
  };
}
