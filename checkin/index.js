// Check-ins from the Gym Coach app, for gyms that use the web office. Kept
// apart from `functions/`, so it never touches the monthly fee.
import { initializeApp } from 'firebase-admin/app';
import { getFirestore } from 'firebase-admin/firestore';
import { HttpsError, onCall } from 'firebase-functions/https';
import { CheckIns, CheckInProblem } from './checkin.js';

initializeApp();
const db = getFirestore();
const ms = (v) => (v && typeof v.toMillis === 'function' ? v.toMillis() : v);

// Timestamps come back as numbers, as the office saves its own times.
const store = {
  async get(path) {
    const data = (await db.doc(path).get()).data();
    return data && Object.fromEntries(Object.entries(data).map(([k, v]) => [k, ms(v)]));
  },
  set: (path, data) => db.doc(path).set(data),
  update: (path, data) => db.doc(path).update(data),
  add: (coll, data) => db.collection(coll).add(data),
  async openVisits(gymId, clientId) {
    const found = await db.collection(`gyms/${gymId}/visits`)
      .where('holderType', '==', 'member').where('holderId', '==', clientId).where('outAt', '==', null).get();
    return found.docs.map((d) => d.data());
  },
};

export const memberCheckIn = onCall({ region: 'africa-south1', maxInstances: 10 }, async ({ auth, data }) => {
  if (!auth) throw new HttpsError('unauthenticated', 'Log in first.');
  const work = new CheckIns(store);
  try {
    if (data?.action === 'options') return await work.options(auth.uid);
    if (data?.action === 'sendCode') return await work.sendCode(auth.uid, auth.token.email);
    return await work.checkIn(auth.uid, data ?? {});
  } catch (e) {
    if (e instanceof CheckInProblem) throw new HttpsError('failed-precondition', e.message);
    throw e;
  }
});
