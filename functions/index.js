// The monthly fee a gym pays to use the app, and what is left when it is late.
//
// - `paymentIn` is the web address Safaricom calls when money reaches the
//   Paybill or Till.
// - `openBilling` gives a gym its account number and free days.
// - `claimPayment` lets an instructor use a payment that arrived without a
//   right account number, by its M-Pesa code.
// - `lockChanged` and `loginAdded` tell each login when its gym locks.
// - `todaysWorkout` gives a client the name of today's workout and nothing
//   else, which is all they can see while the gym is locked.
import { createHash, timingSafeEqual } from 'node:crypto';
import { initializeApp } from 'firebase-admin/app';
import { getFirestore } from 'firebase-admin/firestore';
import { logger, setGlobalOptions } from 'firebase-functions';
import { onDocumentCreated, onDocumentWritten } from 'firebase-functions/firestore';
import { HttpsError, onCall, onRequest } from 'firebase-functions/https';
import { defineInt, defineSecret } from 'firebase-functions/params';
import { Billing, readPayment } from './billing.js';
import { todaysWorkoutName } from './workout.js';

setGlobalOptions({ region: 'africa-south1', maxInstances: 5 });

const monthlyKes = defineInt('MONTHLY_KES', {
  description: 'What a gym pays for one month, in whole shillings',
});
const freeDays = defineInt('FREE_DAYS', {
  default: 30,
  description: 'How many free days a new gym gets',
});
// Safaricom doesn't sign its calls. This hard-to-guess part of the address is
// what shows that a call comes from them.
const urlToken = defineSecret('PAYMENT_URL_TOKEN');

initializeApp();
const db = getFirestore();
const billing = () => new Billing(db, {
  monthlyCents: monthlyKes.value() * 100,
  freeDays: freeDays.value(),
});

const digest = (s) => createHash('sha256').update(s).digest();
const sameToken = (given) =>
  timingSafeEqual(digest(given), digest(urlToken.value().trim()));

export const paymentIn = onRequest({ secrets: [urlToken] }, async (req, res) => {
  const [token = '', step] = req.path.split('/').filter(Boolean);
  if (req.method !== 'POST' || !sameToken(token)) {
    res.status(404).end();
    return;
  }

  // Asked before the money moves, if Safaricom has switched this on.
  if (step === 'check') {
    const known = await billing().knows(req.body?.BillRefNumber);
    res.json(known
      ? { ResultCode: '0', ResultDesc: 'Accepted' }
      : { ResultCode: 'C2B00012', ResultDesc: 'Rejected' });
    return;
  }

  if (step !== 'confirm') {
    res.status(404).end();
    return;
  }
  const payment = readPayment(req.body);
  if (!payment) {
    logger.error('A payment call could not be read', {
      fields: Object.keys(req.body ?? {}),
    });
    res.status(400).end();
    return;
  }
  // If saving fails, this throws and answers 500, so the payment is never
  // acknowledged without being recorded.
  const result = await billing().receive(payment);
  const log = { code: payment.code, cents: payment.cents, gymId: result.gymId };
  if (result.repeated) logger.info('Payment already recorded', log);
  else if (result.gymId) logger.info('Payment received', log);
  else logger.warn('Payment has no matching account number', log);
  res.json({ ResultCode: 0, ResultDesc: 'Success' });
});

async function instructor(request) {
  const uid = request.auth?.uid;
  if (!uid) throw new HttpsError('unauthenticated', 'Log in first.');
  const user = (await db.doc(`users/${uid}`).get()).data();
  if (user?.gymId !== uid) {
    throw new HttpsError('permission-denied', 'Only an instructor can do this.');
  }
  return uid;
}

export const openBilling = onCall(async (request) => {
  await billing().open(await instructor(request));
  return {};
});

export const claimPayment = onCall(async (request) => {
  const gymId = await instructor(request);
  const code = String(request.data?.code ?? '').trim().toUpperCase();
  if (!/^[A-Z0-9]{8,12}$/.test(code)) {
    throw new HttpsError('invalid-argument', 'Enter the code from the M-Pesa message.');
  }
  const outcome = await billing().claim(gymId, code);
  switch (outcome) {
    case 'claimed': return {};
    case 'tooMany':
      throw new HttpsError('resource-exhausted', 'Too many tries. Try again tomorrow.');
    case 'noBilling':
      throw new HttpsError('failed-precondition', 'This gym has no account number yet.');
    default:
      throw new HttpsError('not-found', "That code doesn't match an unused payment.");
  }
});

// Runs for a payment and also when a date is corrected in the console.
export const lockChanged = onDocumentWritten(
  { document: 'billing/{gymId}', retry: true },
  (event) => billing().copyLock(event.params.gymId),
);

export const loginAdded = onDocumentCreated(
  { document: 'users/{uid}', retry: true },
  (event) => billing().copyLock(event.data.data().gymId, event.params.uid),
);

export const todaysWorkout = onCall(async (request) => {
  const uid = request.auth?.uid;
  if (!uid) throw new HttpsError('unauthenticated', 'Log in first.');
  const user = (await db.doc(`users/${uid}`).get()).data();
  if (!user?.clientId) {
    throw new HttpsError('permission-denied', 'Only a client can do this.');
  }
  return { name: await todaysWorkoutName(db, user.gymId, user.clientId, new Date()) };
});
