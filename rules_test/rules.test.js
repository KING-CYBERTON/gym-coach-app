// Checks firestore.rules and storage.rules: who can open and change what.
// Needs Java. Run `npm install`, then `npm test`.
import { readFileSync } from 'node:fs';
import { after, before, beforeEach, test } from 'node:test';
import {
  assertFails as no,
  assertSucceeds as yes,
  initializeTestEnvironment,
} from '@firebase/rules-unit-testing';
import {
  collection, deleteDoc, doc, getDoc, getDocs, query, serverTimestamp, setDoc, updateDoc,
  where, writeBatch,
} from 'firebase/firestore';
import {
  deleteObject, getBytes, getDownloadURL, listAll, ref, uploadBytes,
} from 'firebase/storage';

let env;
const as = (uid) => env.authenticatedContext(uid).firestore();

before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'demo-gym-coach',
    firestore: { rules: readFileSync('../firestore.rules', 'utf8') },
    storage: { rules: readFileSync('../storage.rules', 'utf8') },
  });
});
after(() => env.cleanup());

// Coach's gym has Amy, who has a login, and Ben, who has an unused code.
beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (c) => {
    const db = c.firestore();
    const put = (path, data) => setDoc(doc(db, path), data);
    await put('users/coach', { gymId: 'coach', clientId: null });
    await put('users/rival', { gymId: 'rival', clientId: null });
    await put('users/amy', { gymId: 'coach', clientId: 'c-amy', inviteCode: 'AMYAMYAA' });
    await put('gyms/coach', { name: 'Gym' });
    await put('gyms/coach/plans/p1', { id: 'p1' });
    await put('gyms/coach/exercises/e1', { id: 'e1' });
    await put('gyms/coach/clients/c-amy', { id: 'c-amy', injuries: 'knee', unlocked: ['e1'],
      paidUntil: Date.now() + 86400000 });
    await put('gyms/coach/clients/c-ben', { id: 'c-ben', injuries: 'back' });
    await put('gyms/coach/workouts/w-amy', workout('w-amy', 'c-amy'));
    await put('gyms/coach/workouts/w-ben', workout('w-ben', 'c-ben'));
    await put('gyms/coach/foodPlans/c-amy', { id: 'c-amy', calories: 1800 });
    await put('gyms/coach/foodPlans/c-ben', { id: 'c-ben', calories: 2400 });
    await put('invites/AMYAMYAA', { gymId: 'coach', clientId: 'c-amy', usedBy: 'amy' });
    await put('invites/BENBENBB', { gymId: 'coach', clientId: 'c-ben', usedBy: null });
  });
});

const workout = (id, clientId) => ({
  id, clientId, planId: 'p1', startedAt: '2026-12-22T15:00:00.000Z',
  items: [], current: 0, restUntil: null, finishedAt: null,
});

const join = (db, uid, code, clientId, gymId = 'coach') => {
  const b = writeBatch(db);
  b.update(doc(db, 'invites', code), { usedBy: uid });
  b.set(doc(db, 'users', uid), { gymId, clientId, inviteCode: code });
  return b.commit();
};

test('without a login nothing opens', async () => {
  const db = env.unauthenticatedContext().firestore();
  await no(getDoc(doc(db, 'gyms/coach')));
  await no(getDoc(doc(db, 'gyms/coach/clients/c-amy')));
  await no(getDoc(doc(db, 'invites/BENBENBB')));
});

test('anyone reads the lowest app version, and nobody changes it', async () => {
  await env.withSecurityRulesDisabled((c) =>
    setDoc(doc(c.firestore(), 'appConfig/android'), { minimumBuild: 120 }));
  const guest = env.unauthenticatedContext().firestore();
  await yes(getDoc(doc(guest, 'appConfig/android')));
  await no(setDoc(doc(guest, 'appConfig/android'), { minimumBuild: 1 }));
  await no(setDoc(doc(as('coach'), 'appConfig/android'), { minimumBuild: 1 }));
  await no(getDocs(collection(guest, 'appConfig')));
});

test('an instructor runs their own gym and no other', async () => {
  await yes(getDocs(collection(as('coach'), 'gyms/coach/clients')));
  await yes(setDoc(doc(as('coach'), 'gyms/coach/clients/new'), { id: 'new' }));
  await yes(deleteDoc(doc(as('coach'), 'gyms/coach/workouts/w-ben')));
  await no(getDocs(collection(as('rival'), 'gyms/coach/clients')));
  await no(getDocs(collection(as('rival'), 'gyms/coach/plans')));
  await no(setDoc(doc(as('rival'), 'gyms/coach/plans/p1'), { id: 'p1' }));
});

test('a client reads their own details and workouts, not other people\'s', async () => {
  const db = as('amy');
  await yes(getDoc(doc(db, 'gyms/coach/clients/c-amy')));
  await yes(getDocs(collection(db, 'gyms/coach/plans')));
  await yes(getDocs(collection(db, 'gyms/coach/exercises')));
  const all = collection(db, 'gyms/coach/workouts');
  await yes(getDocs(query(all, where('clientId', '==', 'c-amy'))));
  await no(getDocs(all));
  await no(getDocs(query(all, where('clientId', '==', 'c-ben'))));
  await no(getDoc(doc(db, 'gyms/coach/clients/c-ben')));
  await no(getDocs(collection(db, 'gyms/coach/clients')));
});

test('a client reads their own food plan but can\'t change it', async () => {
  const db = as('amy');
  await yes(getDoc(doc(db, 'gyms/coach/foodPlans/c-amy')));
  await no(getDoc(doc(db, 'gyms/coach/foodPlans/c-ben')));
  await no(getDocs(collection(db, 'gyms/coach/foodPlans')));
  await no(updateDoc(doc(db, 'gyms/coach/foodPlans/c-amy'), { calories: 9000 }));
  await yes(setDoc(doc(as('coach'), 'gyms/coach/foodPlans/c-amy'), { id: 'c-amy' }));
  await no(getDoc(doc(as('rival'), 'gyms/coach/foodPlans/c-amy')));
});

test('a client records their own sets and changes nothing else', async () => {
  const db = as('amy');
  const mine = doc(db, 'gyms/coach/workouts/w-amy');
  await yes(updateDoc(mine, { current: 1, items: [{ done: 1 }] }));
  await yes(setDoc(doc(db, 'gyms/coach/workouts/new'), workout('new', 'c-amy')));
  await no(updateDoc(mine, { clientId: 'c-ben' }));
  await no(deleteDoc(mine));
  await no(updateDoc(doc(db, 'gyms/coach/workouts/w-ben'), { current: 1 }));
  await no(setDoc(doc(db, 'gyms/coach/workouts/x'), workout('x', 'c-ben')));
  await no(updateDoc(doc(db, 'gyms/coach/clients/c-amy'), { injuries: '' }));
  await no(setDoc(doc(db, 'gyms/coach/plans/p1'), { id: 'p1' }));
});

test('a code opens the account of the client it was made for, once', async () => {
  await yes(getDoc(doc(as('ben'), 'invites/BENBENBB')));
  await no(getDocs(collection(as('ben'), 'invites')));
  await no(join(as('ben'), 'ben', 'BENBENBB', 'c-amy'));
  await no(join(as('ben'), 'ben', 'BENBENBB', 'c-ben', 'rival'));
  await yes(join(as('ben'), 'ben', 'BENBENBB', 'c-ben'));
  await no(join(as('eve'), 'eve', 'BENBENBB', 'c-ben'));
  await no(join(as('eve'), 'eve', 'AMYAMYAA', 'c-amy'));
});

test('nobody becomes a client without using up a code', async () => {
  const db = as('eve');
  await no(setDoc(doc(db, 'users/eve'), { gymId: 'coach', clientId: 'c-ben', inviteCode: 'BENBENBB' }));
  await no(setDoc(doc(db, 'users/eve'), { gymId: 'coach', clientId: 'c-ben' }));
  await no(updateDoc(doc(db, 'invites/BENBENBB'), { usedBy: 'eve' }));
});

test('a login\'s role can\'t be invented, changed or read by others', async () => {
  await yes(setDoc(doc(as('new'), 'users/new'), { gymId: 'new', clientId: null }));
  await no(setDoc(doc(as('eve'), 'users/eve'), { gymId: 'coach', clientId: null }));
  await no(updateDoc(doc(as('amy'), 'users/amy'), { clientId: 'c-ben' }));
  await no(getDoc(doc(as('amy'), 'users/coach')));
});

test('only the gym\'s instructor makes and deletes its codes', async () => {
  const code = { gymId: 'coach', clientId: 'c-amy', usedBy: null };
  await yes(setDoc(doc(as('coach'), 'invites/NEWCODEE'), code));
  await no(setDoc(doc(as('amy'), 'invites/OTHERCOD'), code));
  await no(deleteDoc(doc(as('rival'), 'invites/BENBENBB')));
  await yes(deleteDoc(doc(as('coach'), 'invites/BENBENBB')));
});

const video = (uid, path) => ref(
  (uid ? env.authenticatedContext(uid) : env.unauthenticatedContext()).storage(), path);
const clip = new Uint8Array([1, 2, 3]);
const mp4 = { contentType: 'video/mp4' };

test('a video opens only for clients whose plan has reached the exercise', async () => {
  const e1 = 'gyms/coach/videos/e1/a';
  const e2 = 'gyms/coach/videos/e2/a';
  await yes(uploadBytes(video('coach', e1), clip, mp4));
  await yes(uploadBytes(video('coach', e2), clip, mp4));
  await yes(getDownloadURL(video('coach', e2)));
  await yes(getDownloadURL(video('amy', e1)));
  await no(getDownloadURL(video('amy', e2)));
  await no(getDownloadURL(video('rival', e1)));
  await no(getDownloadURL(video('stranger', e1)));
  await no(getDownloadURL(video(null, e1)));
  await no(listAll(video('amy', 'gyms/coach/videos/e2')));
});

test('videos close when the paid month runs out', async () => {
  const path = 'gyms/coach/videos/e1/a';
  await yes(uploadBytes(video('coach', path), clip, mp4));
  const pay = (paidUntil) => updateDoc(
    doc(as('coach'), 'gyms/coach/clients/c-amy'), { paidUntil });
  await yes(getBytes(video('amy', path)));
  await yes(pay(Date.now() - 1000));
  await no(getBytes(video('amy', path)));
  await yes(pay(null));
  await no(getBytes(video('amy', path)));
  await yes(getBytes(video('coach', path)));
});

test('only the instructor adds and removes videos', async () => {
  const path = 'gyms/coach/videos/e1/b';
  await no(uploadBytes(video('amy', path), clip, mp4));
  await no(uploadBytes(video('rival', path), clip, mp4));
  await no(uploadBytes(video('coach', path), clip, { contentType: 'text/html' }));
  await yes(uploadBytes(video('coach', path), clip, mp4));
  await no(deleteObject(video('amy', path)));
  await yes(deleteObject(video('coach', path)));
});

test('a member\'s motivation copies open only for their own login', async () => {
  const path = 'users/amy/motivations/m1/voice.m4a';
  const voice = { contentType: 'audio/mp4' };
  await yes(uploadBytes(video('amy', path), clip, voice));
  await yes(uploadBytes(video('amy', 'users/amy/motivations/m2/words.txt'), clip,
    { contentType: 'text/plain; charset=utf-8' }));
  await yes(getBytes(video('amy', path)));
  await yes(listAll(video('amy', 'users/amy/motivations')));
  // Not their instructor, another member or a stranger.
  for (const other of ['coach', 'rival', 'stranger', null]) {
    await no(getBytes(video(other, path)));
    await no(listAll(video(other, 'users/amy/motivations')));
    await no(uploadBytes(video(other, 'users/amy/motivations/m3/voice.m4a'), clip, voice));
    await no(deleteObject(video(other, path)));
  }
  await no(uploadBytes(video('amy', 'users/amy/motivations/m4/page.html'), clip,
    { contentType: 'text/html' }));
  await no(uploadBytes(video('amy', 'users/amy/other/a.m4a'), clip, voice));
  await yes(deleteObject(video('amy', path)));
});

test('a client cannot unlock a video for themselves', async () => {
  await no(updateDoc(doc(as('amy'), 'gyms/coach/clients/c-amy'), { unlocked: ['e1', 'e2'] }));
  await no(updateDoc(doc(as('amy'), 'gyms/coach/clients/c-amy'), { paidUntil: 9e15 }));
});

const fee = (locksAt) => env.withSecurityRulesDisabled(async (c) => {
  const at = new Date(locksAt);
  await setDoc(doc(c.firestore(), 'billing/coach'), { locksAt: at });
  for (const uid of ['coach', 'amy']) {
    await updateDoc(doc(c.firestore(), 'users', uid), { gymLocksAt: at });
  }
});

test('a late monthly fee closes the gym to everyone in it, until it is paid', async () => {
  const [coach, amy] = [as('coach'), as('amy')];
  const own = (name) => query(collection(amy, `gyms/coach/${name}`), where('clientId', '==', 'c-amy'));
  const everything = () => [
    getDocs(collection(coach, 'gyms/coach/clients')),
    getDocs(collection(coach, 'gyms/coach/workouts')),
    getDoc(doc(coach, 'gyms/coach/foodPlans/c-amy')),
    updateDoc(doc(coach, 'gyms/coach/clients/c-amy'), { injuries: '' }),
    setDoc(doc(coach, 'gyms/coach/plans/p2'), { id: 'p2' }),
    updateDoc(doc(coach, 'gyms/coach'), { name: 'New' }),
    getDocs(collection(amy, 'gyms/coach/plans')),
    getDocs(collection(amy, 'gyms/coach/exercises')),
    getDoc(doc(amy, 'gyms/coach/clients/c-amy')),
    getDoc(doc(amy, 'gyms/coach/foodPlans/c-amy')),
    getDocs(own('workouts')),
    updateDoc(doc(amy, 'gyms/coach/workouts/w-amy'), { current: 1 }),
  ];
  await fee(Date.now() + 60000);
  await Promise.all(everything().map(yes));
  await fee(Date.now() - 60000);
  await Promise.all(everything().map(no));
  await no(deleteDoc(doc(coach, 'gyms/coach/plans/p1')));
  await no(deleteDoc(doc(coach, 'invites/BENBENBB')));
  // What the locked screens need.
  await yes(getDoc(doc(coach, 'gyms/coach')));
  await yes(getDoc(doc(coach, 'billing/coach')));
  await yes(getDoc(doc(amy, 'users/amy')));
  // Another gym is not affected.
  await yes(setDoc(doc(as('rival'), 'gyms/rival/plans/p1'), { id: 'p1' }));
  await fee(Date.now() + 60000);
  await Promise.all(everything().map(yes));
});

test('a late monthly fee closes the videos', async () => {
  const path = 'gyms/coach/videos/e1/a';
  const open = () => [
    uploadBytes(video('coach', `${path}${Math.random()}`), clip, mp4),
    getBytes(video('coach', path)),
    getBytes(video('amy', path)),
  ];
  await yes(uploadBytes(video('coach', path), clip, mp4));
  await fee(Date.now() + 60000);
  await Promise.all(open().map(yes));
  await fee(Date.now() - 60000);
  await Promise.all(open().map(no));
  await no(deleteObject(video('coach', path)));
});

test('nobody can move their own lock date', async () => {
  await fee(Date.now() - 60000);
  await no(updateDoc(doc(as('amy'), 'users/amy'), { gymLocksAt: new Date(9e12) }));
  await no(updateDoc(doc(as('coach'), 'users/coach'), { gymLocksAt: new Date(9e12) }));
  await no(setDoc(doc(as('new'), 'users/new'),
    { gymId: 'new', clientId: null, gymLocksAt: new Date(9e12) }));
});

test('an instructor sees their own fee and cannot change it', async () => {
  await env.withSecurityRulesDisabled((c) =>
    setDoc(doc(c.firestore(), 'billing/coach'), { locksAt: new Date(0) }));
  await yes(getDoc(doc(as('coach'), 'billing/coach')));
  await no(getDoc(doc(as('rival'), 'billing/coach')));
  await no(getDoc(doc(as('amy'), 'billing/coach')));
  await no(setDoc(doc(as('coach'), 'billing/coach'), { locksAt: new Date(9e12) }));
  await no(deleteDoc(doc(as('coach'), 'billing/coach')));
  await no(getDoc(doc(as('coach'), 'payments/TLM0000001')));
  await no(setDoc(doc(as('coach'), 'accounts/123456'), { gymId: 'coach' }));
});

test('people add and remove only their own phones, and nobody reads them', async () => {
  const at = serverTimestamp();
  await yes(setDoc(doc(as('amy'), 'users/amy/phones/a'), { at }));
  await no(setDoc(doc(as('amy'), 'users/amy/phones/b'), { at, note: 'x' }));
  await no(setDoc(doc(as('amy'), 'users/coach/phones/a'), { at }));
  await no(getDoc(doc(as('coach'), 'users/amy/phones/a')));
  await no(deleteDoc(doc(as('coach'), 'users/amy/phones/a')));
  await yes(deleteDoc(doc(as('amy'), 'users/amy/phones/a')));
});

test('only the instructor who asked for a PIN prompt can watch it', async () => {
  await env.withSecurityRulesDisabled((c) =>
    setDoc(doc(c.firestore(), 'prompts/x'), { gymId: 'coach', status: 'waiting' }));
  await yes(getDoc(doc(as('coach'), 'prompts/x')));
  await no(getDoc(doc(as('rival'), 'prompts/x')));
  await no(getDoc(doc(as('amy'), 'prompts/x')));
  await no(updateDoc(doc(as('coach'), 'prompts/x'), { status: 'paid' }));
});

test('only the instructor sees the add-ons, and switches one on only once paid', async () => {
  const day = 86400000;
  await env.withSecurityRulesDisabled((c) => setDoc(doc(c.firestore(), 'modules/coach'), {
    assistantOn: false, assistantPaidUntil: new Date(Date.now() + day), assistantCreditCents: 0,
  }));
  const coach = as('coach');
  await yes(getDoc(doc(coach, 'modules/coach')));
  await no(getDoc(doc(as('rival'), 'modules/coach')));
  await no(getDoc(doc(as('amy'), 'modules/coach')));
  await yes(updateDoc(doc(coach, 'modules/coach'), { assistantOn: true }));
  await yes(updateDoc(doc(coach, 'modules/coach'), { assistantOn: false }));
  await no(updateDoc(doc(coach, 'modules/coach'), { assistantOn: 'yes' }));
  await no(updateDoc(doc(coach, 'modules/coach'), { assistantPaidUntil: new Date(9e12) }));
  await no(updateDoc(doc(as('rival'), 'modules/coach'), { assistantOn: true }));
  await no(setDoc(doc(as('rival'), 'modules/rival'), { assistantOn: true, assistantPaidUntil: new Date(9e12) }));
  await no(deleteDoc(doc(coach, 'modules/coach')));

  // Not paid for, or no longer: it can't be switched on, only off.
  await env.withSecurityRulesDisabled((c) => updateDoc(doc(c.firestore(), 'modules/coach'), {
    assistantOn: true, assistantPaidUntil: new Date(Date.now() - day),
  }));
  await yes(updateDoc(doc(coach, 'modules/coach'), { assistantOn: false }));
  await no(updateDoc(doc(coach, 'modules/coach'), { assistantOn: true }));
});

// FitOffice (erp-site/) is a paid add-on, open while `officePaidUntil` is ahead.
const office = (until) => env.withSecurityRulesDisabled((c) =>
  setDoc(doc(c.firestore(), 'modules/coach'), { officePaidUntil: new Date(until) }, { merge: true }));
const OFFICE = ['staff', 'cards', 'visits', 'classes', 'membershipPlans', 'memberships', 'memberPayments', 'officeSettings'];

test('the office\u2019s records stay closed until the add-on is paid for', async () => {
  const coach = as('coach');
  const visit = { id: 'v1', holderType: 'member', holderId: 'c-amy', inAt: Date.now(), outAt: null };
  await Promise.all(OFFICE.map((name) => no(getDocs(collection(coach, `gyms/coach/${name}`)))));
  await no(setDoc(doc(coach, 'gyms/coach/visits/v1'), visit));
  await office(Date.now() + 60000);
  await Promise.all(OFFICE.map((name) => yes(getDocs(collection(coach, `gyms/coach/${name}`)))));
  await yes(setDoc(doc(coach, 'gyms/coach/visits/v1'), visit));
  await yes(updateDoc(doc(coach, 'gyms/coach/visits/v1'), { outAt: Date.now() }));
  await yes(setDoc(doc(coach, 'gyms/coach/cards/04A1B2C3'), { holderType: 'member', holderId: 'c-amy', status: 'active' }));
  // A payment recorded in the office moves the date the app shows.
  await yes(updateDoc(doc(coach, 'gyms/coach/clients/c-amy'), { paidUntil: Date.now() + 9e8 }));
  await office(Date.now() - 60000);
  await no(getDocs(collection(coach, 'gyms/coach/visits')));
  await no(deleteDoc(doc(coach, 'gyms/coach/visits/v1')));
});

test('nobody switches the office on for themselves, and only the gym sees it', async () => {
  await no(setDoc(doc(as('coach'), 'modules/coach'), { officePaidUntil: new Date(9e12) }));
  await office(Date.now() + 60000);
  await yes(getDoc(doc(as('coach'), 'modules/coach')));
  await no(getDoc(doc(as('rival'), 'modules/coach')));
  await no(updateDoc(doc(as('coach'), 'modules/coach'), { officePaidUntil: new Date(9e12) }));
  // Paying for the assistant doesn't open the office.
  await env.withSecurityRulesDisabled((c) => setDoc(doc(c.firestore(), 'modules/coach'),
    { assistantOn: true, assistantPaidUntil: new Date(9e12) }));
  await no(getDocs(collection(as('coach'), 'gyms/coach/visits')));
  await office(Date.now() + 60000);
  await no(getDocs(collection(as('rival'), 'gyms/coach/visits')));
  await no(getDocs(collection(as('amy'), 'gyms/coach/visits')));
  await no(getDoc(doc(as('amy'), 'gyms/coach/cards/04A1B2C3')));
  await no(setDoc(doc(as('amy'), 'gyms/coach/visits/v2'), { holderId: 'c-amy' }));
  // The key that signs the gym's QR codes, and the email codes.
  await no(getDoc(doc(as('amy'), 'gyms/coach/officeSettings/checkIn')));
  await no(getDoc(doc(as('amy'), 'checkInCodes/amy')));
  await no(setDoc(doc(as('amy'), 'mail/x'), { to: 'a@b.c' }));
});

test('a late monthly fee closes the office too', async () => {
  await office(Date.now() + 60000);
  await fee(Date.now() - 60000);
  await no(getDocs(collection(as('coach'), 'gyms/coach/visits')));
  await fee(Date.now() + 60000);
  await yes(getDocs(collection(as('coach'), 'gyms/coach/visits')));
});
