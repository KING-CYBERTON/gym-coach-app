# Gym Coach

A phone app for a gym instructor running 7 to 10 clients at different levels at
the same time. The instructor sees everyone's current exercise and reps on one
live board. Each client sees only their own workout.

## What works now

- **Clients:** goal, start date and injuries. The app works out their week or month.
- **Exercises:** add each one once, with a note and a video link.
- **Plans:** sets, reps, weight and rest for each stage, adjustable per client.
- **Live board:** mark sets done, undo, switch exercise, change today's numbers.
- **Client's workout:** one exercise at a time, a rest timer, and "Set done".

There are no logins yet. The first screen lets you open the app as the
instructor or as any sample client, and data stays on the device.

## Run it

Needs Flutter 3.50 or newer.

```
flutter pub get
flutter run
```

Before committing: `flutter analyze` and `flutter test`.

## How the code is arranged

| File | What it holds |
| --- | --- |
| `lib/models.dart` | The data, one class per Firestore collection |
| `lib/store.dart` | The rules: check in, set done, undo, next plan day |
| `lib/repository.dart` | Where data is saved. A Firebase version replaces `LocalRepository` |
| `lib/sample_data.dart` | Made-up clients and plans for trying the app |
| `lib/screens/` | The instructor and client screens |

Next: Firebase logins and data, so the instructor and clients can use separate
phones.
