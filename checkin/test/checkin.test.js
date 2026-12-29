// Check-ins from the app, on a store kept in memory. Run `npm test`.
import assert from 'node:assert/strict';
import { beforeEach, test } from 'node:test';
import { CheckIns, codeHash, distance, qrOk, readQr, signature } from '../checkin.js';

// The same key and gym as erp-site/test, so the office's codes and these agree.
const KEY = 'AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8';
const NOW = Date.parse('2026-12-29T07:00:00Z');
const GYM = { lat: -1.2921, lng: 36.8219 };
const qr = (slot, gym = 'gym1') => `GCIN1.${gym}.${slot}.${signature(KEY, gym, slot).toString('base64url')}`;

let docs;
let mail;
let now;
const store = {
  get: async (p) => (docs[p] ? structuredClone(docs[p]) : null),
  set: async (p, d) => { docs[p] = structuredClone(d); },
  update: async (p, d) => { docs[p] = { ...docs[p], ...d }; },
  add: async (c, d) => { mail.push(d); },
  openVisits: async (gym, clientId) => Object.entries(docs)
    .filter(([p, v]) => p.startsWith(`gyms/${gym}/visits/`) && v.holderId === clientId && v.outAt === null)
    .map(([, v]) => v),
};
const work = () => new CheckIns(store, () => now);
const settings = (methods, extra = {}) => {
  docs['gyms/gym1/officeSettings/checkIn'] = { methods, key: KEY, ...GYM, radius: 100, ...extra };
};
const visits = () => Object.entries(docs).filter(([p]) => p.startsWith('gyms/gym1/visits/')).map(([, v]) => v);

beforeEach(() => {
  now = NOW;
  mail = [];
  docs = {
    'users/amy': { gymId: 'gym1', clientId: 'c-amy' },
    'users/coach': { gymId: 'gym1', clientId: null },
    'modules/gym1': { officePaidUntil: NOW + 86400000 },
    'gyms/gym1/clients/c-amy': { name: 'Amy Achieng' },
    'gyms/gym1/memberships/c-amy': { paidUntil: NOW + 86400000 },
  };
  settings({ printedQr: true });
});

test('the office and the function make and read the same codes', () => {
  assert.equal(qr('P'), 'GCIN1.gym1.P.zv4hQ2bP70NmwyDvGfsYMA');
  assert.deepEqual(readQr(qr('P')), { gymId: 'gym1', slot: 'P', sig: 'zv4hQ2bP70NmwyDvGfsYMA' });
  assert.equal(readQr('https://example.com'), null);
});

test('a changing code works for about a minute and a half', () => {
  const slot = Math.floor(NOW / 30000);
  assert.ok(qrOk(KEY, readQr(qr(slot)), NOW));
  assert.ok(qrOk(KEY, readQr(qr(slot - 2)), NOW));
  assert.ok(!qrOk(KEY, readQr(qr(slot - 3)), NOW));
  assert.ok(!qrOk(KEY, readQr(qr(slot + 5)), NOW));
  // A code made up for the gym without its key.
  assert.ok(!qrOk(KEY, readQr(`GCIN1.gym1.P.${'A'.repeat(22)}`), NOW));
});

test('the printed code checks a member in, and again checks them out, with no location', async () => {
  const first = await work().checkIn('amy', { method: 'qr', qr: qr('P') });
  assert.equal(first.kind, 'in');
  assert.equal(visits()[0].via, 'qr');
  assert.equal(visits()[0].holderId, 'c-amy');
  now += 3600000;
  assert.equal((await work().checkIn('amy', { method: 'qr', qr: qr('P') })).kind, 'out');
  assert.equal(visits()[0].outAt, now);
});

test('each way works only while the gym has it on', async () => {
  const slot = Math.floor(NOW / 30000);
  await assert.rejects(work().checkIn('amy', { method: 'qr', qr: qr(slot) }), /doesn.t take that code/);
  await assert.rejects(work().checkIn('amy', { method: 'location', place: { ...GYM, accuracy: 10 } }), /by location/);
  await assert.rejects(work().sendCode('amy', 'amy@example.com'), /email/);
  settings({ printedQr: false, rotatingQr: true });
  await assert.rejects(work().checkIn('amy', { method: 'qr', qr: qr('P') }), /doesn.t take that code/);
  assert.equal((await work().checkIn('amy', { method: 'qr', qr: qr(slot) })).kind, 'in');
  assert.deepEqual(await work().options('amy'), { methods: ['rotatingQr'] });
});

test('a code from another gym, or an old changing one, is refused', async () => {
  settings({ printedQr: true, rotatingQr: true });
  await assert.rejects(work().checkIn('amy', { method: 'qr', qr: qr('P', 'gym2') }), /another gym/);
  await assert.rejects(work().checkIn('amy', { method: 'qr', qr: qr(Math.floor(NOW / 30000) - 4) }), /changed/);
  // A new key stops the old printed codes.
  settings({ printedQr: true }, { key: 'BBECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8' });
  await assert.rejects(work().checkIn('amy', { method: 'qr', qr: qr('P') }), /no longer works/);
});

test('by location, the phone must be at the gym and say so precisely', async () => {
  settings({ location: true });
  const near = { lat: GYM.lat + 0.0005, lng: GYM.lng, accuracy: 20 };
  assert.ok(distance(GYM, near) > 50 && distance(GYM, near) < 60);
  await assert.rejects(work().checkIn('amy', { method: 'location', place: { lat: -1.30, lng: 36.80, accuracy: 20 } }), /at the gym/);
  await assert.rejects(work().checkIn('amy', { method: 'location', place: { ...GYM, accuracy: 900 } }), /precise/);
  await assert.rejects(work().checkIn('amy', { method: 'location' }), /location/);
  assert.equal((await work().checkIn('amy', { method: 'location', place: near })).kind, 'in');
  // Where the phone was isn't kept.
  assert.ok(!JSON.stringify(docs).includes(String(near.lat)));
});

test('an email code works once, for ten minutes, with five tries', async () => {
  settings({ email: true });
  await work().sendCode('amy', 'amy@example.com');
  assert.equal(mail.length, 1);
  assert.equal(mail[0].to, 'amy@example.com');
  const code = /(\d{6})/.exec(mail[0].message.subject)[1];
  assert.equal(docs['checkInCodes/amy'].hash, codeHash('amy', code));
  await assert.rejects(work().sendCode('amy', 'amy@example.com'), /Wait a minute/);
  await assert.rejects(work().checkIn('amy', { method: 'email', code: '000000' === code ? '111111' : '000000' }), /isn.t right/);
  assert.equal((await work().checkIn('amy', { method: 'email', code })).kind, 'in');
  await assert.rejects(work().checkIn('amy', { method: 'email', code }), /run out/);
  now += 61000;
  await work().sendCode('amy', 'amy@example.com');
  now += 11 * 60000;
  const late = /(\d{6})/.exec(mail[1].message.subject)[1];
  await assert.rejects(work().checkIn('amy', { method: 'email', code: late }), /run out/);
});

test('without a paid membership, the app sends them to the desk', async () => {
  docs['gyms/gym1/memberships/c-amy'].paidUntil = NOW - 1;
  await assert.rejects(work().checkIn('amy', { method: 'qr', qr: qr('P') }), /isn.t paid up/);
  delete docs['gyms/gym1/memberships/c-amy'];
  await assert.rejects(work().checkIn('amy', { method: 'qr', qr: qr('P') }), /isn.t paid up/);
});

test('only members of a gym with the office switched on can check in', async () => {
  await assert.rejects(work().checkIn('coach', { method: 'qr', qr: qr('P') }), /Only gym members/);
  await assert.rejects(work().checkIn('nobody', { method: 'qr', qr: qr('P') }), /Only gym members/);
  docs['modules/gym1'].officePaidUntil = NOW - 1;
  await assert.rejects(work().checkIn('amy', { method: 'qr', qr: qr('P') }), /front desk/);
  docs['modules/gym1'].officePaidUntil = NOW + 1000;
  docs['billing/gym1'] = { locksAt: NOW - 1 };
  await assert.rejects(work().checkIn('amy', { method: 'qr', qr: qr('P') }), /front desk/);
});
