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
- **Steps:** an exercise can count steps, like walking. The instructor sets a
  step target in the plan, and the client's phone counts their steps toward it
  with its own step counter while that exercise is under way. The steps are
  saved with the workout and show on the instructor's board.

- **Food:** a daily calorie target, meals by day of the week, and advice for each
  client. The client sees that day's menu.
- **My why:** a client records why they train, in words, a voice note or a
  selfie video. It stays on their phone, and plays when they start a workout,
  oldest first, so new ones layer on the old. The app asks for a new one at
  milestones (the first workout, 5, 10, 25, 50, 75, then every 50). A client
  can back one up online, one at a time, and delete that copy at any time.
- **Meal plans:** nine ready-made food plans for weight loss, body tone and
  muscle building, with Kenyan food, in `lib/meal_library.dart`. The
  instructor browses them under Meal plans in the Plans tab and gives one to a
  client, or starts from the client's own food plan, and changes it from there.
  They are general plans, not medical advice. Their calories are rounded
  estimates from USDA FoodData Central, which is in the public domain.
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
the payment code changed (both need Node and Java 25). `alerts`, `accounts` and
`mcp` have the same `npm test`.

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

## The monthly fee

Each instructor pays KES 300 a month. Every instructor login has its own account
number, free days and due date, so three instructors pay three times.

They pay on the website, at <https://gymcoach.ayopa.co.ke/billing>, because
Google Play doesn't let the app sell its own use. The instructor logs in with their app
login and taps Pay with M-Pesa, and the PIN prompt comes to their phone. In Kenya that is
the only way to pay. Elsewhere it is by card, as described below. The code is in `billing-site/`.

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

### Which way to pay, by region

The billing page picks one from where the visitor is. Everyone pays the same
KES 300, and a card's bank converts it.

| Where | Page |
|---|---|
| Kenya | M-Pesa PIN prompt |
| The rest of Africa | Paystack, by card |
| Everywhere else | Stripe, by card |

- Tanzania gets the Paystack page for now. M-Pesa there is run by Vodacom, and
  Safaricom can't send a prompt to its numbers. It needs a separate agreement
  with Vodacom Tanzania and its own code.
- While Stripe is off, its visitors get Paystack, and the other way round.
- Firebase Hosting finds the country from the internet address and serves
  `region.json` from `billing-site/regions/ALL_{country}`. `billing-site/region.js`
  turns it into a page. To see another country's page, set a cookie on the site
  called `firebase-country-override`, for example to `ng`.
- It is only a first choice. A link on the page offers the other way, and
  `/billing#mpesa`, `#paystack` or `#stripe` opens one directly if it is on.
- The app doesn't choose or sell anything, because of Google Play's rules. It
  names the website, and the website does the rest.
- Card payments get codes like PS7K2M9QXW4B. The same code is Paystack's
  reference and Stripe's `client_reference_id`.

**Switching cards on:** M-Pesa must be live first. In the folder it was set up
from, run `git pull && bash cards.sh`. It asks for each secret key and then puts
everything live. In production, test keys count as off, so pretend money never
opens a gym.

- **Paystack:** a Kenyan business account with international payments turned on.
  In its dashboard set the webhook URL to
  `https://africa-south1-gym-coach-dd1c5.cloudfunctions.net/cardIn/paystack`.
- **Stripe:** it doesn't open accounts for businesses in Kenya, so this needs a
  company in a country it serves. Add a webhook for
  `checkout.session.completed` and `checkout.session.async_payment_succeeded` to
  `https://africa-south1-gym-coach-dd1c5.cloudfunctions.net/cardIn/stripe`.

The webhooks only make it quicker. A payment is also checked when the instructor
comes back to the page, and every hour by `findMissedCards`.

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

## Add-ons: the Claude assistant

An add-on is something a gym pays for on top of the monthly fee. The first is
the Claude assistant: instructors using their gym from Claude. It stays hidden
until it is paid for, and off until the instructor switches it on.

- **For sale or not:** `ASSISTANT_KES` in `functions/setup.sh` is its monthly
  price. While it is 0, the billing website doesn't offer it, a prompt for it
  is refused, and money sent for it counts towards the monthly fee.
- **Paying:** on the billing website, under Claude assistant. The prompt carries
  the gym's account number with -AI at the end, like GC-920618-AI. Paybill
  payments typed that way count for it too. Part payments wait as credit, and
  reversed payments are taken back, as for the fee.
- **Where it is kept:** `modules/{gymId}`: `assistantPaidUntil` and
  `assistantCreditCents`, written only by the payment functions, and
  `assistantOn`, which the instructor switches. The rules allow switching it
  on only while it is paid for.
- **In the app:** the account menu shows Claude assistant only while it is
  paid for. It has the switch and says how to connect Claude. The app names
  the website for paying but never links to it.
- **Gating the assistant itself:** `assistantOpen(modules, billing)` in
  `functions/billing.js` is true only when it is paid for, switched on and the
  gym isn't locked. `checkOpen` in `mcp/gym.js` holds the same rule for the
  assistant's sign-in and every request to it. Change them together.
- **Opening it for a gym without a payment,** such as your own: in the Firebase
  console, under `modules`, add a document with the gym's id. Give it
  `assistantPaidUntil` (timestamp), `assistantCreditCents` = 0 (number) and
  `assistantOn` = true (boolean).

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

## My why: recordings about why a client trains

`lib/motivations.dart` keeps them in the app's private folder,
`motivations/{uid}/` under the phone's app support folder, with an
`index.json` beside them. Android's online backup leaves that folder out
(`android/app/src/main/res/xml/`), so they stay on the phone until the client
backs one up.

A backup goes to Storage at `users/{uid}/motivations/{id}/`, only when the
client asks for that recording. `storage.rules` opens it to that login only,
not the instructor. Publish the storage rules again after this change.
Deleting the account deletes the folder (`accounts/`) and the copies on the
phone.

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

**Who can open it:** a gym's own instructor login, while `officePaidUntil` in
`modules/{gymId}` is in the future: FitOffice is an add-on, kept like the
Claude assistant. Only the server writes it, and the payment functions don't
sell FitOffice yet, so for now it is switched on by hand in the Firebase
console: in `modules`, the gym's document, add `officePaidUntil` as a
timestamp. Selling it by M-Pesa, like the assistant, means adding it to the
payment functions. A late Gym Coach fee closes it too.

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

## Using a gym from Claude

`mcp/` is an MCP server, which lets Claude and other assistants work with one
instructor's gym: see who is training, look up clients and past workouts, and
write plans, food plans and exercises. Its address is
`https://gymcoach.ayopa.co.ke/mcp`.

- An instructor adds that address as a custom connector in Claude's settings and
  logs in on `billing-site/connect.html`, where they also choose whether it may
  make changes. The same page lists the connections and ends them.
- Only instructors can connect, and only to their own gym. The gym must have paid
  for the Claude assistant and switched it on. A locked gym is closed here too. Nothing can be deleted this way.
- Only Claude, ChatGPT and programs on the instructor's own computer can
  connect. The list is in `mcp/oauth.js`.
- A connection ends after 90 days without use, and within an hour of a new
  password. It is kept under `agentConnections` in Firestore.
- The server's code doesn't go through `firestore.rules`. `mcp/gym.js` opens only
  the gym of the connection, and follows the rules of `lib/store.dart`. Change
  them together, also when `lib/models.dart` changes.

With the Blaze plan active, from the top folder:

```
npm ci --prefix accounts
npm ci --prefix mcp
cd mcp
npx firebase login --no-localhost
npm run deploy
```

This also publishes the website, and account deletion, which now ends the
connections too. It runs in Belgium, because a Firebase website can't pass
requests on to Johannesburg.

## Google Play

Builds of `main` also make an unsigned bundle, `gym-coach-play-unsigned.aab`, on the
Releases page. To sign the newest one from main, run `bash play/sign.sh` in
Google Cloud Shell as the owner of the Firebase project. The upload key and its
password live only in that project's Secret Manager, as `play-upload-key`.

### Updates while the app is open

The app asks Google Play for a newer version when it opens and when it comes
back, at most once an hour (`lib/app_update.dart`). This only works in a copy
installed from Play; test APKs never see an update.

- An ordinary version downloads in the background while the person carries
  on. Then a bar at the bottom offers "Restart". "Not now" waits three days.
- A critical version uses Play's full-screen update, and the app waits until
  it's done. A version is critical when either:
  - its update priority is 4 or 5. That can only be set through the Play
    Developer API (`inAppUpdatePriority` on the track release), not in Play
    Console; or
  - this phone's version is older than `minimumBuild` in the Firestore
    document `appConfig/android`. Set it by hand in the Firebase console to
    the version code everyone must have (the build number, e.g. 120). Leave
    it out, or 0, for no minimum.

Builds pass the version code in as `--dart-define=BUILD=...`, so the app knows
its own number.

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
| `lib/app_update.dart` | Updates from Google Play while the app is open |
| `lib/motivations.dart` | A client's recordings about why they train, and their backups |
| `alerts/` | The message to a client when their plan changes |
| `accounts/` | Deleting a login and its data |
| `checkin/` | Members checking in from the app, for gyms that use FitOffice |
| `mcp/` | Using a gym from Claude and other assistants |
| `billing-site/` | The website: the landing page, paying the monthly fee, connecting Claude, the privacy policy, and deleting an account |
| `erp-site/` | The web office for gyms: front desk, members, staff, classes, cards, payments, reports |
| `lib/sample_data.dart` | Made-up clients and plans for trying the app |
| `lib/screens/` | The instructor and client screens |
