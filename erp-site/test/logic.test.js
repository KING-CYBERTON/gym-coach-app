// The gym's rules. Run with `node --test` in erp-site. Needs nothing installed.
import assert from 'node:assert/strict';
import { test } from 'node:test';
import {
  DAY, STALE_VISIT, averageStay, blockCard, busiestHours, cardNumber, checkIn, checkOutEveryone,
  clash, enrolCard, inTheGym, memberStatus, membershipStatus, monthsAfter, newMember, recordPayment,
  renewedUntil, revenueByMonth, tap, toCsv, visitsByDay,
} from '../logic.js';

const at = (s) => new Date(s).getTime();
const NOW = at('2026-12-29T10:00:00');

// Saves writes the way both stores do, so a test can tap twice in a row.
function apply(state, ops) {
  for (const { op, coll, id, data } of ops) {
    const list = state[coll];
    const i = list.findIndex((r) => r.id === id || r.clientId === id && coll === 'memberships');
    if (op === 'set') i < 0 ? list.push({ ...data }) : (list[i] = { ...data });
    if (op === 'update') list[i] = { ...list[i], ...data };
    if (op === 'delete') list.splice(i, 1);
  }
  return state;
}

const gym = () => ({
  // `paidUntil` on a client is their coaching fee, which the app keeps.
  clients: [
    { id: 'c-amy', name: 'Amy', paidUntil: null },
    { id: 'c-ben', name: 'Ben', paidUntil: at('2027-03-01T00:00:00') },
    { id: 'c-cy', name: 'Cy', paidUntil: null },
  ],
  staff: [{ id: 's-joy', name: 'Joy', role: 'instructor', active: true }],
  cards: [
    { id: '04A1B2C3', holderType: 'member', holderId: 'c-amy', status: 'active' },
    { id: '04BEBEBE', holderType: 'member', holderId: 'c-ben', status: 'active' },
    { id: '04000LOST', holderType: 'member', holderId: 'c-cy', status: 'lost' },
    { id: '04J0J0J0', holderType: 'staff', holderId: 's-joy', status: 'active' },
  ],
  membershipPlans: [
    { id: 'm1', name: 'Monthly', price: 3000, unit: 'month', count: 1 },
    { id: 'd1', name: 'Day pass', price: 300, unit: 'day', count: 1 },
  ],
  memberships: [
    { id: 'c-amy', clientId: 'c-amy', planId: 'm1', paidUntil: at('2027-01-20T00:00:00') },
    { id: 'c-ben', clientId: 'c-ben', planId: 'm1', paidUntil: at('2026-12-20T00:00:00') },
  ],
  memberPayments: [], visits: [], classes: [],
});

test('a card number reads the same however the reader types it', () => {
  assert.equal(cardNumber(' 04:a1:b2:c3\n'), '04A1B2C3');
  assert.equal(cardNumber('04 a1-b2 c3'), '04A1B2C3');
});

test('a tap checks a member in, and the next tap checks them out', () => {
  const s = gym();
  const first = tap(s, '04:a1:b2:c3', NOW);
  assert.equal(first.kind, 'in');
  assert.equal(first.warning, undefined);
  apply(s, first.ops);
  assert.deepEqual(inTheGym(s, NOW).map((v) => v.name), ['Amy']);
  assert.equal(s.visits[0].via, 'card');

  const second = tap(s, '04A1B2C3', NOW + 3600000);
  assert.equal(second.kind, 'out');
  apply(s, second.ops);
  assert.equal(inTheGym(s, NOW + 3600000).length, 0);
  assert.equal(averageStay(s.visits), 60);
});

test('an expired member is let in with a warning for the desk', () => {
  const r = tap(gym(), '04BEBEBE', NOW);
  assert.equal(r.kind, 'in');
  assert.equal(r.status, 'expired');
  assert.match(r.warning, /run out/);
});

test('a lost or unknown card opens nothing', () => {
  assert.equal(tap(gym(), '04000LOST', NOW).kind, 'blocked');
  assert.equal(tap(gym(), '04000LOST', NOW).ops.length, 0);
  assert.equal(tap(gym(), 'FFFFFFFF', NOW).kind, 'unknown');
});

test('staff check in and out with their own card', () => {
  const s = gym();
  const r = tap(s, '04J0J0J0', NOW);
  assert.equal(r.kind, 'in');
  assert.equal(r.status, 'staff');
  apply(s, r.ops);
  assert.equal(s.visits[0].holderType, 'staff');
  assert.deepEqual(visitsByDay(s.visits, 1, NOW).map((d) => d.count), [0]);
  assert.deepEqual(visitsByDay(s.visits, 1, NOW, 'staff').map((d) => d.count), [1]);
});

test('a visit left open overnight no longer counts as in the gym', () => {
  const s = gym();
  apply(s, checkIn(s, { holderType: 'member', holderId: 'c-amy' }, NOW - STALE_VISIT - 1));
  assert.equal(inTheGym(s, NOW).length, 0);
  // So the next tap checks them in again rather than out.
  assert.equal(tap(s, '04A1B2C3', NOW).kind, 'in');
});

test('checking in twice at the desk is refused', () => {
  const s = gym();
  apply(s, checkIn(s, { holderType: 'member', holderId: 'c-amy' }, NOW));
  assert.throws(() => checkIn(s, { holderType: 'member', holderId: 'c-amy' }, NOW + 1000), /already/);
});

test('closing time checks everyone out', () => {
  const s = gym();
  apply(s, checkIn(s, { holderType: 'member', holderId: 'c-amy' }, NOW));
  apply(s, checkIn(s, { holderType: 'staff', holderId: 's-joy' }, NOW));
  apply(s, checkOutEveryone(s, NOW + 1000));
  assert.equal(inTheGym(s, NOW + 1000).length, 0);
});

test('a new card replaces the old one, and a card has one holder', () => {
  const s = gym();
  apply(s, enrolCard(s, { number: '04 NEW 01', holderType: 'member', holderId: 'c-amy' }, NOW));
  assert.equal(s.cards.find((c) => c.id === '04A1B2C3').status, 'replaced');
  assert.equal(tap(s, '04A1B2C3', NOW).kind, 'blocked');
  assert.equal(tap(s, '04NEW01', NOW).kind, 'in');
  assert.throws(() => enrolCard(s, { number: '04NEW01', holderType: 'member', holderId: 'c-ben' }, NOW), /Amy/);
  assert.throws(() => enrolCard(s, { number: '04000LOST', holderType: 'member', holderId: 'c-ben' }, NOW), /lost/);
  apply(s, blockCard('04NEW01', NOW));
  assert.equal(tap(s, '04NEW01', NOW).kind, 'blocked');
});

test('a membership is active, expiring, expired or never paid', () => {
  const s = gym();
  assert.equal(memberStatus(s, 'c-amy', NOW), 'active');
  assert.equal(memberStatus(s, 'c-amy', at('2027-01-15T00:00:00')), 'expiring');
  // Ben's coaching is paid, but his membership isn't: they are separate.
  assert.equal(memberStatus(s, 'c-ben', NOW), 'expired');
  assert.equal(membershipStatus(s.clients[1], NOW), 'active');
  assert.equal(memberStatus(s, 'c-cy', NOW), 'none');
});

test('paying while still paid adds on to the end; paying late starts today', () => {
  const s = gym();
  const [monthly, day] = s.membershipPlans;
  assert.equal(renewedUntil(s.memberships[0], monthly, NOW), at('2027-02-20T00:00:00'));
  assert.equal(renewedUntil(s.memberships[1], monthly, NOW), at('2027-01-29T00:00:00'));
  assert.equal(renewedUntil(null, day, NOW), at('2026-12-30T00:00:00'));
  assert.equal(monthsAfter(at('2027-01-31T00:00:00'), 1), at('2027-02-28T00:00:00'));
});

test('a membership payment moves only the membership', () => {
  const s = gym();
  const ops = recordPayment(s, { clientId: 'c-ben', planId: 'm1', amount: '3000', method: 'M-Pesa', reference: ' SKX12 ' }, NOW);
  apply(s, ops);
  assert.equal(s.memberships[1].paidUntil, at('2027-01-29T00:00:00'));
  assert.equal(s.clients[1].paidUntil, at('2027-03-01T00:00:00'));
  assert.equal(s.memberPayments[0].cents, 300000);
  assert.equal(s.memberPayments[0].kind, 'membership');
  assert.equal(s.memberPayments[0].reference, 'SKX12');
  assert.throws(() => recordPayment(s, { clientId: 'c-ben', planId: 'm1', amount: 0, method: 'cash' }, NOW), /amount/);
  assert.throws(() => recordPayment(s, { clientId: 'c-ben', planId: 'm1', method: 'cheque' }, NOW), /paid/);
});

test('a coaching payment moves the date the app’s Fee screen shows, and not the membership', () => {
  const s = gym();
  apply(s, recordPayment(s, { kind: 'coaching', clientId: 'c-amy', months: '2', amount: '4000', method: 'cash' }, NOW));
  assert.equal(s.clients[0].paidUntil, at('2027-02-28T00:00:00'));
  assert.equal(s.memberships[0].paidUntil, at('2027-01-20T00:00:00'));
  assert.equal(s.memberPayments[0].kind, 'coaching');
  assert.throws(() => recordPayment(s, { kind: 'coaching', clientId: 'c-amy', months: '0', amount: 1, method: 'cash' }, NOW), /months/);
});

test('a new member is saved the way the Gym Coach app reads a client', () => {
  const m = newMember({ name: ' Dee ', phone: '0700' }, NOW);
  assert.equal(m.name, 'Dee');
  for (const key of ['goal', 'injuries']) assert.equal(typeof m[key], 'string');
  assert.deepEqual(m.overrides, {});
  assert.ok(!Number.isNaN(Date.parse(m.startDate)));
  assert.equal(m.paidUntil, null);
});

test('reports count visits by day and hour, and money by month', () => {
  const visits = [
    { holderType: 'member', inAt: at('2026-12-29T06:30:00') },
    { holderType: 'member', inAt: at('2026-12-29T06:50:00') },
    { holderType: 'member', inAt: at('2026-12-28T18:10:00') },
  ];
  assert.deepEqual(visitsByDay(visits, 3, NOW).map((d) => d.count), [0, 1, 2]);
  assert.equal(busiestHours(visits)[6].count, 2);
  const money = revenueByMonth([{ at: NOW, cents: 300000 }, { at: at('2026-11-02T09:00:00'), cents: 30000 }], 2, NOW);
  assert.deepEqual(money.map((m) => m.cents), [30000, 300000]);
});

test('a CSV keeps commas and quotes, and never starts a formula', () => {
  assert.equal(toCsv([['a,b', 'say "hi"', '=SUM(A1)']]), '"a,b","say ""hi""",\'=SUM(A1)\n');
});

test('an instructor can\u2019t teach two classes at once', () => {
  const classes = [{ id: 'k1', weekday: 1, start: '06:00', minutes: 60, staffId: 's-joy' }];
  assert.ok(clash(classes, { id: 'k2', weekday: 1, start: '06:30', minutes: 45, staffId: 's-joy' }));
  assert.equal(clash(classes, { id: 'k2', weekday: 1, start: '07:00', minutes: 45, staffId: 's-joy' }), undefined);
  assert.equal(clash(classes, { id: 'k2', weekday: 2, start: '06:30', minutes: 45, staffId: 's-joy' }), undefined);
});

import { DEFAULT_SETTINGS, qrText, settingsProblems, slotAt } from '../checkin.js';

test('a QR code is signed with the gym\u2019s key, and matches what Firebase checks', async () => {
  // The same key and gym as checkin/test, so the two sides agree.
  const key = 'AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8';
  const printed = await qrText(key, 'gym1', 'P');
  assert.equal(printed, 'GCIN1.gym1.P.' + printed.split('.')[3]);
  assert.equal(printed, 'GCIN1.gym1.P.zv4hQ2bP70NmwyDvGfsYMA');
  assert.notEqual(await qrText(key, 'gym2', 'P'), printed.replace('gym1', 'gym2'));
  assert.equal(slotAt(60000), 2);
});

test('settings that need the gym\u2019s place say so', () => {
  // The default, a printed code, needs only the key.
  assert.deepEqual(settingsProblems(DEFAULT_SETTINGS).length, 1);
  assert.deepEqual(settingsProblems({ ...DEFAULT_SETTINGS, key: 'k' }), []);
  const near = { ...DEFAULT_SETTINGS, key: 'k', methods: { location: true } };
  assert.equal(settingsProblems(near).length, 1);
  assert.deepEqual(settingsProblems({ ...near, lat: -1.29, lng: 36.82 }), []);
  const cardsOnly = { ...DEFAULT_SETTINGS, methods: { card: true } };
  assert.deepEqual(settingsProblems(cardsOnly), []);
});
