// Runs the functions against local copies of Firebase, with made-up calls in
// the shape Safaricom sends. Needs Java. Run `npm test`.
import assert from 'node:assert/strict';
import { beforeEach, test } from 'node:test';
import { initializeApp } from 'firebase-admin/app';
import { getFirestore } from 'firebase-admin/firestore';
import { addMonths, applyPayment, Billing, readPayment } from '../billing.js';

const PROJECT = 'demo-gym-coach';
const DAY = 86400000;
const functions = `http://127.0.0.1:5001/${PROJECT}/africa-south1`;
const auth = `http://${process.env.FIREBASE_AUTH_EMULATOR_HOST}/identitytoolkit.googleapis.com/v1/accounts`;

initializeApp({ projectId: PROJECT });
const db = getFirestore();

let coach;
beforeEach(async () => {
  await fetch(
    `http://${process.env.FIRESTORE_EMULATOR_HOST}/emulator/v1/projects/${PROJECT}/databases/(default)/documents`,
    { method: 'DELETE' },
  );
  coach = await signUp();
  await db.doc(`users/${coach.uid}`).set({ gymId: coach.uid, clientId: null });
});

let people = 0;
async function signUp() {
  const res = await fetch(`${auth}:signUp?key=any`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({
      email: `p${process.pid}-${people++}@example.com`, password: 'long-enough', returnSecureToken: true,
    }),
  });
  const { localId, idToken } = await res.json();
  return { uid: localId, idToken };
}

async function call(name, who, data = {}) {
  const res = await fetch(`${functions}/${name}`, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      ...(who && { Authorization: `Bearer ${who.idToken}` }),
    },
    body: JSON.stringify({ data }),
  });
  return (await res.json()).error?.status ?? 'OK';
}

const safaricom = (fields = {}) => ({
  TransactionType: 'Pay Bill',
  TransID: 'TLM0000001',
  TransTime: '20261222180000',
  TransAmount: '1500.00',
  BusinessShortCode: '600000',
  BillRefNumber: '',
  InvoiceNumber: '',
  OrgAccountBalance: '9000.00',
  ThirdPartyTransID: '',
  MSISDN: '2547*****126',
  FirstName: 'JANE',
  MiddleName: '',
  LastName: 'DOE',
  ...fields,
});
const send = (fields, { step = 'confirm', token = 'test-token' } = {}) =>
  fetch(`${functions}/paymentIn/${token}/${step}`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify(safaricom(fields)),
  });
const gym = async (who = coach) => (await db.doc(`billing/${who.uid}`).get()).data();
const days = (a, b) => Math.round((b.toMillis() - a.toMillis()) / DAY);

test('a new gym gets one account number and its free days', async () => {
  assert.equal(await call('openBilling', coach), 'OK');
  const first = await gym();
  assert.match(first.account, /^\d{6}$/);
  assert.equal(Math.round((first.paidUntil.toMillis() - Date.now()) / DAY), 30);
  assert.equal(days(first.paidUntil, first.locksAt), 3);
  assert.equal(await call('openBilling', coach), 'OK');
  assert.deepEqual(await gym(), first);
});

test('only an instructor gets an account number', async () => {
  assert.equal(await call('openBilling', null), 'UNAUTHENTICATED');
  const client = await signUp();
  await db.doc(`users/${client.uid}`).set({ gymId: coach.uid, clientId: 'c1' });
  assert.equal(await call('openBilling', client), 'PERMISSION_DENIED');
  assert.equal(await call('claimPayment', client, { code: 'TLM0000001' }), 'PERMISSION_DENIED');
});

test('a payment adds a month, once, however often it is reported', async () => {
  await call('openBilling', coach);
  const before = await gym();
  const typed = `${before.account.slice(0, 3)} ${before.account.slice(3)}`;
  const answers = await Promise.all([1, 2, 3].map(() => send({ BillRefNumber: typed })));
  for (const res of answers) {
    assert.equal(res.status, 200);
    assert.equal((await res.json()).ResultCode, 0);
  }
  const after = await gym();
  assert.equal(after.paidUntil.toMillis(), addMonths(before.paidUntil.toDate(), 1).getTime());
  assert.equal(after.creditCents, 0);
  assert.equal(after.lastPayment.code, 'TLM0000001');
  assert.equal(after.lastPayment.at.toDate().toISOString(), '2026-12-22T15:00:00.000Z');
});

test('part payments wait until they make up a month', async () => {
  await call('openBilling', coach);
  const { account, paidUntil } = await gym();
  await send({ BillRefNumber: account, TransID: 'TLM0000001', TransAmount: '1000.00' });
  assert.equal((await gym()).creditCents, 100000);
  assert.deepEqual((await gym()).paidUntil, paidUntil);
  await send({ BillRefNumber: account, TransID: 'TLM0000002', TransAmount: '600' });
  assert.equal((await gym()).creditCents, 10000);
  assert.ok((await gym()).paidUntil > paidUntil);
});

test('nobody else can report a payment', async () => {
  await call('openBilling', coach);
  const before = await gym();
  assert.equal((await send({ BillRefNumber: before.account }, { token: 'guess' })).status, 404);
  assert.equal((await fetch(`${functions}/paymentIn/test-token/confirm`)).status, 404);
  assert.equal((await send({ TransAmount: '-5', BillRefNumber: before.account })).status, 400);
  assert.equal((await send({ TransID: '../../x', BillRefNumber: before.account })).status, 400);
  assert.deepEqual(await gym(), before);
  assert.equal((await db.collection('payments').get()).size, 0);
});

test('a payment with a wrong account number is kept and can be claimed once', async () => {
  const rival = await signUp();
  await db.doc(`users/${rival.uid}`).set({ gymId: rival.uid, clientId: null });
  await call('openBilling', coach);
  await call('openBilling', rival);
  const before = await gym();
  assert.equal((await send({ BillRefNumber: 'John gym' })).status, 200);
  assert.equal((await db.doc('payments/TLM0000001').get()).data().gymId, null);
  assert.equal(await call('claimPayment', coach, { code: ' tlm0000001 ' }), 'OK');
  assert.ok((await gym()).paidUntil > before.paidUntil);
  assert.equal(await call('claimPayment', rival, { code: 'TLM0000001' }), 'NOT_FOUND');
  assert.equal(await call('claimPayment', coach, { code: 'x' }), 'INVALID_ARGUMENT');
});

test('guessing codes stops after five tries', async () => {
  await call('openBilling', coach);
  await send({ BillRefNumber: 'nobody' });
  for (let i = 0; i < 5; i++) {
    assert.equal(await call('claimPayment', coach, { code: `GUESS0000${i}` }), 'NOT_FOUND');
  }
  assert.equal(await call('claimPayment', coach, { code: 'TLM0000001' }), 'RESOURCE_EXHAUSTED');
});

test('Safaricom can check an account number first', async () => {
  await call('openBilling', coach);
  const ask = async (BillRefNumber) =>
    (await (await send({ BillRefNumber }, { step: 'check' })).json()).ResultCode;
  assert.equal(await ask((await gym()).account), '0');
  assert.equal(await ask('12'), 'C2B00012');
  assert.equal(await ask(''), 'C2B00012');
});

test('months follow the Nairobi calendar', () => {
  const add = (iso, n) => addMonths(new Date(iso), n).toISOString();
  assert.equal(add('2027-01-31T12:00:00+03:00', 1), '2027-02-28T09:00:00.000Z');
  assert.equal(add('2026-12-22T12:00:00+03:00', 1), '2027-01-22T09:00:00.000Z');
  // Already the 1st in Nairobi, still the 31st in UTC.
  assert.equal(add('2027-02-01T01:00:00+03:00', 1), '2027-02-28T22:00:00.000Z');
});

test('paying late counts from the due date, or from today once locked', () => {
  const at = (d) => new Date(`${d}T12:00:00+03:00`);
  const due = { creditCents: 0, paidUntil: at('2027-01-10'), locksAt: at('2027-01-13') };
  const paidOn = (d, cents = 150000) => applyPayment(due, cents, 150000, at(d)).paidUntil;
  assert.deepEqual(paidOn('2027-01-05'), at('2027-02-10'));
  assert.deepEqual(paidOn('2027-01-12'), at('2027-02-10'));
  assert.deepEqual(paidOn('2027-01-20'), at('2027-02-20'));
  assert.deepEqual(paidOn('2027-01-05', 450000), at('2027-04-10'));
});

test('a price of nothing is refused', () => {
  assert.throws(() => new Billing(db, { monthlyCents: 0, freeDays: 30 }));
  assert.equal(readPayment(undefined), null);
});
