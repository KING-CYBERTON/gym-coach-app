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

Each instructor pays KES 300 a month. Every instructor login has its own account
number, free days and due date, so three instructors pay three times.

They pay on the website, at <https://gymcoach.ayopa.co.ke/billing>, because
Google Play doesn't let the app sell its own use. The instructor logs in with their app
login and taps Pay with M-Pesa, and the PIN prompt comes to their phone. That is
the only way to pay for now. The code is in `billing-site/`.

1. Safaricom reports the payment to the `paymentIn` function.
2. The function matches the account number and adds a month to that gym.
3. The instructor's app sees the new date straight away.

- A new gym starts with 14 free days.
- After the due date there are 3 more days. Then the gym locks: the instructor
  sees only the payment status, and clients see only the name of today's
  workout. The security rules enforce it. Nothing is deleted, and everything
  opens again when the payment arrives.
- Paying less than a month's fee is kept until it adds up to a month. Paying
  for several months at once works.
- The Paybill, 4573835, also takes payments that have nothing to do with Gym
  Coach. Prompts carry the gym's account number, like GC-920618. Payments
  without GC- are never refused, counted or saved.
- Every hour `findMissedPayments` asks Safaricom for the last 47 hours of
  payments and adds any prompt payment whose result never reached us.
- If a payment still isn't counted, look its code up in the M-Pesa portal, then
  correct `paidUntil` and `locksAt` for that gym under `billing` in the Firebase
  console.
- Safaricom doesn't tell us about a reversed payment. To take one back, open it
  under `payments` in the Firebase console and add `reversed` = `true`
  (boolean). The gym loses what that payment gave it.

### Switching it on

With the Blaze plan active, run this in Google Cloud Shell:

```
git clone -b development https://github.com/KING-CYBERTON/gym-coach-app gym-coach-mpesa &&
bash gym-coach-mpesa/functions/setup.sh production
```

`production` takes real money on Paybill 4573835. Use the `development` branch to
test it, and `main` once that version is approved. `sandbox` instead uses pretend
money and Safaricom's test keys.

It asks for the Safaricom number on the Paybill and the three keys
(consumer key, consumer secret and passkey) from the app you create on the
[Daraja portal](https://developer.safaricom.co.ke). It then puts the payment
and account deletion functions, the website and both sets of security rules live. Test payments use
Safaricom's own Paybill, 174379.

A gym's free days start when its instructor first opens the app or the website
after this.

There is one Firebase project, so sandbox payments would also count on the gyms
people really use. Check the dates under `billing` in the Firebase console
before switching from `sandbox` to `production`.

**The first real payment:** log in at `/billing` on the website as an instructor, tap Pay with
M-Pesa and enter your PIN. The due date moves a month and the payment shows
under Past payments.

Safaricom accepts the live address once: changing it later means deleting it
first on the Daraja portal. Looking up missed payments may first need Safaricom
to allow the Pull Transactions API for the Paybill.

**Connecting gymcoach.ayopa.co.ke:** once, after the website is live at
<https://gym-coach-dd1c5.web.app>. Both addresses then open the same website.

1. In the Firebase console open Hosting and choose Add custom domain. Enter
   `gymcoach.ayopa.co.ke`, and don't make it redirect to another address.
2. Firebase shows the DNS records to add. Add exactly those where the DNS of
   ayopa.co.ke is managed, with `gymcoach` as the host or name. Remove any other
   A, AAAA or CNAME record for `gymcoach`, and leave the rest of ayopa.co.ke
   alone.
3. Go back and choose Verify. The secure certificate can take up to 24 hours.
   Keep the records for as long as the address is used.

**Changing the price:** change `price` in `functions/setup.sh` and run the same
command again.

## The landing page

<https://gymcoach.ayopa.co.ke> opens `billing-site/index.html`, the page that
tells instructors about the app. The app sends instructors to this address to
manage their subscription, so keep "Pay monthly fee" in its header.

Its price and free days are typed in, in `index.html`. Change them together
with `functions/setup.sh`. Its two "Get it on Google Play"
buttons open the store page.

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
a payment, so they must not link to the billing page or to the landing page, which links to
it.

## FitOffice, the web office for gyms

`erp-site/` is FitOffice, a website for a gym's front desk and office, sold
as its own product and paid for separately from the Gym Coach monthly fee. Its
name is set in one place: `BRAND` in `erp-site/config.js` (and the `<title>` in
`erp-site/index.html`). Members and instructors keep using the one Android
app, Gym Coach.

It uses the same Firebase project and the same records as the app. Members are
the app's clients: a member added on the website shows in the instructor's
app, and a payment recorded on either side moves the same paid-to date.

- **Front desk:** check members and staff in and out with a card tap, or by
  name. Shows who is in the gym now, and checks everyone out at closing.
- **Members:** membership status, paid-to date, plan, card and last visit.
- **Instructors and staff:** roles, phone, what they teach, their classes.
- **Classes:** the weekly timetable, with a warning when an instructor would
  teach two classes at once.
- **Cards:** give a card to a member or staff member, and block a lost one.
- **Plans and payments:** membership plans, and payments by cash, M-Pesa, card
  or bank, recorded by hand. Nothing is charged from here. A member can pay the
  gym for membership and their instructor for coaching, even when the
  instructor owns the gym: membership dates are on `memberships/{clientId}`,
  and coaching is the client's own `paidUntil`, the date the app's Fee screen
  shows.
- **Check-in:** which ways members can check in from the app. See below.
- **Reports:** visits by day and hour, average stay, money by month, and who
  runs out this week. Members, payments and visits download as CSV.

The rules are in `erp-site/logic.js`, tested with `node --test` in `erp-site`
(nothing to install). `erp-site/?demo` opens it with a made-up gym, kept in
the page. Opened from `localhost`, it uses the emulators.

**Who can open it:** a gym's own instructor login, while `erp/{gymId}` has an
`activeUntil` time in the future. Only the server writes that document, so for
now it is switched on by hand in the Firebase console: add a document with the
gym's id under `erp`, with `activeUntil` as a timestamp. A late Gym Coach fee
closes it too.

**Cards:** RFID cards at 13.56 MHz (MIFARE Classic 1K or NTAG215) with a USB
reader that types the card's number and Enter, like a keyboard. Any such
reader works with no driver. Keep one reader model, because readers differ in
how they write the number. A card's number is easy to copy, so a card only
checks people in and out; it never logs anyone in to the office.

**Checking in from the app:** each gym turns on the ways it accepts, under
Check-in. Each works on its own. The app asks `checkin/` in Firebase, which
checks the code and the gym's settings and saves the visit. It never saves the
phone's location.

| Way | Costs | Weak spot |
| --- | --- | --- |
| Printed QR code (on by default) | Nothing | A photo of it works anywhere. Make new codes to stop old prints. |
| Changing QR code on a desk screen | A screen at the desk | None worth naming: a photo stops working within 90 seconds. |
| Phone near the gym | Nothing | A phone can fake its location. |
| Code by email | Nothing | Proves the inbox, not that they are at the gym. |
| Card tap at the desk | A reader and cards | A card's number can be copied. |

Each QR code is signed with the gym's own key in `officeSettings/checkIn`, so
nobody can make one from the gym's id. Members whose membership isn't paid up
are sent to the desk. Email codes need the Firebase "Trigger Email from
Firestore" extension, with an email account to send from: `checkin/` adds
the message to `mail`, and the extension sends it.

**Putting it online:** a second Hosting site in the same project, so it gets
its own address:

```
npx firebase hosting:sites:create gym-coach-office --project gym-coach-dd1c5
npx firebase deploy --config firebase.erp.json --only hosting --project gym-coach-dd1c5
```

Publish `firestore.rules` at the same time, deploy `checkin/` (`npm ci`, then
`npm run deploy` in it), and deploy `accounts/` again so a deleted account
takes the office's records with it.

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
| `functions/` | The monthly fee: account numbers, M-Pesa payments, due dates |
| `alerts/` | The message to a client when their plan changes |
| `accounts/` | Deleting a login and its data |
| `checkin/` | Members checking in from the app, for gyms that use FitOffice |
| `billing-site/` | The website: the landing page, paying the monthly fee, the privacy policy, and deleting an account |
| `erp-site/` | The web office for gyms: front desk, members, staff, classes, cards, payments, reports |
| `lib/sample_data.dart` | Made-up clients and plans for trying the app |
| `lib/screens/` | The instructor and client screens |
