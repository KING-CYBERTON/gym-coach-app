import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_coach/app.dart';
import 'package:gym_coach/exercise_library.dart';
import 'package:gym_coach/store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Store store;

  // Layout checks need the app's real fonts; the test font is far wider.
  setUpAll(() async {
    for (final (family, files) in [
      ('Barlow', ['Regular', 'Medium', 'SemiBold', 'Bold']),
      ('BarlowCondensed', ['SemiBold', 'Bold']),
    ]) {
      final loader = FontLoader(family);
      for (final f in files) {
        loader.addFont(rootBundle.load('assets/fonts/$family-$f.ttf'));
      }
      await loader.load();
    }
  });

  Future<void> open(WidgetTester tester, {double textScale = 1}) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    // The exercise figures loop for ever, which pumpAndSettle would wait for.
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const GymCoachApp(account: null));
    await tester.pumpAndSettle();
    store = StoreScope.of(tester.element(find.text('Gym Coach')));
  }

  testWidgets("a client's set shows on the instructor's board", (tester) async {
    await open(tester);
    await tester.tap(find.text('Brian Otieno'));
    await tester.pumpAndSettle();
    expect(find.text('Goblet squat'), findsWidgets);
    expect(find.text('Set 1 of 3 · 4 kg'), findsOneWidget);
    await tester.tap(find.text('Set done'));
    await tester.pump();
    expect(find.text('Set 2 of 3 · 4 kg'), findsOneWidget);
    expect(find.text('Faith Wanjiru'), findsNothing);
    await tester.pageBack();
    await tester.pump(const Duration(seconds: 1));

    await tester.tap(find.text('Open as the instructor'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(
      find.textContaining(RegExp(r'^Resting 1:\d\d, then set 2 of 3$')),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a set marked on the board can be undone', (tester) async {
    await open(tester);
    await tester.tap(find.text('Open as the instructor'));
    await tester.pumpAndSettle();
    int done() => store.todaysWorkout('faith')!.items[1].done;
    await tester.tap(find.byTooltip('Set done for Faith Wanjiru'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(done(), 3);
    await tester.tap(find.text('Undo'));
    await tester.pump();
    expect(done(), 2);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a new exercise can be added to a plan', (tester) async {
    await open(tester);
    await tester.tap(find.text('Open as the instructor'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Plans'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('First week'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Add an exercise'),
      100,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.text('Add an exercise'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add a new exercise'));
    await tester.pumpAndSettle();
    // What was typed carries over to the library, and on to the form.
    await tester.tap(find.text('Add "zzz" as custom'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Tyre flip');
    await tester.tap(find.widgetWithText(FilledButton, 'Add exercise'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('More: Reps'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    final item = store.plan('starter')!.days.first.items.last;
    expect(store.exercise(item.exerciseId)!.name, 'Tyre flip');
    expect(item.target.reps, 11);
    expect(store.exercise(item.exerciseId)!.move, isNull);
  });

  testWidgets('an exercise can be picked from the library', (tester) async {
    await open(tester);
    await tester.tap(find.text('Open as the instructor'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Exercises'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'side pl');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Side plank'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Add exercise'));
    await tester.pumpAndSettle();
    final e = store.exercises.singleWhere((e) => e.name == 'Side plank');
    expect(e.move, Move.sidePlank);
    expect(e.timed, isTrue);

    // Picking it again opens the one already there.
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'side pl');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Already in your list'));
    await tester.pumpAndSettle();
    expect(find.text('Edit exercise'), findsOneWidget);
  });

  testWidgets('a new client starts on the plan for their stage', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.text('Open as the instructor'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clients'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add client'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Wambui');
    await tester.tap(find.widgetWithText(FilledButton, 'Add client'));
    await tester.pumpAndSettle();
    expect(find.text('First week · Week 1'), findsOneWidget);
  });

  testWidgets('a meal the instructor adds shows on the menu', (tester) async {
    await open(tester);
    await tester.tap(find.text('Open as the instructor'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clients'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Joy Akinyi'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('No food plan yet'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Calories a day'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '1000');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.textContaining('very low for most adults'), findsOneWidget);
    await tester.tap(find.text('Add a meal'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Uji');
    await tester.tap(find.widgetWithText(FilledButton, 'Add meal'));
    await tester.pumpAndSettle();
    for (var i = 0; i < 3; i++) {
      await tester.pageBack();
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('Joy Akinyi'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Food'));
    await tester.pumpAndSettle();
    expect(find.text('1,000'), findsOneWidget);
    expect(find.text('Uji'), findsOneWidget);
  });

  testWidgets('a client sees their whole plan and ticks a day done later', (
    tester,
  ) async {
    await open(tester);
    await tester.ensureVisible(find.text('Kevin Mwangi'));
    await tester.tap(find.text('Kevin Mwangi'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Full plan'));
    await tester.pumpAndSettle();
    expect(find.text('Build the base'), findsOneWidget);
    expect(find.text('Day A'), findsOneWidget);
    expect(find.text('Day B'), findsOneWidget);
    expect(find.text('Started today'), findsOneWidget);
    expect(find.text('I did this one today'), findsNothing);

    await tester.ensureVisible(find.text('Mark the rest done'));
    await tester.tap(find.text('Mark the rest done'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mark done'));
    await tester.pumpAndSettle();
    expect(find.text('Done today'), findsOneWidget);
    expect(store.todaysWorkout('kevin')!.finished, isTrue);

    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Workout'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Done for today'), findsOneWidget);
  });

  testWidgets('a meal plan from the library becomes the client\'s', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.text('Open as the instructor'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clients'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Joy Akinyi'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('No food plan yet'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start from a meal plan'));
    await tester.pumpAndSettle();
    // Joy wants to tone up, so that is what shows first.
    expect(find.text('Body tone'), findsWidgets);
    expect(find.text('Muscle building'), findsOneWidget); // Only the chip.
    await tester.tap(find.text('On a budget'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Use for Joy Akinyi'));
    await tester.pumpAndSettle();
    expect(find.text('Food for Joy Akinyi'), findsOneWidget);
    expect(find.text('2,000'), findsOneWidget);
    expect(
      find.text('A big cup of millet uji with milk, and 2 boiled eggs'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('meal plans can be browsed from the Plans tab', (tester) async {
    await open(tester);
    await tester.tap(find.text('Open as the instructor'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Plans'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Meal plans'));
    await tester.pumpAndSettle();
    // No client yet, so every goal shows. Then only one goal's plans.
    expect(find.text('Weight loss'), findsNWidgets(2)); // Chip and heading.
    await tester.tap(find.widgetWithText(ChoiceChip, 'Body tone'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('On a budget'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Use for a client'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Joy Akinyi'));
    await tester.pumpAndSettle();
    expect(find.text('Food for Joy Akinyi'), findsOneWidget);
    expect(store.foodPlan('joy')!.calories, 2000);

    // Giving Joy another one asks first, and Cancel keeps the old one.
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Weight loss'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.chevron_right).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Use for a client'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Joy Akinyi'));
    await tester.pumpAndSettle();
    expect(find.text("Replace Joy Akinyi's food plan?"), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(store.foodPlan('joy')!.calories, 2000);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the main screens fit with large text', (tester) async {
    await open(tester, textScale: 1.6);
    await tester.tap(find.text('Open as the instructor'));
    await tester.pumpAndSettle();
    for (final tab in ['Clients', 'Plans', 'Exercises', 'Live']) {
      await tester.tap(find.text(tab).last);
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('Faith Wanjiru'));
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.text('Finish workout early'))).pop();
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Brian Otieno'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Brian Otieno'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Food'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
