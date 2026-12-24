// The billing website. An instructor logs in with their app login, sees what
// their gym owes and has paid, and pays by M-Pesa, Paystack or Stripe, whichever
// suits where they are. `functions/` does the work.
import { initializeApp } from 'https://www.gstatic.com/firebasejs/13.5.1/firebase-app.js';
import {
  browserLocalPersistence, connectAuthEmulator, initializeAuth, onAuthStateChanged,
  sendPasswordResetEmail, signInWithEmailAndPassword, signOut,
} from 'https://www.gstatic.com/firebasejs/13.5.1/firebase-auth.js';
import {
  collection, connectFirestoreEmulator, doc, getCountFromServer, getDoc, getDocs, getFirestore,
  onSnapshot, query, where,
} from 'https://www.gstatic.com/firebasejs/13.5.1/firebase-firestore.js';
import {
  connectFunctionsEmulator, getFunctions, httpsCallable,
} from 'https://www.gstatic.com/firebasejs/13.5.1/firebase-functions.js';

import { chooseMethod, findRegion } from './region.js';

// Not secret. `firestore.rules` protects the data.
const local = location.hostname === 'localhost' || location.hostname === '127.0.0.1';
const app = initializeApp({
  apiKey: 'AIzaSyAy7LzG6k6xrvWyH9ff4ow0TCoA-1NwhHE',
  authDomain: 'gym-coach-dd1c5.firebaseapp.com',
  projectId: local ? 'demo-gym-coach' : 'gym-coach-dd1c5',
  appId: '1:659639572924:web:df3b7078e2d600cd36b3b9',
});
const auth = initializeAuth(app, { persistence: browserLocalPersistence });
const db = getFirestore(app);
const functions = getFunctions(app, 'africa-south1');
if (local) {
  connectAuthEmulator(auth, 'http://127.0.0.1:9099', { disableWarnings: true });
  connectFirestoreEmulator(db, '127.0.0.1', 8080);
  connectFunctionsEmulator(functions, '127.0.0.1', 5001);
}

const $ = (id) => document.getElementById(id);
const show = (name) => {
  for (const id of ['loading', 'login', 'problem', 'billing']) $(id).hidden = id !== name;
  $('logout').hidden = !auth.currentUser;
};
const note = (id, text, kind = '') => {
  $(id).textContent = text;
  $(id).className = `note ${kind}`;
};
const problem = (title, text, canRetry) => {
  $('problem-title').textContent = title;
  $('problem-text').textContent = text;
  $('retry').hidden = !canRetry;
  show('problem');
};

const kes = (cents) => `KES ${(cents / 100).toLocaleString('en-KE', {
  minimumFractionDigits: cents % 100 ? 2 : 0,
})}`;
const day = (date, options) => date.toLocaleDateString('en-GB', {
  timeZone: 'Africa/Nairobi', day: 'numeric', month: 'long', ...options,
});

// Logging in

const LOGIN_PROBLEMS = {
  'auth/invalid-credential': "The email or password isn't right.",
  'auth/wrong-password': "The email or password isn't right.",
  'auth/user-not-found': "The email or password isn't right.",
  'auth/invalid-email': 'Enter a full email address.',
  'auth/too-many-requests': 'Too many tries. Wait a few minutes, then try again.',
  'auth/network-request-failed': "Can't reach the internet. Check your connection and try again.",
};
const loginProblem = (e) => LOGIN_PROBLEMS[e.code] ?? "That didn't work. Try again.";

$('login-form').addEventListener('submit', async (event) => {
  event.preventDefault();
  const button = event.submitter;
  button.disabled = true;
  note('login-note', 'Logging in…');
  try {
    await signInWithEmailAndPassword(auth, $('email').value.trim(), $('password').value);
    $('password').value = '';
    note('login-note', '');
  } catch (e) {
    note('login-note', loginProblem(e), 'bad');
  } finally {
    button.disabled = false;
  }
});

$('forgot').addEventListener('click', async () => {
  const email = $('email').value.trim();
  if (!email) {
    note('login-note', 'Enter your email first.', 'bad');
    $('email').focus();
    return;
  }
  try {
    await sendPasswordResetEmail(auth, email);
    note('login-note', 'If there is a login with that email, we sent it a link to choose a new password.');
  } catch (e) {
    note('login-note', loginProblem(e), 'bad');
  }
});

$('logout').addEventListener('click', () => signOut(auth));
$('retry').addEventListener('click', () => open(auth.currentUser));

// The gym's billing

let stops = [];
let terms;
let region;
let fee;

onAuthStateChanged(auth, open);

async function open(user) {
  stops.forEach((stop) => stop());
  stops = [];
  fee = undefined;
  usageFor = undefined;
  waitingFor = undefined;
  note('pay-note', '');
  $('pay').disabled = false;
  $('card').disabled = false;
  if (!user) {
    show('login');
    return;
  }
  show('loading');
  const stillHere = () => auth.currentUser?.uid === user.uid;
  try {
    const profile = (await getDoc(doc(db, 'users', user.uid))).data();
    if (!stillHere()) return;
    if (profile?.gymId !== user.uid) {
      problem('Only instructors pay here', 'This login is not an instructor in the Gym Coach app. Log out, then use the login that runs the gym.', false);
      return;
    }
    // Also opens the gym's account the first time.
    const [{ data }, gym, here] = await Promise.all([
      httpsCallable(functions, 'openBilling')(),
      getDoc(doc(db, 'gyms', user.uid)),
      findRegion(),
    ]);
    if (!stillHere()) return;
    terms = data;
    region = here;
    showMethod();
    checkReturn();
    $('gym').textContent = gym.data()?.name ?? '';
    stops.push(onSnapshot(doc(db, 'billing', user.uid), (snapshot) => {
      if (!snapshot.exists()) return;
      fee = snapshot.data();
      render();
      show('billing');
    }, cannotLoad));
    // The due date can pass while the page is open.
    const timer = setInterval(() => fee && render(), 30000);
    stops.push(() => clearInterval(timer));
  } catch {
    if (stillHere()) cannotLoad();
  }
}

const cannotLoad = () => problem("Can't load your billing", 'Check your connection and try again.', true);

function render() {
  const now = new Date();
  const due = fee.paidUntil.toDate();
  const locks = fee.locksAt.toDate();
  const late = now >= due;
  const locked = now >= locks;
  document.querySelector('.status').classList.toggle('late', late);
  $('due-label').textContent = late ? 'Payment was due' : 'Active until';
  $('due').textContent = day(due, due.getFullYear() === now.getFullYear() ? {} : { year: 'numeric' });
  $('due-note').textContent = locked
    ? 'The app is locked for you and your clients. It opens as soon as you pay.'
    : late ? `The app locks for you and your clients on ${day(locks)}.` : '';

  // As in `shillingsDue` in functions/billing.js.
  const amount = Math.max(1, Math.ceil((terms.monthlyCents - fee.creditCents) / 100)) * 100;
  $('price').textContent = kes(terms.monthlyCents);
  $('credit').textContent = kes(fee.creditCents);
  $('credit-row').hidden = fee.creditCents === 0;
  // Right after a payment, this is for a month that isn't due yet.
  $('amount-label').textContent = late ? 'To pay now' : 'To add another month';
  $('amount').textContent = kes(amount);

  const payments = fee.recentPayments ?? (fee.lastPayment ? [fee.lastPayment] : []);
  $('no-payments').hidden = payments.length > 0;
  $('payments').hidden = payments.length === 0;
  $('payments').tBodies[0].replaceChildren(...payments.map((p) => {
    const row = document.createElement('tr');
    for (const text of [day(p.at.toDate(), { month: 'short', year: 'numeric' }), p.code, kes(p.cents)]) {
      row.insertCell().textContent = text;
    }
    row.lastChild.className = 'number';
    return row;
  }));

  $('usage').hidden = locked;
  $('no-usage').hidden = !locked;
  $('no-usage').textContent = 'Shown again when the app is unlocked.';
  if (!locked) loadUsage();
}

// The same three numbers as in the app.
let usageFor;
async function loadUsage() {
  const gymId = auth.currentUser?.uid;
  if (!gymId || usageFor === gymId) return;
  usageFor = gymId;
  const since = new Date(Date.now() - 30 * 24 * 60 * 60 * 1000).toISOString();
  try {
    const gym = doc(db, 'gyms', gymId);
    const [clients, workouts] = await Promise.all([
      getCountFromServer(collection(gym, 'clients')),
      getDocs(query(collection(gym, 'workouts'), where('startedAt', '>', since))),
    ]);
    if (usageFor !== gymId) return;
    const sets = (workout) => workout.items.reduce((n, item) => n + item.done, 0);
    // Checking in without marking a set isn't a workout.
    const done = workouts.docs.map((d) => d.data()).filter((w) => sets(w) > 0);
    $('workouts').textContent = done.length.toLocaleString('en-KE');
    $('trained').textContent = `${new Set(done.map((w) => w.clientId)).size} of ${clients.data().count}`;
    $('sets').textContent = done.reduce((n, w) => n + sets(w), 0).toLocaleString('en-KE');
  } catch {
    if (usageFor !== gymId) return;
    $('usage').hidden = true;
    $('no-usage').hidden = false;
    $('no-usage').textContent = "Couldn't load this. Reload the page to try again.";
  }
}

// Paying

const PROMPT_PROBLEMS = {
  cancelled: 'The payment was cancelled on the phone.',
  lowBalance: "There isn't enough money in that M-Pesa account.",
  noAnswer: "The phone didn't answer in time. Check that it's on and try again.",
  wrongPin: "The M-Pesa PIN wasn't right. Try again.",
};

const CARDS = { paystack: 'Paystack', stripe: 'Stripe' };
let method;

/** `#mpesa`, `#paystack` or `#stripe` in the address chooses another way. */
function showMethod() {
  // Before cards, `openBilling` didn't say what is switched on.
  const on = terms.methods ?? ['mpesa'];
  const choice = chooseMethod(region, on, location.hash.slice(1));
  method = choice.method;
  const byCard = Object.hasOwn(CARDS, method);
  $('pay-title').textContent = byCard ? 'Pay by card' : 'Pay with M-Pesa';
  $('card-form').hidden = !byCard;
  $('pay-form').hidden = byCard;
  $('card-name').textContent = CARDS[method] ?? '';
  $('card').textContent = `Continue to ${CARDS[method] ?? ''}`;
  $('cards-off').hidden = region === 'kenya' || on.some((m) => Object.hasOwn(CARDS, m));
  $('proof').textContent = byCard ? "the date and your gym's name" : 'the code from the M-Pesa message';
  $('other').hidden = !choice.other;
  $('other-link').href = `#${choice.other}`;
  $('other-link').textContent = byCard ? 'Have a Kenyan number? Pay with M-Pesa' : 'Not in Kenya? Pay by card';
}
addEventListener('hashchange', () => {
  if (!terms) return;
  if (!waitingFor) note('pay-note', '');
  showMethod();
});

// Our own message, without the status number Firebase adds to it.
const callProblem = (e, offline) =>
  e.code === 'functions/internal' ? offline : e.message.replace(/ \[\d+\]$/, '');

let waitingFor;

$('pay-form').addEventListener('submit', async (event) => {
  event.preventDefault();
  const phone = $('phone').value;
  $('pay').disabled = true;
  note('pay-note', 'Sending the request to your phone…');
  const uid = auth.currentUser?.uid;
  try {
    const { data } = await httpsCallable(functions, 'startPayment')({ phone });
    if (auth.currentUser?.uid !== uid) return;
    waitFor(data.id);
  } catch (e) {
    if (auth.currentUser?.uid !== uid) return;
    $('pay').disabled = false;
    note('pay-note', callProblem(e, "Couldn't send the request. Check your connection and try again."), 'bad');
  }
});

$('card-form').addEventListener('submit', async (event) => {
  event.preventDefault();
  $('card').disabled = true;
  note('pay-note', `Opening ${CARDS[method]}…`);
  const uid = auth.currentUser?.uid;
  try {
    const { data } = await httpsCallable(functions, 'startCardPayment')({ method });
    if (auth.currentUser?.uid === uid) location.assign(data.url);
  } catch (e) {
    if (auth.currentUser?.uid !== uid) return;
    $('card').disabled = false;
    note('pay-note', callProblem(e, "Couldn't open the payment page. Check your connection and try again."), 'bad');
  }
});

// Back from the payment page with the browser's Back button.
addEventListener('pageshow', (event) => {
  if (!event.persisted) return;
  $('card').disabled = false;
  note('pay-note', '');
});

/** Paystack and Stripe come back to `?paid=` and the payment's id. */
function checkReturn() {
  const id = new URLSearchParams(location.search).get('paid');
  if (!/^(PS|ST)[A-Z2-9]{10}$/.test(id ?? '')) return;
  history.replaceState(null, '', location.pathname);
  waitFor(id, { byCard: true });
  // If this fails, Paystack or Stripe still tells us about the payment.
  httpsCallable(functions, 'checkCardPayment')({ id }).catch(() => {});
}

function waitFor(id, { byCard = false } = {}) {
  waitingFor = id;
  $('pay').disabled = $('card').disabled = true;
  note('pay-note', byCard ? 'Checking your payment…' : 'Check your phone and enter your M-Pesa PIN.');
  const end = (text, kind) => {
    if (waitingFor !== id) return;
    waitingFor = undefined;
    stop();
    clearTimeout(slow);
    $('pay').disabled = $('card').disabled = false;
    note('pay-note', text, kind);
  };
  const stop = onSnapshot(doc(db, 'prompts', id), (snapshot) => {
    const { status, reason } = snapshot.data() ?? {};
    if (status === 'paid') end('Payment received. Thank you!', 'good');
    if (status === 'failed') end(PROMPT_PROBLEMS[reason] ?? "The payment didn't go through. Try again.", 'bad');
  }, () => end(`If you ${byCard ? 'paid' : 'entered your PIN'}, the payment will show under Past payments.`));
  const slow = setTimeout(() => {
    if (waitingFor !== id) return;
    // Keep watching, but let them try again.
    $('pay').disabled = $('card').disabled = false;
    note('pay-note', byCard
      ? "Your payment isn't confirmed yet. If you paid, wait for it to show here before paying again."
      : 'No answer from M-Pesa yet. If you got an M-Pesa message, wait for the payment to show here before paying again.');
  }, 90000);
  stops.push(() => { stop(); clearTimeout(slow); });
}
