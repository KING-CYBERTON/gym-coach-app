import 'package:flutter_test/flutter_test.dart';
import 'package:gym_coach/screens/sign_in_screen.dart';
import 'package:gym_coach/theme.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('the trial is offered only where it is switched on', (
    tester,
  ) async {
    Future<void> show(VoidCallback? onTry) => tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: SignInScreen(onTry: onTry),
      ),
    );
    final link = find.text('Try it first with made-up clients');

    await show(null);
    await tester.scrollUntilVisible(find.text('Privacy policy'), 100);
    expect(link, findsNothing);

    await show(() {});
    expect(link, findsOneWidget);
  });
}
