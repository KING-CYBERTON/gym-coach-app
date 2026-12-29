// Runs the functions against local copies of Firebase, with made-up calls in
// the shape Safaricom sends. Needs Java. Run `npm test`.
import assert from 'node:assert/strict';
import { createServer } from 'node:http';
import { after, before, beforeEach, test } from 'node:test';
import { initializeApp } from 'firebase-admin/app';
import { FieldValue, getFirestore } from 'firebase-admin/firestore';
import {
  addMonths, applyModulePayment, applyPayment, assistantOpen, Billing, cleanPhone, findMissed,
  readAccount, readPayment, removeModulePayment, removePayment, shillingsDue,
} from '../billing.js';
import { keyWorks, Stripe } from '../cards.js';
import { Daraja } from '../daraja.js';
import { todaysWorkoutName } from '../workout.js';

const PROJECT = 'demo-gym-coach';
const DAY = 86400000;
const functions = `http://127.0.0.1:5001/${PROJECT}/africa-south1`;
const auth = `http://${process.env.FIREBASE_AUTH_EMULATOR_HOST}/identitytoolkit.googleapis.com/v1/accounts`;

initializeApp({ projectId: PROJECT });
const db = getFirestore();

let coach;
// Background functions from the last test can still be holding a record, and
// then the emulator doesn't clear everything.
async function emptyDatabase() {
  for (let i = 0; i < 20; i++) {
    await fetch(
      `http://${process.env.FIRESTORE_EMULATOR_HOST}/emulator/v1/projects/${PROJECT}/databases/(default)/documents`,
      { method: 'DELETE' },
    );
    if ((await db.listCollections()).length === 0) return;
    await new Promise((r) => setTimeout(r, 100));
  }
  assert.fail('the database could not be cleared');
}

beforeEach(async () => {
  await emptyDatabase();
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

const call = async (name, who, data) => (await callFor(name, who, data)).error?.status ?? 'OK';
async function callFor(name, who, data = {}) {
  const res = await fetch(`${functions}/${name}`, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      ...(who && { Authorization: `Bearer ${who.idToken}` }),
    },
    body: JSON.stringify({ data }),
  });
  return res.json();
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
  assert.match(first.account, /^GC-\d{6}$/);
  assert.equal(Math.round((first.paidUntil.toMillis() - Date.now()) / DAY), 14);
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
  const typed = before.account.toLowerCase().replace('-', ' ');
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
  assert.equal((await send({ BillRefNumber: 'GC-12' })).status, 200);
  assert.equal((await db.doc('payments/TLM0000001').get()).data().gymId, null);
  assert.equal(await call('claimPayment', coach, { code: ' tlm0000001 ' }), 'OK');
  assert.ok((await gym()).paidUntil > before.paidUntil);
  assert.equal(await call('claimPayment', rival, { code: 'TLM0000001' }), 'NOT_FOUND');
  assert.equal(await call('claimPayment', coach, { code: 'TLM0000001' }), 'ALREADY_EXISTS');
  assert.equal(await call('claimPayment', coach, { code: 'x' }), 'INVALID_ARGUMENT');
});

test('guessing codes stops after five tries', async () => {
  await call('openBilling', coach);
  await send({ BillRefNumber: 'GC-12' });
  for (let i = 0; i < 5; i++) {
    assert.equal(await call('claimPayment', coach, { code: `GUESS0000${i}` }), 'NOT_FOUND');
  }
  assert.equal(await call('claimPayment', coach, { code: 'TLM0000001' }), 'RESOURCE_EXHAUSTED');
});

test('payments for another business on the Paybill are left alone', async () => {
  const rival = await signUp();
  await db.doc(`users/${rival.uid}`).set({ gymId: rival.uid, clientId: null });
  await call('openBilling', coach);
  await call('openBilling', rival);
  const before = await gym();
  const bare = before.account.replace('GC-', '');
  for (const [i, typed] of ['', 'INV-2041', 'Mary', '999', `INV${bare}`].entries()) {
    const TransID = `OTHER0000${i}`;
    assert.equal((await send({ BillRefNumber: typed, TransID })).status, 200);
    assert.equal((await db.doc(`payments/${TransID}`).get()).exists, false);
  }
  assert.deepEqual(await gym(), before);

  // The right number without GC- waits for that gym to enter the code.
  await send({ BillRefNumber: bare });
  assert.deepEqual(await gym(), before);
  assert.equal(await call('claimPayment', rival, { code: 'TLM0000001' }), 'NOT_FOUND');
  assert.equal(await call('claimPayment', coach, { code: 'TLM0000001' }), 'OK');
  assert.ok((await gym()).paidUntil.toMillis() > before.paidUntil.toMillis());
});

test('an account number from before GC- gets it when the gym next opens', async () => {
  await call('openBilling', coach);
  const { account } = await gym();
  await db.doc(`billing/${coach.uid}`).update({ account: account.replace('GC-', '') });
  await call('openBilling', coach);
  assert.equal((await gym()).account, account);
});

test('Safaricom can check an account number first', async () => {
  await call('openBilling', coach);
  const ask = async (BillRefNumber) =>
    (await (await send({ BillRefNumber }, { step: 'check' })).json()).ResultCode;
  assert.equal(await ask((await gym()).account), '0');
  assert.equal(await ask('GC-12'), 'C2B00012');
  assert.equal(await ask('12'), '0');
  assert.equal(await ask(''), '0');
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

// The copy is made in the background.
async function lockCopied(who, expected) {
  for (let i = 0; i < 50; i++) {
    const at = (await db.doc(`users/${who.uid}`).get()).data().gymLocksAt;
    if (at?.isEqual(expected)) return;
    await new Promise((r) => setTimeout(r, 200));
  }
  assert.fail('the lock date was not copied');
}

test('every login knows when its gym locks, and a payment moves it', async () => {
  const amy = await signUp();
  const login = { gymId: coach.uid, clientId: 'amy', inviteCode: 'AMYAMYAA' };
  await db.doc(`users/${amy.uid}`).set(login);
  await call('openBilling', coach);
  const first = await gym();
  await Promise.all([coach, amy].map((who) => lockCopied(who, first.locksAt)));

  const ben = await signUp();
  await db.doc(`users/${ben.uid}`).set({ ...login, clientId: 'ben' });
  await lockCopied(ben, first.locksAt);

  await send({ BillRefNumber: first.account });
  const paid = (await gym()).locksAt;
  assert.ok(paid > first.locksAt);
  await Promise.all([coach, amy, ben].map((who) => lockCopied(who, paid)));
  assert.deepEqual((await db.doc(`users/${amy.uid}`).get()).data(), { ...login, gymLocksAt: paid });
});

test('a client can get the name of today\'s workout and nothing more', async () => {
  const g = db.doc(`gyms/${coach.uid}`);
  const items = [{ id: 'i', exerciseId: 'squat' }];
  await g.collection('clients').doc('amy').set({ planId: 'p' });
  await g.collection('plans').doc('p').set({
    days: [{ name: 'Legs', items }, { name: 'Empty', items: [] }, { name: 'Arms', items }],
  });
  const now = new Date('2026-12-22T09:00:00Z');
  const name = (client = 'amy') => todaysWorkoutName(db, coach.uid, client, now);
  const did = (id, startedAt, dayIndex, dayName, done) => g.collection('workouts').doc(id).set({
    clientId: 'amy', planId: 'p', startedAt, dayIndex, dayName, items: [{ done }],
  });

  assert.equal(await name(), 'Legs');
  assert.equal(await name('nobody'), null);
  await did('w1', '2026-12-18T09:00:00.000Z', 0, 'Legs', 2);
  assert.equal(await name(), 'Arms');
  // Checked in but did nothing, so that day is still to do.
  await did('w2', '2026-12-20T09:00:00.000Z', 1, 'Arms', 0);
  assert.equal(await name(), 'Arms');
  // Already on today's: 22 December in Nairobi, still the 21st in UTC.
  await did('w3', '2026-12-21T22:00:00.000Z', 1, 'Arms', 3);
  assert.equal(await name(), 'Arms');

  const amy = await signUp();
  await db.doc(`users/${amy.uid}`).set({ gymId: coach.uid, clientId: 'amy' });
  assert.equal(await call('todaysWorkout', amy), 'OK');
  assert.equal(await call('todaysWorkout', coach), 'PERMISSION_DENIED');
  assert.equal(await call('todaysWorkout', null), 'UNAUTHENTICATED');
});

const daysOn = (d) => new Date(`${d}T12:00:00+03:00`);

test('payments Safaricom never reported are found, once', async () => {
  await call('openBilling', coach);
  const { account, paidUntil } = await gym();
  await send({ BillRefNumber: account, TransID: 'TLM0000001' });
  const row = (transactionId, billreference) => ({
    transactionId, billreference, amount: '1500.00', trxDate: '2026-12-22T10:13:00Z',
    msisdn: 254700000000, transactiontype: 'c2b-pay-bill-debit',
  });
  const pages = {
    0: { ResponseCode: '1000', Response: [[row('TLM0000001', account), row('TLM0000002', account)]] },
    2: { ResponseCode: '1000', Response: [[row('TLM0000003', 'GC-12')]] },
    3: { ResponseCode: '1001', Response: [] },
  };
  const asked = [];
  const daraja = new Daraja({
    where: 'sandbox', key: 'k', secret: 's',
    fetch: async (url, options) => {
      if (url.includes('/oauth/')) return new Response('{"access_token":"t"}');
      const body = JSON.parse(options.body);
      asked.push(body);
      return new Response(JSON.stringify(pages[body.OffSetValue]));
    },
  });
  const billing = new Billing(db, { monthlyCents: 150000, freeDays: 30 });
  const now = new Date('2026-12-22T15:00:00Z');
  assert.deepEqual(await findMissed(daraja, billing, '600000', now),
    { found: 3, codes: ['TLM0000002', 'TLM0000003'], unread: 0 });
  assert.equal(asked[0].StartDate, '2026-12-20 19:00:00');
  assert.equal(asked[0].EndDate, '2026-12-22 18:00:00');
  assert.deepEqual(await findMissed(daraja, billing, '600000', now), { found: 3, codes: [], unread: 0 });
  const twoMonths = addMonths(addMonths(paidUntil.toDate(), 1), 1);
  assert.equal((await gym()).paidUntil.toMillis(), twoMonths.getTime());
});

test('an answer that can\'t be read is a failure, not an empty list', async () => {
  const daraja = (answer) => new Daraja({
    where: 'sandbox', key: 'k', secret: 's',
    fetch: async (url) => new Response(url.includes('/oauth/') ? '{}' : JSON.stringify(answer)),
  });
  const look = (answer) => daraja(answer).paymentsBetween('600000', new Date(), new Date());
  await assert.rejects(look({ ResponseCode: '1000', Data: [{}] }));
  await assert.rejects(look({ ResponseCode: '500' }));
  assert.deepEqual(await look({ ResponseCode: '1001' }), []);
  assert.deepEqual(await look({ 'Response Code': '1001' }), []);
});

test('every way Safaricom says yes counts, and a refusal does not', async () => {
  const daraja = (answer) => new Daraja({
    where: 'production', key: 'k', secret: 's',
    fetch: async (url) => new Response(url.includes('/oauth/') ? '{}' : JSON.stringify(answer)),
  });
  const register = (ResponseCode) =>
    daraja({ ResponseCode }).reportPayments('600000', 'https://example.com');
  await register('0');
  await register('00000000');
  await assert.rejects(register('1'));
  await assert.rejects(register(undefined));
  const lookups = (ResponseStatus) =>
    daraja({ ResponseStatus }).allowLookups('600000', '254700000000', 'https://example.com');
  await lookups('1000');
  await lookups('1001');
  await assert.rejects(lookups('500'));
  // What the live service sent on 23 December 2026.
  await daraja({ 'Response Status': '1000', 'Response Description': 'Shortcode Registered successfully' })
    .allowLookups('600000', '254700000000', 'https://example.com');
});

test('a reversed payment is taken back, once', async () => {
  await call('openBilling', coach);
  const before = await gym();
  await send({ BillRefNumber: before.account, TransAmount: '1600' });
  const payment = db.doc('payments/TLM0000001');
  await payment.update({ reversed: true });
  for (let i = 0; i < 50 && !(await payment.get()).data().takenBackAt; i++) {
    await new Promise((r) => setTimeout(r, 200));
  }
  assert.ok((await payment.get()).data().takenBackAt);
  const billing = new Billing(db, { monthlyCents: 150000, freeDays: 30 });
  assert.equal(await billing.takeBack('TLM0000001'), false);
  const after = await gym();
  assert.equal(after.creditCents, 0);
  assert.equal(after.lastPayment, null);
  assert.equal(after.paidUntil.toMillis(),
    addMonths(addMonths(before.paidUntil.toDate(), 1), -1).getTime());
});

test('a reversed payment nobody used cannot be claimed', async () => {
  await call('openBilling', coach);
  await send({ BillRefNumber: 'GC-12' });
  await db.doc('payments/TLM0000001').update({ reversed: true });
  assert.equal(await call('claimPayment', coach, { code: 'TLM0000001' }), 'NOT_FOUND');
});

test('a payment from a gym that has gone can still be marked as reversed', async () => {
  // A code of its own, so the last test's background function can't get to it first.
  await db.doc('payments/TLM0000777').set({ gymId: 'gone', cents: 150000, monthlyCents: 150000, reversed: true });
  const billing = new Billing(db, { monthlyCents: 150000, freeDays: 30 });
  assert.equal(await billing.takeBack('TLM0000777'), true);
  assert.equal((await db.doc('billing/gone').get()).exists, false);
});

test('taking back a part payment only takes a month when it has to', () => {
  const due = { creditCents: 60000, paidUntil: daysOn('2027-03-10'), locksAt: daysOn('2027-03-13') };
  assert.deepEqual(removePayment(due, 50000, 150000), { ...due, creditCents: 10000 });
  assert.deepEqual(removePayment(due, 100000, 150000), {
    creditCents: 110000, paidUntil: daysOn('2027-02-10'), locksAt: daysOn('2027-02-13'),
  });
});

test('the last 12 payments are listed, newest first', async () => {
  await call('openBilling', coach);
  const { account, recentPayments } = await gym();
  assert.deepEqual(recentPayments, []);
  const code = (n) => `TLM00000${String(n).padStart(2, '0')}`;
  const pay = (n, fields) => send({
    BillRefNumber: account, TransID: code(n), TransAmount: '100',
    TransTime: `202612${String(n).padStart(2, '0')}180000`, ...fields,
  });
  await pay(3);
  await pay(1);
  // Claimed after a later payment, but listed by when it was paid.
  await pay(2, { BillRefNumber: 'GC-12' });
  assert.equal(await call('claimPayment', coach, { code: code(2) }), 'OK');
  const listed = async () => (await gym()).recentPayments.map((p) => p.code);
  assert.deepEqual(await listed(), [3, 2, 1].map(code));
  const [first] = (await gym()).recentPayments;
  assert.equal(first.cents, 10000);
  assert.equal(first.at.toDate().toISOString(), '2026-12-03T15:00:00.000Z');

  for (let n = 4; n <= 13; n++) await pay(n);
  assert.deepEqual(await listed(), [13, 12, 11, 10, 9, 8, 7, 6, 5, 4, 3, 2].map(code));

  await db.doc(`payments/${code(5)}`).update({ reversed: true });
  await new Billing(db, { monthlyCents: 150000, freeDays: 30 }).takeBack(code(5));
  assert.deepEqual(await listed(), [13, 12, 11, 10, 9, 8, 7, 6, 4, 3, 2].map(code));
});

test('a gym opened before payments were listed can still pay', async () => {
  await call('openBilling', coach);
  const { account } = await gym();
  await db.doc(`billing/${coach.uid}`).update({ recentPayments: FieldValue.delete() });
  await send({ BillRefNumber: account });
  assert.deepEqual((await gym()).recentPayments, [(await gym()).lastPayment]);
});

// Stands in for Safaricom, Paystack and Stripe, and keeps what it is asked for.
const asked = [];
let promptAnswer = { ResponseCode: '0' };
const safaricomServer = createServer(async (req, res) => {
  let body = '';
  for await (const part of req) body += part;
  if (/^\/(paystack|stripe)\//.test(req.url)) {
    res.end(JSON.stringify(cardAnswer(req.url, body)));
    return;
  }
  if (req.url.includes('/stkpush/')) asked.push(JSON.parse(body));
  res.end(JSON.stringify(req.url.includes('/oauth/') ? { access_token: 't' } : promptAnswer));
});
before(() => new Promise((r) => safaricomServer.listen(5999, '127.0.0.1', r)));
after(() => safaricomServer.close());

const promptResult = (id, ResultCode, Item) => fetch(`${functions}/paymentIn/test-token/prompt/${id}`, {
  method: 'POST',
  headers: { 'Content-Type': 'application/json' },
  body: JSON.stringify({
    Body: {
      stkCallback: {
        MerchantRequestID: 'm', CheckoutRequestID: 'c', ResultCode, ResultDesc: '',
        ...(Item && { CallbackMetadata: { Item } }),
      },
    },
  }),
});
const paidItems = [
  { Name: 'Amount', Value: 1500 },
  { Name: 'MpesaReceiptNumber', Value: 'TLM0000001' },
  { Name: 'TransactionDate', Value: 20261222180000 },
  { Name: 'PhoneNumber', Value: 254712345678 },
];
const prompt = async (id) => (await db.doc(`prompts/${id}`).get()).data();
const skipTheWait = () => db.doc(`billing/${coach.uid}`).update({ 'prompts.at': new Date(0) });

test('the website asks for a PIN, and the payment counts once', async () => {
  const { result: price } = await callFor('openBilling', coach);
  assert.deepEqual(price, {
    monthlyCents: 150000, assistantCents: 50000, methods: ['mpesa', 'paystack', 'stripe'],
  });
  const before = await gym();
  asked.length = 0;
  const { result: { id } } = await callFor('startPayment', coach, { phone: '0712 345 678' });
  assert.equal((await prompt(id)).status, 'waiting');
  const [sent] = asked;
  assert.equal(sent.Amount, 1500);
  assert.equal(sent.PartyA, '254712345678');
  assert.equal(sent.AccountReference, before.account);
  assert.equal(Buffer.from(sent.Password, 'base64').toString(), `600000passkey${sent.Timestamp}`);
  assert.ok(sent.CallBackURL.endsWith(`/paymentIn/test-token/prompt/${id}`));

  // Safaricom reports it both ways.
  assert.equal((await promptResult(id, 0, paidItems)).status, 200);
  assert.equal((await send({ BillRefNumber: before.account })).status, 200);
  const after = await gym();
  assert.equal(after.paidUntil.toMillis(), addMonths(before.paidUntil.toDate(), 1).getTime());
  assert.equal(after.recentPayments.length, 1);
  assert.equal((await prompt(id)).status, 'paid');
  // A late failure doesn't undo it.
  await promptResult(id, 1032);
  assert.equal((await prompt(id)).status, 'paid');
});

test('a prompt that is not paid says why and changes nothing', async () => {
  await call('openBilling', coach);
  const { paidUntil } = await gym();
  for (const [code, reason] of [[1032, 'cancelled'], ['1', 'lowBalance'], [9999, 'failed']]) {
    const { result: { id } } = await callFor('startPayment', coach, { phone: '0712345678' });
    assert.equal((await promptResult(id, code)).status, 200);
    const { status, reason: given } = await prompt(id);
    assert.deepEqual([status, given], ['failed', reason]);
    await skipTheWait();
  }
  assert.equal((await promptResult('zz', 0, paidItems)).status, 404);
  assert.equal((await promptResult('0'.repeat(24), 0, paidItems)).status, 200);
  assert.deepEqual((await gym()).paidUntil, paidUntil);

  promptAnswer = { ResponseCode: '1' };
  assert.equal(await call('startPayment', coach, { phone: '0712345678' }), 'UNAVAILABLE');
  promptAnswer = { ResponseCode: '0' };
});

test('prompts are limited, and only for instructors', async () => {
  await call('openBilling', coach);
  const ask = (who, phone = '0712345678') => call('startPayment', who, { phone });
  assert.equal(await ask(null), 'UNAUTHENTICATED');
  assert.equal(await ask(coach, '020 1234'), 'INVALID_ARGUMENT');
  assert.equal(await ask(coach), 'OK');
  assert.equal(await ask(coach), 'RESOURCE_EXHAUSTED');
  await db.doc(`billing/${coach.uid}`).update({ 'prompts.count': 10 });
  await skipTheWait();
  assert.equal(await ask(coach), 'RESOURCE_EXHAUSTED');
});

test('phone numbers and amounts are worked out', () => {
  for (const typed of ['0712345678', '+254 712 345 678', '712345678']) {
    assert.equal(cleanPhone(typed), '254712345678');
  }
  assert.equal(cleanPhone('0110 123 456'), '254110123456');
  assert.equal(cleanPhone('0612345678'), null);
  assert.equal(shillingsDue(150000, 0), 1500);
  assert.equal(shillingsDue(150000, 49950), 1001);
  assert.equal(shillingsDue(150000, 200000), 1);
});

// The payment page that was opened last, as Paystack or Stripe would know it.
let page;
function cardAnswer(url, body) {
  if (url === '/paystack/transaction/initialize') {
    page = { ...JSON.parse(body), status: 'abandoned' };
    return { data: { authorization_url: 'https://checkout.paystack.com/x' } };
  }
  if (url.startsWith('/paystack/transaction/verify/')) return { data: page };
  if (url === '/stripe/v1/checkout/sessions') {
    page = { ...Object.fromEntries(new URLSearchParams(body)), id: 'cs_1', payment_status: 'unpaid' };
    return { id: 'cs_1', url: 'https://checkout.stripe.com/x' };
  }
  assert.equal(url, '/stripe/v1/checkout/sessions/cs_1');
  return page;
}
const cardCall = (method, body) => fetch(`${functions}/cardIn/${method}`, {
  method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body),
});

test('a Paystack payment counts once, and only after Paystack says it is paid', async () => {
  await call('openBilling', coach);
  const before = await gym();
  const { result: { url } } = await callFor('startCardPayment', coach, { method: 'paystack' });
  assert.equal(url, 'https://checkout.paystack.com/x');
  const id = page.reference;
  assert.match(id, /^PS[A-Z2-9]{10}$/);
  assert.equal(page.amount, 150000);
  assert.equal(page.currency, 'KES');
  assert.equal(page.callback_url, `https://gymcoach.ayopa.co.ke/billing?paid=${id}`);

  // Someone claims it was paid.
  const claim = { event: 'charge.success', data: { reference: id, status: 'success' } };
  assert.equal((await cardCall('paystack', claim)).status, 200);
  assert.deepEqual((await gym()).paidUntil, before.paidUntil);
  // Paid, but less than was asked, or in another currency.
  for (const wrong of [{ amount: 100 }, { currency: 'NGN' }]) {
    const right = page;
    page = { ...page, status: 'success', ...wrong };
    assert.equal((await cardCall('paystack', claim)).status, 500);
    page = right;
  }
  assert.deepEqual((await gym()).paidUntil, before.paidUntil);

  page.status = 'success';
  const rival = await signUp();
  await db.doc(`users/${rival.uid}`).set({ gymId: rival.uid, clientId: null });
  assert.equal(await call('checkCardPayment', rival, { id }), 'OK');
  assert.deepEqual((await gym()).paidUntil, before.paidUntil);

  await Promise.all([
    cardCall('paystack', claim), cardCall('paystack', claim), call('checkCardPayment', coach, { id }),
  ]);
  const after = await gym();
  assert.equal(after.paidUntil.toMillis(), addMonths(before.paidUntil.toDate(), 1).getTime());
  assert.deepEqual(after.recentPayments.map((p) => [p.code, p.cents]), [[id, 150000]]);
  assert.equal((await prompt(id)).status, 'paid');
  assert.equal((await db.doc(`payments/${id}`).get()).data().method, 'paystack');
});

test('a Stripe payment nobody reported is found', async () => {
  await call('openBilling', coach);
  const before = await gym();
  const { result: { url } } = await callFor('startCardPayment', coach, { method: 'stripe' });
  assert.equal(url, 'https://checkout.stripe.com/x');
  const id = page.client_reference_id;
  assert.match(id, /^ST[A-Z2-9]{10}$/);
  assert.equal(page['line_items[0][price_data][currency]'], 'kes');
  assert.equal(page['line_items[0][price_data][unit_amount]'], '150000');
  process.env.STRIPE_HOST = 'http://127.0.0.1:5999/stripe';
  const cards = { stripe: new Stripe({ key: 'sk_test_x' }) };
  const billing = new Billing(db, { monthlyCents: 150000, freeDays: 30 });
  assert.deepEqual(await billing.settleCards(cards), { settled: [], problems: [] });
  page.payment_status = 'paid';
  assert.deepEqual(await billing.settleCards(cards), { settled: [id], problems: [] });
  assert.deepEqual(await billing.settleCards(cards), { settled: [], problems: [] });
  assert.equal((await cardCall('stripe', { data: { object: page } })).status, 200);
  const after = await gym();
  assert.equal(after.paidUntil.toMillis(), addMonths(before.paidUntil.toDate(), 1).getTime());
  assert.equal(after.recentPayments.length, 1);
});

test('card payments are only for instructors, and calls about nothing are ignored', async () => {
  await call('openBilling', coach);
  const start = (who, method) => call('startCardPayment', who, { method });
  assert.equal(await start(null, 'paystack'), 'UNAUTHENTICATED');
  assert.equal(await start(coach, 'constructor'), 'FAILED_PRECONDITION');
  assert.equal(await call('checkCardPayment', coach, { id: '../x' }), 'INVALID_ARGUMENT');
  assert.equal((await cardCall('paystack', { data: { reference: 'another-shop' } })).status, 200);
  assert.equal((await cardCall('paystack', { data: { reference: 'PSAAAAAAAAAA' } })).status, 200);
  assert.equal((await cardCall('other', {})).status, 404);
  // Opening a card page doesn't hold up a PIN prompt, or another card page.
  assert.equal(await start(coach, 'paystack'), 'OK');
  assert.equal(await start(coach, 'stripe'), 'OK');
  assert.equal(await call('startPayment', coach, { phone: '0712345678' }), 'OK');
  await db.doc(`billing/${coach.uid}`).update({ 'prompts.count': 10 });
  assert.equal(await start(coach, 'paystack'), 'RESOURCE_EXHAUSTED');
});

test('pretend cards never count as real money', () => {
  assert.equal(keyWorks('sk_live_a1', 'production'), true);
  assert.equal(keyWorks('rk_live_a1', 'production'), true);
  assert.equal(keyWorks('sk_test_a1', 'production'), false);
  assert.equal(keyWorks('sk_test_a1', 'sandbox'), true);
  assert.equal(keyWorks('pk_live_a1', 'production'), false);
  assert.equal(keyWorks('off', 'sandbox'), false);
});

// The Claude assistant, an add-on paid for on top of the monthly fee.

const added = async (who = coach) => (await db.doc(`modules/${who.uid}`).get()).data();

test('a prompt for the assistant pays for it and not the monthly fee', async () => {
  await call('openBilling', coach);
  const before = await gym();
  asked.length = 0;
  const { result: { id } } = await callFor('startPayment', coach, {
    phone: '0712345678', module: 'assistant',
  });
  const [sent] = asked;
  assert.equal(sent.Amount, 500);
  assert.equal(sent.AccountReference, `${before.account}-AI`);
  assert.ok(sent.AccountReference.length <= 12);
  assert.equal((await prompt(id)).module, 'assistant');

  const items = paidItems.map((i) => (i.Name === 'Amount' ? { ...i, Value: 500 } : i));
  assert.equal((await promptResult(id, 0, items)).status, 200);
  // Also reported as an ordinary Paybill payment, with the same code.
  await send({ BillRefNumber: `${before.account}-AI`, TransAmount: '500' });
  const module = await added();
  assert.equal(module.assistantOn, false);
  assert.equal(module.assistantCreditCents, 0);
  assert.equal(Math.round((module.assistantPaidUntil.toMillis() - Date.now()) / DAY) > 26, true);
  assert.deepEqual(await gym(), { ...before, prompts: (await gym()).prompts });
  const payment = (await db.doc('payments/TLM0000001').get()).data();
  assert.equal(payment.module, 'assistant');
  assert.equal(payment.moduleCents, 50000);
  assert.equal(payment.monthlyCents, null);
});

test('a Paybill payment with -AI counts for the assistant, and can be taken back', async () => {
  await call('openBilling', coach);
  const { account } = await gym();
  await send({ BillRefNumber: `${account.toLowerCase()} ai`, TransAmount: '1000' });
  const paid = await added();
  assert.ok(paid.assistantPaidUntil.toMillis() > Date.now() + 55 * DAY);
  const payment = db.doc('payments/TLM0000001');
  await payment.update({ reversed: true });
  for (let i = 0; i < 50 && !(await payment.get()).data().takenBackAt; i++) {
    await new Promise((r) => setTimeout(r, 200));
  }
  const back = await added();
  assert.ok(back.assistantPaidUntil.toMillis() < Date.now() + DAY);
  assert.equal(back.assistantCreditCents, 0);
});

test('while the assistant is not for sale, its money goes to the monthly fee', async () => {
  await call('openBilling', coach);
  const before = await gym();
  const billing = new Billing(db, { monthlyCents: 150000, freeDays: 14 });
  assert.equal((await billing.startPrompt(coach.uid, { module: 'assistant' })).refused, 'notForSale');
  const result = await billing.receive({
    code: 'TLM0000555', cents: 150000, typedAccount: `${before.account}-AI`,
    shortCode: '600000', payer: 'JANE DOE', paidAt: new Date(),
  });
  assert.equal(result.module, null);
  assert.equal((await gym()).paidUntil.toMillis(), addMonths(before.paidUntil.toDate(), 1).getTime());
  assert.equal(await added(), undefined);
  assert.equal(await call('startPayment', coach, { phone: '0712345678', module: 'gold' }), 'INVALID_ARGUMENT');
});

test('account numbers for add-ons are read only after GC-', () => {
  assert.deepEqual(readAccount('GC-920618-AI'), { ours: true, number: '920618', module: 'assistant' });
  assert.deepEqual(readAccount('gc 920618'), { ours: true, number: '920618', module: null });
  assert.deepEqual(readAccount('920618'), { ours: false, number: '920618', module: null });
  assert.deepEqual(readAccount('920618AI'), { ours: false, number: '', module: null });
  assert.deepEqual(readAccount('GC-920618-XY'), { ours: false, number: '', module: null });
});

test('the assistant opens only when paid for, switched on, and the gym is open', () => {
  const now = daysOn('2027-01-10');
  const paid = { assistantOn: true, assistantPaidUntil: daysOn('2027-02-01') };
  const open = { locksAt: daysOn('2027-03-01') };
  assert.equal(assistantOpen(paid, open, now), true);
  assert.equal(assistantOpen(paid, undefined, now), true);
  assert.equal(assistantOpen({ ...paid, assistantOn: false }, open, now), false);
  assert.equal(assistantOpen({ ...paid, assistantPaidUntil: daysOn('2027-01-09') }, open, now), false);
  assert.equal(assistantOpen(paid, { locksAt: daysOn('2027-01-05') }, now), false);
  assert.equal(assistantOpen(undefined, open, now), false);
});

test('add-on months and credit add up like the fee', () => {
  const now = daysOn('2027-01-10');
  assert.deepEqual(applyModulePayment({}, 30000, 50000, now), { creditCents: 30000 });
  assert.deepEqual(applyModulePayment({ creditCents: 30000 }, 30000, 50000, now),
    { creditCents: 10000, paidUntil: daysOn('2027-02-10') });
  // Paid ahead, it adds to the end.
  assert.deepEqual(
    applyModulePayment({ creditCents: 0, paidUntil: daysOn('2027-01-20') }, 50000, 50000, now),
    { creditCents: 0, paidUntil: daysOn('2027-02-20') },
  );
  assert.deepEqual(
    removeModulePayment({ creditCents: 0, paidUntil: daysOn('2027-02-20') }, 50000, 50000),
    { creditCents: 0, paidUntil: daysOn('2027-01-20') },
  );
});
