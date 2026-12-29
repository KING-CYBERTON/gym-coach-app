// The monthly fee a gym pays to use the app, and what is left when it is late.
//
// - `paymentIn` is the web address Safaricom calls when money reaches the
//   Paybill or Till.
// - `openBilling` gives a gym its account number and free days, and returns the
//   price.
// - `startPayment` sends the M-Pesa PIN prompt for the billing website, for
//   the monthly fee or for an add-on such as the Claude assistant.
// - `claimPayment` lets an instructor use a payment that arrived without a
//   right account number, by its M-Pesa code.
// - `findMissedPayments` asks Safaricom for payments it never reported.
// - `paymentChanged` takes back a payment marked as reversed.
// - `lockChanged` and `loginAdded` tell each login when its gym locks.
// - `todaysWorkout` gives a client the name of today's workout and nothing
//   else, which is all they can see while the gym is locked.
import { createHash, timingSafeEqual } from 'node:crypto';
import { initializeApp } from 'firebase-admin/app';
import { getFirestore } from 'firebase-admin/firestore';
import { logger, setGlobalOptions } from 'firebase-functions';
import { onDocumentCreated, onDocumentUpdated, onDocumentWritten } from 'firebase-functions/firestore';
import { HttpsError, onCall, onRequest } from 'firebase-functions/https';
import { defineInt, defineSecret, defineString, projectID } from 'firebase-functions/params';
import { onSchedule } from 'firebase-functions/scheduler';
import { Billing, cleanPhone, findMissed, readPayment, readPromptResult } from './billing.js';
import { Daraja } from './daraja.js';
import { todaysWorkoutName } from './workout.js';

setGlobalOptions({ region: 'africa-south1', maxInstances: 5 });

const monthlyKes = defineInt('MONTHLY_KES', {
  description: 'What a gym pays for one month, in whole shillings',
});
// 0 keeps the Claude assistant off the billing website and out of the app.
const assistantKes = defineInt('ASSISTANT_KES', {
  default: 0,
  description: 'What the Claude assistant costs a gym each month, in whole shillings. 0 while it is not for sale',
});
const freeDays = defineInt('FREE_DAYS', {
  default: 14,
  description: 'How many free days a new gym gets',
});
const shortCode = defineString('MPESA_SHORT_CODE', {
  default: '',
  description: 'The Paybill or Till. Leave empty until there is one',
});
const mpesaWhere = defineString('MPESA_WHERE', {
  default: 'sandbox',
  description: 'sandbox or production',
});
const mpesaKey = defineSecret('MPESA_CONSUMER_KEY');
const mpesaSecret = defineSecret('MPESA_CONSUMER_SECRET');
const mpesaPasskey = defineSecret('MPESA_PASSKEY');
const daraja = () => new Daraja({
  where: mpesaWhere.value(),
  key: mpesaKey.value().trim(),
  secret: mpesaSecret.value().trim(),
});
// Safaricom doesn't sign its calls. This hard-to-guess part of the address is
// what shows that a call comes from them.
const urlToken = defineSecret('PAYMENT_URL_TOKEN');

initializeApp();
const db = getFirestore();
const billing = () => new Billing(db, {
  monthlyCents: monthlyKes.value() * 100,
  freeDays: freeDays.value(),
  assistantCents: assistantKes.value() * 100,
});

const digest = (s) => createHash('sha256').update(s).digest();
const sameToken = (given) =>
  timingSafeEqual(digest(given), digest(urlToken.value().trim()));

export const paymentIn = onRequest({ secrets: [urlToken] }, async (req, res) => {
  const [token = '', step, id] = req.path.split('/').filter(Boolean);
  if (req.method !== 'POST' || !sameToken(token)) {
    res.status(404).end();
    return;
  }

  // Asked before the money moves, if Safaricom has switched this on.
  if (step === 'check') {
    const accepted = await billing().accepts(req.body?.BillRefNumber);
    res.json(accepted
      ? { ResultCode: '0', ResultDesc: 'Accepted' }
      : { ResultCode: 'C2B00012', ResultDesc: 'Rejected' });
    return;
  }

  // How a PIN prompt from the billing website ended.
  if (step === 'prompt' && /^[0-9a-f]{24}$/.test(id ?? '')) {
    const result = readPromptResult(req.body);
    if (!result) {
      logger.error('A prompt result could not be read', { id });
      res.status(400).end();
      return;
    }
    if (!result.paid) {
      await billing().promptFailed(id, result.reason);
    } else {
      const { code } = result.payment;
      if (await billing().promptPaid(id, result.payment)) {
        logger.info('Prompt paid', { id, code });
      } else {
        logger.error('A payment came for a prompt that was never sent', { id, code });
      }
    }
    res.json({ ResultCode: 0, ResultDesc: 'Success' });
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
  if (result.notOurs) {
    // Nothing about it is kept, not even its code.
    logger.info('A payment that is not for Gym Coach');
    res.json({ ResultCode: 0, ResultDesc: 'Success' });
    return;
  }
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
  return { monthlyCents: monthlyKes.value() * 100, assistantCents: assistantKes.value() * 100 };
});

export const startPayment = onCall(
  { secrets: [mpesaKey, mpesaSecret, mpesaPasskey, urlToken] },
  async (request) => {
    const gymId = await instructor(request);
    const phone = cleanPhone(request.data?.phone);
    if (!phone) {
      throw new HttpsError('invalid-argument', 'Enter a Safaricom number, like 0712 345 678.');
    }
    if (!shortCode.value()) {
      throw new HttpsError('failed-precondition', 'M-Pesa payments are not switched on yet.');
    }
    const asked = request.data?.module;
    if (asked !== undefined && asked !== null && asked !== 'assistant') {
      throw new HttpsError('invalid-argument', 'There is no such add-on.');
    }
    const prompt = await billing().startPrompt(gymId, asked ?? null);
    switch (prompt.refused) {
      case 'tooSoon':
        throw new HttpsError('resource-exhausted', 'Wait a minute before asking for another prompt.');
      case 'tooMany':
        throw new HttpsError('resource-exhausted', 'Too many tries today. Try again tomorrow.');
      case 'noBilling':
        throw new HttpsError('failed-precondition', 'This gym has no account number yet.');
      case 'notForSale':
        throw new HttpsError('failed-precondition', "The Claude assistant isn't for sale yet.");
    }
    const token = urlToken.value().trim();
    try {
      await daraja().askForPin({
        shortCode: shortCode.value(),
        passkey: mpesaPasskey.value().trim(),
        phone,
        shillings: prompt.shillings,
        account: prompt.account,
        address: `https://africa-south1-${projectID.value()}.cloudfunctions.net/paymentIn/${token}/prompt/${prompt.id}`,
      });
    } catch (e) {
      logger.error('A prompt could not be sent', { id: prompt.id, problem: e.message });
      await billing().promptFailed(prompt.id, 'notSent');
      throw new HttpsError('unavailable', "M-Pesa didn't accept the request. Try again in a minute.");
    }
    return { id: prompt.id };
  },
);

// Not on the website while instructors pay only by prompt.
export const claimPayment = onCall(async (request) => {
  const gymId = await instructor(request);
  const code = String(request.data?.code ?? '').trim().toUpperCase();
  if (!/^[A-Z0-9]{8,12}$/.test(code)) {
    throw new HttpsError('invalid-argument', 'Enter the code from the M-Pesa message.');
  }
  const outcome = await billing().claim(gymId, code);
  switch (outcome) {
    case 'claimed': return {};
    case 'counted':
      throw new HttpsError('already-exists', 'That payment is already counted for your gym.');
    case 'tooMany':
      throw new HttpsError('resource-exhausted', 'Too many tries. Try again tomorrow.');
    case 'noBilling':
      throw new HttpsError('failed-precondition', 'This gym has no account number yet.');
    default:
      throw new HttpsError('not-found', "We can't find an unused payment with that code. Check the code. If you've just paid, it can take a few hours to show here.");
  }
});

// Safaricom's list goes back 48 hours, so each payment is looked for several
// times. In Belgium because the timer may not be offered in Johannesburg.
export const findMissedPayments = onSchedule(
  {
    schedule: 'every 1 hours',
    region: 'europe-west1',
    secrets: [mpesaKey, mpesaSecret],
    maxInstances: 1,
  },
  async () => {
    if (!shortCode.value()) {
      logger.info('No Paybill or Till yet');
      return;
    }
    const missed = await findMissed(daraja(), billing(), shortCode.value(), new Date());
    logger.info(`Safaricom listed ${missed.found} payments, ${missed.codes.length} of them new for Gym Coach`);
    if (missed.unread > 0) {
      logger.error('Some of Safaricom\'s payments could not be read', { count: missed.unread });
    }
    if (missed.codes.length > 0) logger.warn('Added payments that were never reported', missed);
  },
);

// To take back a payment Safaricom reversed, add `reversed: true` to it in the
// Firebase console.
export const paymentChanged = onDocumentUpdated(
  { document: 'payments/{code}', retry: true },
  async (event) => {
    if (event.data.after.data().reversed !== true) return;
    if (await billing().takeBack(event.params.code)) {
      logger.warn('Payment taken back', { code: event.params.code });
    }
  },
);

// Runs for a payment and also when a date is corrected in the console.
export const lockChanged = onDocumentWritten(
  { document: 'billing/{gymId}', retry: true },
  (event) => billing().copyLock(event.params.gymId),
);

export const loginAdded = onDocumentCreated(
  { document: 'users/{uid}', retry: true },
  async (event) => {
    // The login can be deleted before this runs.
    const gymId = event.data?.data()?.gymId;
    if (gymId) await billing().copyLock(gymId, event.params.uid);
  },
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
