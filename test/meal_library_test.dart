import 'package:flutter_test/flutter_test.dart';
import 'package:gym_coach/meal_library.dart';
import 'package:gym_coach/models.dart';

void main() {
  test('every goal has plans, and each day adds up to its target', () {
    for (final goal in MealGoal.values) {
      expect(mealLibrary.where((p) => p.goal == goal), isNotEmpty);
    }
    for (final plan in mealLibrary) {
      for (var day = 1; day <= 7; day++) {
        final total = plan.caloriesOn(day);
        expect(
          (total - plan.calories).abs(),
          lessThanOrEqualTo(plan.calories * 0.1),
          reason: '${plan.goal.label}: ${plan.name}, day $day has $total',
        );
        // Breakfast, a snack, lunch, a snack and dinner, once each.
        expect(
          plan.mealsOn(day).map((m) => m.time).toList(),
          MealTime.values,
          reason: '${plan.name}, day $day',
        );
      }
      expect(plan.calories, greaterThanOrEqualTo(1200), reason: plan.name);
    }
  });

  test("a plan's name is unique within its goal", () {
    final seen = {for (final p in mealLibrary) '${p.goal.name}/${p.name}'};
    expect(seen, hasLength(mealLibrary.length));
  });

  test("the goal is read from what the instructor wrote", () {
    expect(mealGoalFor('Lose 8 kg'), MealGoal.weightLoss);
    expect(mealGoalFor('Burn fat'), MealGoal.weightLoss);
    expect(mealGoalFor('Tone up'), MealGoal.bodyTone);
    expect(mealGoalFor('Get back in shape'), MealGoal.bodyTone);
    expect(mealGoalFor('Build muscle'), MealGoal.muscleBuild);
    expect(mealGoalFor('Gain weight'), MealGoal.muscleBuild);
    expect(mealGoalFor('Tone up and lose weight'), MealGoal.weightLoss);
    expect(mealGoalFor('Lose weight'), MealGoal.weightLoss);
    expect(mealGoalFor('Run a half marathon'), isNull);
    expect(mealGoalFor(''), isNull);
  });

  test('using a plan replaces the old one, with new meal ids', () {
    var n = 0;
    final food = FoodPlan(
      id: 'joy',
      calories: 1000,
      advice: 'Old',
      meals: [const Meal(id: 'x', time: MealTime.lunch, food: 'Chips')],
    );
    final plan = mealLibrary.first;
    plan.applyTo(food, () => 'm${n++}');
    expect(food.calories, plan.calories);
    expect(food.advice, plan.advice);
    expect(food.meals.map((m) => m.food), isNot(contains('Chips')));
    expect(food.meals.map((m) => m.id).toSet(), hasLength(plan.meals.length));
    // It keeps working as an ordinary food plan.
    final monday = DateTime(2026, 12, 28);
    expect(
      food.mealsOn(monday).fold(0, (sum, m) => sum + m.calories),
      plan.caloriesOn(1),
    );
    expect(FoodPlan.fromJson(food.toJson()).meals, hasLength(food.meals.length));
  });

  test('plans can be searched', () {
    expect(mealLibrary.where((p) => p.matches('veg')), hasLength(3));
    expect(mealLibrary.where((p) => p.matches('budget')), hasLength(1));
  });
}
