// Runs against local copies of Firestore, the logins and the videos. Needs
// Java. Run `npm test`.
import assert from 'node:assert/strict';
import { beforeEach, test } from 'node:test';
import { initializeApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { getFirestore } from 'firebase-admin/firestore';
import { getStorage } from 'firebase-admin/storage';
import { Accounts } from '../accounts.js';

const PROJECT = 'demo-gym-coach';
initializeApp({ projectId: PROJECT, storageBucket: `${PROJECT}.appspot.com` });
const db = getFirestore();
const auth = getAuth();
const bucket = getStorage().bucket();
const accounts = new Accounts(db, auth, bucket);

const paths = async () => {
  const found = [];
  const walk = async (collections) => {
    for (const c of collections) {
      for (const d of await c.listDocuments()) {
        if ((await d.get()).exists) found.push(d.path);
        await walk(await d.listCollections());
      }
    }
  };
  await walk(await db.listCollections());
  return found.sort();
};
const logins = async () => (await auth.listUsers()).users.map((u) => u.uid).sort();
const videos = async () => (await bucket.getFiles())[0].map((f) => f.name).sort();

/** One gym with two clients who have logins. */
async function addGym(coach, clients) {
  const gym = `gyms/${coach}`;
  const docs = {
    [gym]: { name: 'Gym' },
    [`users/${coach}`]: { gymId: coach, clientId: null },
    [`billing/${coach}`]: { account: `n-${coach}` },
    [`modules/${coach}`]: { assistantOn: true, officePaidUntil: new Date(9e12) },
    [`accounts/n-${coach}`]: { gymId: coach },
    [`prompts/p-${coach}`]: { gymId: coach },
    [`payments/m-${coach}`]: { gymId: coach, cents: 100, payer: 'Jane' },
    [`agentConnections/a-${coach}`]: { gymId: coach },
    [`agentCodes/o-${coach}`]: { gymId: coach },
    [`${gym}/exercises/squat`]: {},
    [`${gym}/plans/first`]: {},
    [`${gym}/staff/s-1`]: { name: 'Joy' },
    [`${gym}/cards/STAFF1`]: { holderType: 'staff', holderId: 's-1' },
    [`${gym}/visits/v-staff`]: { holderType: 'staff', holderId: 's-1' },
    [`${gym}/classes/k-1`]: { staffId: 's-1' },
    [`${gym}/membershipPlans/m-1`]: { name: 'Monthly' },
  };
  clients.forEach((name, i) => Object.assign(docs, {
    // A payment's id doesn't name the member, so it is easy to see it stay.
    [`${gym}/memberPayments/pay-${i}`]: { clientId: `c-${name}`, name, cents: 300000 },
  }));
  for (const name of clients) {
    Object.assign(docs, {
      [`users/${name}`]: { gymId: coach, clientId: `c-${name}`, inviteCode: `i-${name}` },
      [`users/${name}/phones/x`]: {},
      [`invites/i-${name}`]: { gymId: coach, clientId: `c-${name}`, usedBy: name },
      [`${gym}/clients/c-${name}`]: { injuries: 'Knee' },
      [`${gym}/foodPlans/c-${name}`]: {},
      [`${gym}/workouts/w-${name}`]: { clientId: `c-${name}` },
      [`${gym}/visits/v-${name}`]: { holderType: 'member', holderId: `c-${name}` },
      [`${gym}/cards/K-${name}`]: { holderType: 'member', holderId: `c-${name}` },
      [`${gym}/memberships/c-${name}`]: { clientId: `c-${name}` },
    });
  }
  await Promise.all(Object.entries(docs).map(([path, data]) => db.doc(path).set(data)));
  await Promise.all([coach, ...clients].map((uid) => auth.createUser({ uid })));
  await bucket.file(`${gym}/videos/squat/a.mp4`).save('x');
  for (const uid of [coach, ...clients]) {
    await bucket.file(`users/${uid}/motivations/m1/voice.m4a`).save('x');
  }
}

beforeEach(async () => {
  await fetch(
    `http://${process.env.FIRESTORE_EMULATOR_HOST}/emulator/v1/projects/${PROJECT}/databases/(default)/documents`,
    { method: 'DELETE' },
  );
  const old = await logins();
  if (old.length > 0) await auth.deleteUsers(old);
  await bucket.deleteFiles();
  await addGym('coach', ['amy', 'ben']);
});

test('a client takes only their own records with them', async () => {
  const before = await paths();
  await accounts.delete('amy');
  const gone = before.filter((p) => /amy/.test(p));
  assert.equal(gone.length, 9);
  assert.deepEqual(await paths(), before.filter((p) => !gone.includes(p)));
  // Her payment stays in the gym's books, without saying who paid.
  assert.deepEqual((await db.doc('gyms/coach/memberPayments/pay-0').get()).data(), { cents: 300000 });
  assert.equal((await db.doc('gyms/coach/memberPayments/pay-1').get()).data().name, 'ben');
  assert.deepEqual(await logins(), ['ben', 'coach']);
  assert.deepEqual(await videos(), [
    'gyms/coach/videos/squat/a.mp4',
    'users/ben/motivations/m1/voice.m4a',
    'users/coach/motivations/m1/voice.m4a',
  ]);
});

test('an instructor takes the whole gym, and no other gym', async () => {
  await addGym('rival', ['cat']);
  const rivals = (await paths()).filter((p) => /rival|cat/.test(p));
  await accounts.delete('coach');
  assert.deepEqual(await paths(), [...rivals, 'payments/m-coach'].sort());
  const payment = (await db.doc('payments/m-coach').get()).data();
  assert.deepEqual(payment, { gymId: 'coach', cents: 100 });
  // The clients keep their logins and can join another gym.
  assert.deepEqual(await logins(), ['amy', 'ben', 'cat', 'rival']);
  // The clients' own recordings stay with their logins.
  assert.deepEqual(await videos(), [
    'gyms/rival/videos/squat/a.mp4',
    'users/amy/motivations/m1/voice.m4a',
    'users/ben/motivations/m1/voice.m4a',
    'users/cat/motivations/m1/voice.m4a',
    'users/rival/motivations/m1/voice.m4a',
  ]);
});

test('a deletion that stopped halfway can be finished', async () => {
  await db.recursiveDelete(db.doc('users/coach'));
  await accounts.delete('coach');
  assert.deepEqual(await paths(), ['payments/m-coach']);
  assert.deepEqual(await logins(), ['amy', 'ben']);
  await accounts.delete('coach');
});

test('a login that never joined a gym can be deleted', async () => {
  await auth.createUser({ uid: 'new' });
  const before = await paths();
  await accounts.delete('new');
  assert.deepEqual(await paths(), before);
  assert.deepEqual(await logins(), ['amy', 'ben', 'coach']);
});
