// Runs against a local copy of Firestore, with a made-up message service.
// Needs Java. Run `npm test`.
import assert from 'node:assert/strict';
import { beforeEach, test } from 'node:test';
import { initializeApp } from 'firebase-admin/app';
import { getFirestore, Timestamp } from 'firebase-admin/firestore';
import { Alerts, newExercises, newPlanFor, QUIET_MINUTES } from '../alerts.js';

const PROJECT = 'demo-gym-coach';
initializeApp({ projectId: PROJECT });
const db = getFirestore();

let now;
let sentTo;
let gone;
const messaging = {
  async sendEachForMulticast({ fids }) {
    sentTo.push(...fids);
    const responses = fids.map((f) => (gone.has(f)
      ? { success: false, error: { code: 'messaging/installation-id-not-registered' } }
      : { success: true }));
    return { responses, successCount: responses.filter((r) => r.success).length };
  },
};
const alerts = new Alerts(db, messaging, () => now);

beforeEach(async () => {
  await fetch(
    `http://${process.env.FIRESTORE_EMULATOR_HOST}/emulator/v1/projects/${PROJECT}/databases/(default)/documents`,
    { method: 'DELETE' },
  );
  now = new Date('2026-12-22T12:00:00Z');
  sentTo = [];
  gone = new Set();
  await db.doc('users/amy').set({ gymId: 'coach', clientId: 'c-amy' });
  await db.doc('users/amy/phones/amy-1').set({});
  await db.doc('users/amy/phones/amy-2').set({});
  await db.doc('users/ben').set({ gymId: 'coach', clientId: 'c-ben' });
  await db.doc('users/ben/phones/ben-1').set({});
  await db.doc('users/other').set({ gymId: 'rival', clientId: 'c-amy' });
  await db.doc('users/other/phones/other-1').set({});
  await db.doc('gyms/coach/clients/c-amy').set({ planId: 'p1' });
  await db.doc('gyms/coach/clients/c-ben').set({ planId: 'p2' });
});

test('only changes to the workouts count', () => {
  const client = { planId: 'p1', overrides: { a: { sets: 3 } }, paidUntil: 1 };
  assert.equal(newPlanFor(client, { ...client, paidUntil: 2, unlocked: ['x'] }), false);
  assert.equal(newPlanFor(client, { ...client, planId: 'p2' }), true);
  assert.equal(newPlanFor(client, { ...client, overrides: { a: { sets: 4 } } }), true);
  const plan = { name: 'A', days: [{ items: [1] }] };
  assert.equal(newExercises(plan, { ...plan, name: 'B' }), false);
  assert.equal(newExercises(plan, { ...plan, days: [{ items: [1, 2] }] }), true);
});

test('tells every phone of that client, and nobody else', async () => {
  assert.equal(await alerts.tell('coach', 'c-amy'), 2);
  assert.deepEqual(sentTo.sort(), ['amy-1', 'amy-2']);
});

test('a changed plan tells the clients who are on it', async () => {
  await alerts.planChanged('coach', 'p2');
  assert.deepEqual(sentTo, ['ben-1']);
});

test('many edits in a row are one alert', async () => {
  await alerts.tell('coach', 'c-ben');
  now = new Date(now.getTime() + (QUIET_MINUTES - 1) * 60000);
  await alerts.tell('coach', 'c-ben');
  assert.equal(sentTo.length, 1);
  now = new Date(now.getTime() + 60000);
  await alerts.tell('coach', 'c-ben');
  assert.equal(sentTo.length, 2);
});

test('nothing is sent while the gym is locked', async () => {
  await db.doc('users/ben').update({ gymLocksAt: Timestamp.fromDate(new Date('2026-12-22T11:00:00Z')) });
  assert.equal(await alerts.tell('coach', 'c-ben'), 0);
  assert.deepEqual(sentTo, []);
});

test('a phone without the app is forgotten', async () => {
  gone.add('amy-1');
  assert.equal(await alerts.tell('coach', 'c-amy'), 1);
  const left = await db.collection('users/amy/phones').get();
  assert.deepEqual(left.docs.map((d) => d.id), ['amy-2']);
});
