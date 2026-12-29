import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gym_coach/repository.dart';
import 'package:gym_coach/sample_data.dart';
import 'package:gym_coach/store.dart';
import 'package:gym_coach/watch_link.dart';

void main() {
  var now = DateTime(2026, 12, 22, 18);
  late Store store;
  late List<Map<String, Object?>> sent;
  late WatchLink link;

  setUp(() async {
    now = DateTime(2026, 12, 22, 18);
    store = Store(MemoryRepository(sampleData(now)), now: () => now);
    await pumpEventQueue();
    sent = [];
    link = WatchLink(
      store,
      'samuel',
      enabled: true,
      send: (json) async =>
          sent.add(Map<String, Object?>.from(jsonDecode(json) as Map)),
    );
  });

  tearDown(() => link.dispose());

  Map<String, Object?> last() => sent.last;

  test('before the workout the watch offers to start it', () {
    expect(last()['kind'], 'ready');
    expect(last()['title'], isNotEmpty);
    expect(last()['sentAt'], isA<int>());
  });

  test('the watch starts the workout and marks sets', () {
    link.receive({'action': 'start'});
    expect(store.todaysWorkout('samuel'), isNotNull);
    expect(last()['kind'], 'training');
    expect(last()['setsDone'], 0);
    expect(last()['detail'], startsWith('Set 1 of '));
    expect(last()['restUntil'], isNull);

    link.receive({
      'action': 'setDone',
      'workoutId': last()['workoutId'],
      'setsDone': 0,
    });
    final w = store.todaysWorkout('samuel')!;
    expect(w.setsDone, 1);
    expect(
      last()['restUntil'],
      now.add(const Duration(seconds: 45)).millisecondsSinceEpoch,
    );
    expect(last()['detail'], startsWith('Set 2 of '));
  });

  test('a double tap marks one set, not two', () {
    link.receive({'action': 'start'});
    final id = last()['workoutId'];
    link.receive({'action': 'setDone', 'workoutId': id, 'setsDone': 0});
    final count = sent.length;
    link.receive({'action': 'setDone', 'workoutId': id, 'setsDone': 0});
    expect(store.todaysWorkout('samuel')!.setsDone, 1);
    // The watch still hears back, so it stops waiting.
    expect(sent.length, count + 1);
    expect(last()['setsDone'], 1);
  });

  test('ending the rest early from the watch', () {
    link.receive({'action': 'start'});
    final id = last()['workoutId'];
    link.receive({'action': 'setDone', 'workoutId': id, 'setsDone': 0});
    expect(store.todaysWorkout('samuel')!.restUntil, isNotNull);
    link.receive({'action': 'endRest', 'workoutId': id});
    expect(store.todaysWorkout('samuel')!.restUntil, isNull);
    expect(last()['restUntil'], isNull);
  });

  test('a tap on the phone reaches the watch', () {
    store.checkIn(store.client('samuel')!);
    expect(last()['kind'], 'training');
    store.setDone(store.todaysWorkout('samuel')!);
    expect(last()['setsDone'], 1);
  });

  test('the watch sees the end of the workout', () {
    link.receive({'action': 'start'});
    while (last()['kind'] == 'training') {
      link.receive({
        'action': 'setDone',
        'workoutId': last()['workoutId'],
        'setsDone': last()['setsDone'],
      });
    }
    expect(last()['kind'], 'finished');
    expect(store.todaysWorkout('samuel')!.finished, isTrue);
    expect(last()['detail'], endsWith('sets'));
  });

  test('other clients and unknown taps change nothing', () {
    final faith = store.todaysWorkout('faith')?.setsDone;
    link.receive({'action': 'start'});
    expect(store.todaysWorkout('faith')?.setsDone, faith);
    link.receive({'action': 'dance'});
    link.receive({'action': 'setDone', 'workoutId': 'other', 'setsDone': 0});
    expect(store.todaysWorkout('samuel')!.setsDone, 0);
  });

  test('a client who is not on the list sees a note', () {
    final s = watchStateFor(store, 'nobody');
    expect(s['kind'], 'none');
  });
}
