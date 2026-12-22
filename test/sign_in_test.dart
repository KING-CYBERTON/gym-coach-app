import 'package:flutter_test/flutter_test.dart';
import 'package:gym_coach/screens/sign_in_screen.dart';
import 'package:gym_coach/theme.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('the trial is offered only where it is switched on', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Future<void> show(VoidCallback? onTry) => tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: SignInScreen(onTry: onTry),
      ),
    );
    final link = find.text('Try it first with made-up clients');

    await show(null);
    expect(find.text('Privacy policy'), findsOneWidget);
    expect(link, findsNothing);

    await show(() {});
    expect(link, findsOneWidget);
  });
}
