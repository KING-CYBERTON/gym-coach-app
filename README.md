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

- **Food:** a daily calorie target, meals by day of the week, and advice for each
  client. The client sees that day's menu.
- **Logins:** the instructor signs up and gives each client a code. The client
  signs up with it and sees only their own plan. Sets marked on one phone show
  on the other.

In development versions the login screen also opens a trial with made-up
clients, kept on the device.

## Branches

- `development` is where new work goes and where it is tested. Every pull
  request goes here first.
- `main` is production: what goes to Google Play. It changes only by a pull
  request from `development`, once the work there is approved.

Each push to either one puts a new Android version on the Releases page, under
`test-development` or `test-main`.

## Run it

Needs Flutter 3.50 or newer.

```
flutter pub get
flutter run --dart-define=TRIAL=true
```

Before committing: `flutter analyze`, `flutter test`, and `npm test` in
`rules_test` when `firestore.rules` changed (needs Node and Java 25).

## Firebase

The app uses the `gym-coach-dd1c5` project. In the Firebase console it needs:

1. **Authentication:** Email/Password switched on.
2. **Firestore:** a database, with the contents of `firestore.rules` published
   under Rules. Publish them again whenever that file changes.

The values in `lib/firebase_options.dart` are not secret. Passwords, service
account keys and M-Pesa keys are, and must never be committed.

To work without touching real data, run
`firebase emulators:start --only auth,firestore` and
`flutter run --dart-define=EMULATOR=localhost`.

## Deleting an account

`accounts/` deletes a login and its data, from the app's account menu or from
`billing-site/delete.html`. An instructor's login takes the whole gym with it.
The privacy policy is `billing-site/privacy.html`; change it whenever the app
keeps something new. With the Blaze plan active, in `accounts`:

```
npm ci
npx firebase login
npm run deploy
```

Google Play lets the app link to those two pages only while they don't lead to
a payment, so they must not link to a billing page.

## Google Play

Builds of `main` also make an unsigned bundle, `gym-coach-play-unsigned.aab`, on the
Releases page. To sign the newest one from main, run `bash play/sign.sh` in
Google Cloud Shell as the owner of the Firebase project. The upload key and its
password live only in that project's Secret Manager, as `play-upload-key`.

## How the code is arranged

| File | What it holds |
| --- | --- |
| `lib/models.dart` | The data, one class per Firestore collection |
| `lib/store.dart` | The rules: check in, set done, undo, next plan day |
| `lib/account.dart` | Logins, roles and client codes |
| `lib/repository.dart` | Where data is saved, with the on-device trial |
| `lib/firestore_repository.dart` | The same for logged-in people, in Firestore |
| `firestore.rules` | Who can open and change what |
| `accounts/` | Deleting a login and its data |
| `billing-site/` | The website: privacy policy, and deleting an account |
| `lib/sample_data.dart` | Made-up clients and plans for trying the app |
| `lib/screens/` | The instructor and client screens |
