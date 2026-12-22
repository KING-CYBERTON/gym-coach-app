import 'package:flutter_test/flutter_test.dart';
import 'package:gym_coach/repository.dart';
import 'package:gym_coach/account.dart';
import 'package:gym_coach/sample_data.dart';
import 'package:gym_coach/screens/clients_screen.dart';
import 'package:gym_coach/screens/delete_account_screen.dart';
import 'package:gym_coach/store.dart';
import 'package:gym_coach/theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('a page about a client who deleted their account says so', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final store = Store(await LocalRepository.open(sampleData(DateTime.now())));
    addTearDown(store.dispose);
    await tester.pump();
    final client = store.clients.first;
    await tester.pumpWidget(
      StoreScope(
        store: store,
        child: MaterialApp(
          theme: buildTheme(),
          home: ClientScreen(clientId: client.id),
        ),
      ),
    );
    expect(find.text(client.name), findsWidgets);
    store.deleteClient(client);
    await tester.pump();
    expect(find.text('This client was deleted'), findsOneWidget);
  });

  test('an instructor is told that the whole gym goes', () {
    expect(
      whatGoes(const Profile(gymId: 'g')).join(),
      contains('Your whole gym goes with it'),
    );
    expect(
      whatGoes(const Profile(gymId: 'g', clientId: 'c')).join(),
      isNot(contains('gym')),
    );
  });
}
