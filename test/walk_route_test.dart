import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gym_coach/models.dart';
import 'package:gym_coach/repository.dart';
import 'package:gym_coach/sample_data.dart';
import 'package:gym_coach/screens/client_today_screen.dart';
import 'package:gym_coach/step_counter.dart';
import 'package:gym_coach/store.dart';
import 'package:gym_coach/theme.dart';
import 'package:gym_coach/walk_route.dart';
import 'package:gym_coach/widgets/route_map.dart';
import 'package:material_ui/material_ui.dart';

/// A phone's location, driven by the test.
class FakeLocation implements LocationSource {
  FakeLocation([this.answer = LocationAccess.allowed]);

  LocationAccess answer;
  int asked = 0;
  final _fixes = StreamController<Fix>.broadcast();

  bool get listening => _fixes.hasListener;
  void at(Fix fix) => _fixes.add(fix);
  void fail(Object e) => _fixes.addError(e);

  @override
  bool available = true;

  @override
  Future<LocationAccess> access({bool ask = false}) async {
    if (ask) asked++;
    return answer;
  }

  @override
  Stream<Fix> fixes() => _fixes.stream;
}

class MemoryRoutes implements RouteKeeper {
  final Map<String, Map<String, dynamic>> saved = {};

  @override
  Future<List<WalkRoute>> load(String clientId) async => [
    for (final j in saved.values) WalkRoute.fromJson(j),
  ];
  @override
  Future<void> save(String clientId, WalkRoute r) async =>
      saved[r.id] = r.toJson();
  @override
  Future<void> delete(String clientId, WalkRoute r) async => saved.remove(r.id);
  @override
  Future<void> forget(String clientId) async => saved.clear();
}

class NoSteps implements StepSource {
  @override
  Future<bool> available() async => false;
  @override
  Future<bool> allowed({bool ask = false}) async => false;
  @override
  Stream<int> totals() => const Stream.empty();
}

final start = DateTime(2026, 12, 22, 18);

/// [north] steps of about 11 metres from a park in Nairobi, 8 seconds apart.
Fix fix(int north, {double accuracy = 6, int? seconds}) => (
  lat: -1.2630 + north * 0.0001,
  lon: 36.8140,
  accuracy: accuracy,
  at: start.add(Duration(seconds: seconds ?? north * 8)),
);

WalkRoute newRoute([String id = 'w']) =>
    WalkRoute(workoutId: id, itemId: 'i', name: 'Walking', startedAt: start);

void main() {
  late Store store;
  late FakeLocation phone;
  late MemoryRoutes keeper;

  Future<void> addWalk() async {
    store.saveExercise(
      Exercise(id: 'walk', name: 'Walking', timed: true, countsSteps: true),
    );
    final samuel = store.client('samuel')!;
    store
        .nextDay(samuel)!
        .items
        .insert(
          0,
          PlanItem(
            id: 'walk1',
            exerciseId: 'walk',
            target: const Target(sets: 1, reps: 600, rest: 0, steps: 2000),
          ),
        );
    store.savePlan(store.plan(samuel.planId)!);
    store.checkIn(samuel);
  }

  Workout workout() => store.todaysWorkout('samuel')!;

  setUp(() {
    store = Store(MemoryRepository(sampleData(start)), now: () => start);
    phone = FakeLocation();
    keeper = MemoryRoutes();
  });

  group('a route', () {
    test('measures the walk and survives being saved', () {
      final r = newRoute();
      for (var i = 0; i <= 90; i++) {
        r.add(fix(i));
      }
      expect(r.metres, closeTo(1001, 2));
      expect(describeRoute(r), '1.00 km · 12 min');
      final again = WalkRoute.fromJson(r.toJson());
      expect(again.metres, r.metres);
      expect(again.time, r.time);
    });

    test('leaves out rough places and standing still', () {
      final r = newRoute()..add(fix(0));
      expect(r.add(fix(1, accuracy: 80)), isFalse);
      expect(r.add(fix(0, seconds: 30)), isFalse);
      expect(r.isEmpty, isTrue);
      expect(r.add(fix(2)), isTrue);
      expect(r.isEmpty, isFalse);
    });

    test('draws no line to a place nobody could have reached', () {
      final r = newRoute()
        ..add(fix(0))
        ..add(fix(1))
        ..add(fix(500, seconds: 10))
        ..add(fix(2, seconds: 16))
        ..add(fix(3, seconds: 24));
      expect(r.lines, hasLength(2));
      expect(r.metres, closeTo(22, 1));
    });

    test('is kept in a file, apart from other clients', () async {
      final dir = await Directory.systemTemp.createTemp('routes');
      addTearDown(() => dir.delete(recursive: true));
      final files = RouteFiles(folder: () async => dir);
      final r = newRoute()
        ..add(fix(0))
        ..add(fix(1));
      await files.save('amy', r);
      await files.save('amy', newRoute('other')..parts.addAll(r.parts));
      await File('${dir.path}/routes/amy/bad.json').writeAsString('{');
      expect(await files.load('amy'), hasLength(2));
      expect(await files.load('ben'), isEmpty);
      await files.delete('amy', r);
      expect((await files.load('amy')).single.workoutId, 'other');
      await files.forget('amy');
      expect(await files.load('amy'), isEmpty);
    });
  });

  group('recording', () {
    late RouteTracker tracker;

    Future<void> track({Duration longest = const Duration(hours: 4)}) async {
      await pumpEventQueue();
      await addWalk();
      tracker = RouteTracker(
        store,
        'samuel',
        source: phone,
        keeper: keeper,
        saveEvery: const Duration(milliseconds: 5),
        longest: longest,
      );
      await pumpEventQueue();
    }

    Future<void> walk(int from, int to) async {
      for (var i = from; i <= to; i++) {
        phone.at(fix(i));
      }
      await pumpEventQueue();
    }

    test(
      'starts only when the client asks, and never reaches the gym',
      () async {
        await track();
        addTearDown(tracker.dispose);
        expect(tracker.state, RouteState.off);
        expect(phone.asked, 0);
        expect(phone.listening, isFalse);
        await tracker.start();
        expect(tracker.state, RouteState.recording);
        await walk(0, 5);
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(keeper.saved, hasLength(1));
        expect(workout().toJson().toString(), isNot(contains('36.8')));
      },
    );

    test('ends with the exercise, and keeps the last part', () async {
      await track();
      addTearDown(tracker.dispose);
      await tracker.start();
      await walk(0, 5);
      store.setDone(workout());
      await pumpEventQueue();
      expect(tracker.state, RouteState.notNeeded);
      expect(phone.listening, isFalse);
      expect(tracker.routes.single.metres, closeTo(55.6, 1));
      expect(keeper.saved, hasLength(1));
    });

    test('goes on after a stop without joining the gap', () async {
      await track();
      addTearDown(tracker.dispose);
      await tracker.start();
      await walk(0, 3);
      tracker.stop();
      expect(phone.listening, isFalse);
      await tracker.start();
      await walk(10, 13);
      expect(tracker.routes.single.lines, hasLength(2));
      expect(tracker.routes.single.metres, closeTo(66.7, 1));
    });

    test('is still there when the app opens again', () async {
      await track();
      await tracker.start();
      await walk(0, 3);
      tracker.dispose();
      await pumpEventQueue();
      expect(phone.listening, isFalse);
      tracker = RouteTracker(store, 'samuel', source: phone, keeper: keeper);
      addTearDown(tracker.dispose);
      await pumpEventQueue();
      expect(tracker.state, RouteState.off, reason: 'the client must ask');
      expect(tracker.route(workout().id, 'walk1')!.isEmpty, isFalse);
    });

    test('says what is in the way', () async {
      await track();
      addTearDown(tracker.dispose);
      for (final (answer, state) in [
        (LocationAccess.notAllowed, RouteState.refused),
        (LocationAccess.roughOnly, RouteState.roughOnly),
        (LocationAccess.off, RouteState.locationOff),
      ]) {
        phone.answer = answer;
        await tracker.start();
        expect(tracker.state, state);
        expect(phone.listening, isFalse);
      }
      phone.answer = LocationAccess.allowed;
      await tracker.start();
      phone.fail(StateError('gone'));
      await pumpEventQueue();
      expect(tracker.state, RouteState.failed);
      expect(phone.listening, isFalse);
    });

    test('stops by itself when forgotten', () async {
      await track(longest: const Duration(milliseconds: 5));
      addTearDown(tracker.dispose);
      await tracker.start();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(tracker.state, RouteState.off);
      expect(phone.listening, isFalse);
    });

    test('a deleted route stays deleted, even while recording', () async {
      await track();
      addTearDown(tracker.dispose);
      await tracker.start();
      await walk(0, 5);
      await tracker.delete(tracker.routes.single);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(phone.listening, isFalse);
      expect(tracker.routes, isEmpty);
      expect(keeper.saved, isEmpty);
    });
  });

  testWidgets('the client maps a walk, then finds it again', (tester) async {
    store = Store(MemoryRepository(sampleData(start)), now: () => start);
    await tester.pump();
    await addWalk();
    tester.view.physicalSize = const Size(390, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: StoreScope(
          store: store,
          child: ClientShell(
            clientId: 'samuel',
            steps: NoSteps(),
            location: phone,
            routes: keeper,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('use your location'), findsOneWidget);
    await tester.tap(find.text('Map my walk'));
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('Finding where you are'), findsOneWidget);
    for (var i = 0; i <= 20; i++) {
      phone.at(fix(i));
      await tester.pump();
    }
    await tester.pump();
    expect(find.byType(RouteMap), findsOneWidget);
    expect(find.text('223 m · 2 min'), findsOneWidget);
    expect(find.text('© OpenStreetMap contributors'), findsOneWidget);
    await tester.tap(find.text('Stop mapping'));
    await tester.pump();
    expect(find.text('Go on mapping'), findsOneWidget);

    store.finish(workout());
    await tester.pump();
    await tester.pump();
    expect(find.text('Where you walked: Walking'), findsOneWidget);
    await tester.tap(find.text('My walks'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tue 22 December'));
    await tester.pumpAndSettle();
    expect(find.text('Tue 22 December · 223 m · 2 min'), findsOneWidget);
    await tester.tap(find.byTooltip('Delete this route'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(find.text('No mapped walks'), findsOneWidget);
    expect(keeper.saved, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });
}
