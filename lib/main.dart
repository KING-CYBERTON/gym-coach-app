import 'package:material_ui/material_ui.dart';

import 'repository.dart';
import 'screens/start_screen.dart';
import 'store.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = Store(LocalRepository());
  await store.load();
  runApp(GymCoachApp(store: store));
}

class GymCoachApp extends StatelessWidget {
  const GymCoachApp({super.key, required this.store});

  final Store store;

  @override
  Widget build(BuildContext context) => StoreScope(
    store: store,
    child: MaterialApp(
      title: 'Gym Coach',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: const StartScreen(),
    ),
  );
}
