import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_coach/app.dart';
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
    expect(find.text('Resting 1:30, then set 2 of 3'), findsOneWidget);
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
    await tester.enterText(find.byType(TextFormField).first, 'Burpees');
    await tester.tap(find.widgetWithText(FilledButton, 'Add exercise'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('More: Reps'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    final item = store.plan('starter')!.days.first.items.last;
    expect(store.exercise(item.exerciseId)!.name, 'Burpees');
    expect(item.target.reps, 11);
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
    expect(tester.takeException(), isNull);
  });
}
