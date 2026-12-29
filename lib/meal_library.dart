/// Ready-made food plans that come with the app, by goal, like the exercise
/// library. An instructor picks one and changes it for the client.
///
/// They are general plans for healthy adults, written for this app. The
/// calories are rounded estimates for the portions named, worked out from
/// USDA FoodData Central, which is in the public domain. They are not medical
/// advice: the screen says so, and points to a doctor or dietitian.
library;

import 'models.dart';

enum MealGoal {
  weightLoss('Weight loss', 'lose weight fat slim cut reduce'),
  bodyTone('Body tone', 'tone shape fit firm lean active healthy'),
  muscleBuild('Muscle building', 'muscle build gain bulk mass strength strong');

  const MealGoal(this.label, this.words);
  final String label;

  /// Words in a client's goal that point to this one.
  final String words;
}

/// The goal that fits what the instructor wrote for the client, if any. "Lose
/// 8 kg" is weight loss, "Tone up" is body tone and "Build muscle" is muscle
/// building. Muscle building is checked first, so "Gain weight" is that and
/// not weight loss, and body tone last, so "Tone up and lose weight" is
/// weight loss.
MealGoal? mealGoalFor(String clientGoal) {
  final typed = _split(clientGoal);
  for (final goal in const [
    MealGoal.muscleBuild,
    MealGoal.weightLoss,
    MealGoal.bodyTone,
  ]) {
    final words = _split(goal.words);
    if (typed.any((t) => words.any((w) => t.startsWith(w)))) return goal;
  }
  return null;
}

class LibraryMeal {
  const LibraryMeal(this.time, this.food, this.calories, {this.days = const {}});

  final MealTime time;
  final String food;
  final int calories;

  /// As in [Meal.days]. Empty means every day.
  final Set<int> days;
}

class LibraryMealPlan {
  const LibraryMealPlan(
    this.name,
    this.goal,
    this.calories,
    this.meals, {
    this.words = '',
  });

  final String name;
  final MealGoal goal;

  /// The daily target the meals add up to.
  final int calories;
  final List<LibraryMeal> meals;

  /// Other words people search for.
  final String words;

  String get advice => _advice[goal]!;

  bool matches(String typed) {
    final all = _split('$name ${goal.label} $words');
    return _split(typed).every((t) => all.any((w) => w.startsWith(t)));
  }

  /// The meals on that weekday, from breakfast to dinner.
  List<LibraryMeal> mealsOn(int weekday) => [
    for (final time in MealTime.values)
      ...meals.where(
        (m) => m.time == time && (m.days.isEmpty || m.days.contains(weekday)),
      ),
  ];

  int caloriesOn(int weekday) =>
      mealsOn(weekday).fold(0, (sum, m) => sum + m.calories);

  /// Puts this plan in place of whatever [food] had. [newId] gives each meal
  /// its own id, so the instructor can then change one without the others.
  void applyTo(FoodPlan food, String Function() newId) {
    food
      ..calories = calories
      ..advice = advice
      ..meals.clear()
      ..meals.addAll([
        for (final m in meals)
          Meal(
            id: newId(),
            time: m.time,
            food: m.food,
            calories: m.calories,
            days: m.days,
          ),
      ]);
  }
}

List<String> _split(String s) => s
    .toLowerCase()
    .split(RegExp('[^a-z0-9]+'))
    .where((w) => w.isNotEmpty)
    .toList();

/// Shown under the plans, and on the client's screen with the advice.
const mealLibraryNote =
    'General plans for healthy adults, not medical advice. Calories are '
    'rounded estimates. For diabetes, high blood pressure, pregnancy, food '
    'allergies or anyone under 18, check with a doctor or dietitian first.';

const _advice = {
  MealGoal.weightLoss:
      'Fill half the plate with vegetables. Drink water instead of soda or '
      'juice, and keep sugar out of tea. Fried food, mandazi and chips once a '
      'week at most. Eat slowly and stop when nearly full. About half a kilo a '
      'week is a good pace.',
  MealGoal.bodyTone:
      'Have some protein at every meal: eggs, beans, ndengu, fish, chicken or '
      'milk. Eat within two hours after training. Drink water through the '
      'day, more on training days. Keep sweets and soda for now and then.',
  MealGoal.muscleBuild:
      "Eat every three to four hours and don't skip breakfast. Have protein at "
      'every meal, and a meal or snack within two hours after training. If '
      "your weight hasn't gone up after two weeks, add a snack. Sleep 7 to 9 "
      'hours.',
};

/// Monday, Wednesday, Friday and Sunday, and the days between, so a plan
/// changes from one day to the next.
const _a = {1, 3, 5, 7};
const _b = {2, 4, 6};

const mealLibrary = [
  // Weight loss
  LibraryMealPlan('Everyday Kenyan food', MealGoal.weightLoss, 1600, [
    LibraryMeal(
      MealTime.breakfast,
      'Tea without sugar, 2 boiled eggs and 1 slice of wholemeal bread',
      300,
    ),
    LibraryMeal(MealTime.morning, '1 orange or a slice of pawpaw', 70),
    LibraryMeal(
      MealTime.lunch,
      'A fist-sized piece of brown ugali, sukuma wiki and a palm-sized piece '
      'of grilled chicken',
      560,
      days: _a,
    ),
    LibraryMeal(
      MealTime.lunch,
      '1 cup of githeri with kachumbari and steamed cabbage',
      520,
      days: _b,
    ),
    LibraryMeal(MealTime.afternoon, 'A small cup of plain yoghurt', 110),
    LibraryMeal(
      MealTime.dinner,
      'Grilled tilapia, steamed vegetables and 1 small sweet potato',
      480,
      days: _a,
    ),
    LibraryMeal(
      MealTime.dinner,
      '1 cup of bean stew with managu or spinach and half a cup of brown rice',
      540,
      days: _b,
    ),
  ], words: 'ugali githeri'),
  LibraryMealPlan('Vegetarian', MealGoal.weightLoss, 1600, [
    LibraryMeal(
      MealTime.breakfast,
      'Oat porridge made with milk (half a cup of oats) and half a banana',
      320,
    ),
    LibraryMeal(MealTime.morning, 'A small handful of groundnuts', 110),
    LibraryMeal(
      MealTime.lunch,
      '1 cup of ndengu stew, half a chapati and a big salad',
      540,
      days: _a,
    ),
    LibraryMeal(
      MealTime.lunch,
      '1 cup of lentil soup, 1 slice of wholemeal bread and vegetables',
      480,
      days: _b,
    ),
    LibraryMeal(
      MealTime.afternoon,
      'Carrot and cucumber sticks with 2 spoons of hummus',
      120,
    ),
    LibraryMeal(
      MealTime.dinner,
      'Vegetable and bean stir-fry with half a cup of brown rice',
      480,
      days: _a,
    ),
    LibraryMeal(
      MealTime.dinner,
      'A 2-egg omelette with spinach and tomato, and 1 small sweet potato',
      450,
      days: _b,
    ),
  ], words: 'veggie no meat'),
  LibraryMealPlan('More active, 1,900', MealGoal.weightLoss, 1900, [
    LibraryMeal(
      MealTime.breakfast,
      '2 eggs, 2 slices of wholemeal bread and tea with milk, no sugar',
      400,
    ),
    LibraryMeal(MealTime.morning, '1 banana and a few groundnuts', 180),
    LibraryMeal(
      MealTime.lunch,
      '1 cup of brown rice, a palm-sized piece of lean beef stew and sukuma '
      'wiki',
      620,
      days: _a,
    ),
    LibraryMeal(
      MealTime.lunch,
      'A fist-sized piece of ugali, 1 cup of omena and greens',
      600,
      days: _b,
    ),
    LibraryMeal(MealTime.afternoon, 'Plain yoghurt and an apple', 180),
    LibraryMeal(
      MealTime.dinner,
      'Grilled chicken, half a cup of githeri and a salad',
      520,
      days: _a,
    ),
    LibraryMeal(
      MealTime.dinner,
      'Fish stew with 1 small arrowroot and vegetables',
      500,
      days: _b,
    ),
  ], words: 'training heavier'),

  // Body tone
  LibraryMealPlan('Balanced, 2,000', MealGoal.bodyTone, 2000, [
    LibraryMeal(
      MealTime.breakfast,
      'Oat porridge with milk, 1 banana and a spoon of peanut butter',
      450,
    ),
    LibraryMeal(MealTime.morning, '2 boiled eggs', 150),
    LibraryMeal(
      MealTime.lunch,
      'Brown ugali, grilled chicken and sukuma wiki',
      650,
      days: _a,
    ),
    LibraryMeal(
      MealTime.lunch,
      '1 cup of pilau with lean beef, and kachumbari',
      650,
      days: _b,
    ),
    LibraryMeal(
      MealTime.afternoon,
      'Plain yoghurt and a handful of groundnuts',
      230,
    ),
    LibraryMeal(
      MealTime.dinner,
      'Tilapia, 1 cup of vegetables and 1 medium sweet potato',
      520,
      days: _a,
    ),
    LibraryMeal(
      MealTime.dinner,
      '1 and a half cups of githeri with a quarter of an avocado',
      540,
      days: _b,
    ),
  ]),
  LibraryMealPlan('Vegetarian', MealGoal.bodyTone, 2000, [
    LibraryMeal(
      MealTime.breakfast,
      'A 2-egg omelette with vegetables and 2 slices of wholemeal bread',
      420,
    ),
    LibraryMeal(MealTime.morning, '1 cup of mala', 150),
    LibraryMeal(
      MealTime.lunch,
      '1 and a half cups of ndengu stew with 1 chapati',
      650,
      days: _a,
    ),
    LibraryMeal(
      MealTime.lunch,
      'Bean stew with 1 cup of brown rice and greens',
      640,
      days: _b,
    ),
    LibraryMeal(MealTime.afternoon, 'A banana and a handful of groundnuts', 230),
    LibraryMeal(
      MealTime.dinner,
      'Lentil curry with half a cup of brown rice and a salad',
      550,
      days: _a,
    ),
    LibraryMeal(
      MealTime.dinner,
      'Githeri with a quarter of an avocado and steamed cabbage',
      560,
      days: _b,
    ),
  ], words: 'veggie no meat'),
  LibraryMealPlan('On a budget', MealGoal.bodyTone, 2000, [
    LibraryMeal(
      MealTime.breakfast,
      'A big cup of millet uji with milk, and 2 boiled eggs',
      400,
    ),
    LibraryMeal(MealTime.morning, '1 banana', 100),
    LibraryMeal(
      MealTime.lunch,
      'A fist-sized piece of ugali, omena and sukuma wiki',
      650,
      days: _a,
    ),
    LibraryMeal(
      MealTime.lunch,
      '1 and a half cups of githeri with cabbage',
      600,
      days: _b,
    ),
    LibraryMeal(MealTime.afternoon, '1 medium boiled sweet potato', 200),
    LibraryMeal(
      MealTime.dinner,
      'Bean stew, half a cup of rice and greens',
      600,
      days: _a,
    ),
    LibraryMeal(
      MealTime.dinner,
      '1 cup of ndengu stew, a small piece of ugali and greens',
      600,
      days: _b,
    ),
  ], words: 'cheap low cost'),

  // Muscle building
  LibraryMealPlan('Muscle building, 2,600', MealGoal.muscleBuild, 2600, [
    LibraryMeal(
      MealTime.breakfast,
      'Oat porridge with milk, 1 banana, a spoon of peanut butter and 2 '
      'boiled eggs',
      650,
    ),
    LibraryMeal(
      MealTime.morning,
      '1 cup of mala and a handful of groundnuts',
      300,
    ),
    LibraryMeal(
      MealTime.lunch,
      '1 and a half cups of rice, beef stew and greens',
      750,
      days: _a,
    ),
    LibraryMeal(
      MealTime.lunch,
      'A large piece of ugali, grilled chicken and sukuma wiki',
      750,
      days: _b,
    ),
    LibraryMeal(
      MealTime.afternoon,
      '2 slices of wholemeal bread with 2 eggs or peanut butter',
      300,
    ),
    LibraryMeal(
      MealTime.dinner,
      'Tilapia, 1 cup of githeri and a quarter of an avocado',
      600,
      days: _a,
    ),
    LibraryMeal(
      MealTime.dinner,
      '1 and a half cups of bean stew, 1 chapati and greens',
      620,
      days: _b,
    ),
  ], words: 'bulk gain strength'),
  LibraryMealPlan('Gaining weight, 3,000', MealGoal.muscleBuild, 3000, [
    LibraryMeal(
      MealTime.breakfast,
      'Oat porridge with whole milk, 1 banana, 2 spoons of peanut butter and '
      '3 eggs',
      850,
    ),
    LibraryMeal(MealTime.morning, '1 cup of mala and 2 bananas', 400),
    LibraryMeal(
      MealTime.lunch,
      '2 cups of pilau with beef, and kachumbari',
      850,
      days: _a,
    ),
    LibraryMeal(
      MealTime.lunch,
      '2 fist-sized pieces of ugali, chicken stew and greens',
      850,
      days: _b,
    ),
    LibraryMeal(
      MealTime.afternoon,
      'A smoothie of milk, banana and oats, and a handful of groundnuts',
      400,
    ),
    LibraryMeal(
      MealTime.dinner,
      'Fish stew, 1 cup of rice and a quarter of an avocado',
      520,
      days: _a,
    ),
    LibraryMeal(
      MealTime.dinner,
      '1 and a half cups of githeri with half an avocado',
      560,
      days: _b,
    ),
  ], words: 'bulk hard gainer skinny underweight'),
  LibraryMealPlan('Vegetarian', MealGoal.muscleBuild, 2600, [
    LibraryMeal(
      MealTime.breakfast,
      'Oat porridge with milk, 1 banana, a spoon of peanut butter and 2 '
      'boiled eggs',
      650,
    ),
    LibraryMeal(
      MealTime.morning,
      '1 cup of mala and a handful of groundnuts',
      300,
    ),
    LibraryMeal(
      MealTime.lunch,
      '1 and a half cups of ndengu stew, 1 and a half chapatis and a salad',
      750,
      days: _a,
    ),
    LibraryMeal(
      MealTime.lunch,
      '1 and a half cups of bean stew with 1 and a half cups of brown rice '
      'and greens',
      750,
      days: _b,
    ),
    LibraryMeal(
      MealTime.afternoon,
      '2 slices of wholemeal bread with peanut butter',
      300,
    ),
    LibraryMeal(
      MealTime.dinner,
      'Lentil curry with 1 cup of rice and vegetables',
      600,
      days: _a,
    ),
    LibraryMeal(
      MealTime.dinner,
      'A 3-egg omelette with vegetables and 1 medium sweet potato',
      550,
      days: _b,
    ),
  ], words: 'veggie no meat bulk'),
];
