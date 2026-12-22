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

The login screen also opens a trial with made-up clients, kept on the device.

## Run it

Needs Flutter 3.50 or newer.

```
flutter pub get
flutter run
```

Before committing: `flutter analyze`, `flutter test`, `npm test` in
`rules_test` when `firestore.rules` changed, and `npm test` in `functions` when
the payment code changed (both need Node and Java 25).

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

## The monthly fee, by M-Pesa

A gym pays the monthly fee to the Paybill from the M-Pesa menu, outside the
app. Each gym has its own six-digit account number.

1. Safaricom reports the payment to the `paymentIn` function.
2. The function matches the account number and adds a month to that gym.
3. The instructor's app sees the new date straight away.

- A new gym starts with 30 free days.
- After the due date there are 3 more days. Then the gym locks: the instructor
  sees only the payment status, and clients see only the name of today's
  workout. The security rules enforce it. Nothing is deleted, and everything
  opens again when the payment arrives.
- Paying less than a month's fee is kept until it adds up to a month. Paying
  for several months at once works.
- A payment with a wrong account number is kept in `payments` with no gym. The
  instructor can use it by entering its M-Pesa code.
- A Till has no account numbers, so with a Till every payment needs its code
  entered. Use a Paybill if you can.
- Every 6 hours `findMissedPayments` asks Safaricom for the last 47 hours of
  payments and adds any that were never reported.
- Safaricom doesn't tell us about a reversed payment. To take one back, open it
  under `payments` in the Firebase console and add `reversed` = `true`
  (boolean). The gym loses what that payment gave it.

### Switching it on

In `functions`, with the Blaze plan active:

```
npm ci
npx firebase login
npx firebase functions:secrets:set MPESA_CONSUMER_KEY --project gym-coach-dd1c5
npx firebase functions:secrets:set MPESA_CONSUMER_SECRET --project gym-coach-dd1c5
npx firebase functions:secrets:set PAYMENT_URL_TOKEN --project gym-coach-dd1c5
npm run deploy
npm run connect -- sandbox <test Paybill from the Daraja portal> <2547XXXXXXXX>
```

The first two come from the app you create on the
[Daraja portal](https://developer.safaricom.co.ke). For `PAYMENT_URL_TOKEN`,
paste the output of
`node -e "console.log(crypto.randomBytes(32).toString('hex'))"`. The first
deploy asks for the monthly price and saves it in
`functions/.env.gym-coach-dd1c5`. Put the Paybill in that file too, as
`MPESA_SHORT_CODE`, or missed payments aren't looked for. To change the price, edit that file and
deploy again. Then publish `firestore.rules` and `storage.rules`.

**Going live:** set all three secrets again, with the live Daraja keys and a new
`PAYMENT_URL_TOKEN`, so test payments can't count as real ones. In `.env.gym-coach-dd1c5`, set
`MPESA_WHERE=production` and your own `MPESA_SHORT_CODE`. Deploy, then run
`npm run connect -- production <your Paybill> <Safaricom line on the account>`.
Looking up missed payments may first need Safaricom to allow the Pull
Transactions API for your Paybill. Safaricom accepts the live
address once: changing it later means deleting it first on the Daraja portal.

## Alerts when a plan changes

`alerts/` sends a message to a client's phone when their instructor changes
their workouts, at most once every 30 minutes. It is separate from the monthly
fee, so it can be switched on first. Reminders on workout days need none of
this: the phone keeps them itself.

With the Blaze plan active, in `alerts`:

```
npm ci
npx firebase login
npm run deploy
```

This also publishes `firestore.rules`.

## How the code is arranged

| File | What it holds |
| --- | --- |
| `lib/models.dart` | The data, one class per Firestore collection |
| `lib/store.dart` | The rules: check in, set done, undo, next plan day |
| `lib/account.dart` | Logins, roles and client codes |
| `lib/repository.dart` | Where data is saved, with the on-device trial |
| `lib/firestore_repository.dart` | The same for logged-in people, in Firestore |
| `firestore.rules` | Who can open and change what |
| `functions/` | The monthly fee: account numbers, M-Pesa payments, due dates |
| `alerts/` | The message to a client when their plan changes |
| `lib/sample_data.dart` | Made-up clients and plans for trying the app |
| `lib/screens/` | The instructor and client screens |
