// A made-up gym kept in the page, for trying the site. Nothing is saved.
import { DAY, newId } from './logic.js';

function random(seed) {
  let s = seed;
  return () => ((s = (s * 1103515245 + 12345) % 2147483648) / 2147483648);
}

const FIRST = ['Amina', 'Brian', 'Cynthia', 'David', 'Esther', 'Felix', 'Grace', 'Hassan', 'Irene',
  'James', 'Kevin', 'Lucy', 'Mercy', 'Njeri', 'Otieno', 'Peter', 'Rose', 'Samuel', 'Tabitha',
  'Victor', 'Wanjiru', 'Yusuf', 'Zawadi', 'Baraka', 'Faith', 'Moses'];
const LAST = ['Achieng', 'Kamau', 'Mwangi', 'Odhiambo', 'Wambui', 'Mutua', 'Chebet', 'Kiptoo',
  'Njoroge', 'Omondi', 'Atieno', 'Mohamed'];

export function demoGym(now = Date.now()) {
  const r = random(42);
  const pick = (list) => list[Math.floor(r() * list.length)];
  const today = new Date(now);
  const midnight = new Date(today.getFullYear(), today.getMonth(), today.getDate()).getTime();

  const membershipPlans = [
    { id: 'mp-month', name: 'Monthly', price: 3500, unit: 'month', count: 1 },
    { id: 'mp-quarter', name: '3 months', price: 9500, unit: 'month', count: 3 },
    { id: 'mp-year', name: 'Year', price: 33000, unit: 'month', count: 12 },
    { id: 'mp-day', name: 'Day pass', price: 400, unit: 'day', count: 1 },
  ];
  const staff = [
    { id: 's-joy', name: 'Joy Wanjiku', role: 'instructor', phone: '0711 000 101', email: '', specialties: 'Strength, HIIT', active: true },
    { id: 's-tom', name: 'Tom Kiprono', role: 'instructor', phone: '0711 000 102', email: '', specialties: 'Boxing', active: true },
    { id: 's-ann', name: 'Ann Muthoni', role: 'instructor', phone: '0711 000 103', email: '', specialties: 'Yoga, mobility', active: true },
    { id: 's-sam', name: 'Sam Oduor', role: 'front desk', phone: '0711 000 104', email: '', specialties: '', active: true },
    { id: 's-liz', name: 'Liz Nduta', role: 'manager', phone: '0711 000 105', email: '', specialties: '', active: true },
  ];
  const clients = [];
  const memberships = [];
  const memberPayments = [];
  const cards = [];
  for (let i = 0; i < 34; i++) {
    const id = `c-demo${i}`;
    const start = midnight - Math.floor(r() * 300 + 5) * DAY;
    const plan = r() < 0.75 ? membershipPlans[0] : pick(membershipPlans.slice(1, 3));
    // Most are paid up, some run out this week, some have lapsed, a few never paid.
    const roll = r();
    const paidUntil = roll < 0.08 ? null
      : roll < 0.22 ? midnight - Math.floor(r() * 40 + 1) * DAY
        : roll < 0.35 ? midnight + Math.floor(r() * 6 + 1) * DAY
          : midnight + Math.floor(r() * 80 + 8) * DAY;
    const name = `${FIRST[i % FIRST.length]} ${pick(LAST)}`;
    // About half also pay an instructor for coaching, a separate date.
    const coaching = r() < 0.5 ? midnight + Math.floor(r() * 50 - 10) * DAY : null;
    clients.push({
      id, name, goal: pick(['Lose weight', 'Build strength', 'Get fit', 'Tone up', '']), injuries: '',
      startDate: new Date(start).toISOString(), planId: null, inviteCode: null, paidUntil: coaching,
      overrides: {}, unlocked: [], trainingDays: [], phone: `07${String(20000000 + Math.floor(r() * 9999999))}`,
    });
    if (paidUntil != null) {
      memberships.push({ id, clientId: id, planId: plan.id, since: start, paidUntil });
      // A payment for each month they've been paying, up to five back.
      for (let m = 0; m < 6; m++) {
        const at = paidUntil - (m + 1) * 30 * DAY - Math.floor(r() * 3) * DAY;
        if (at < start || at > now) continue;
        memberPayments.push({
          id: newId('p-'), kind: 'membership', clientId: id, name, planId: plan.id, planName: plan.name, cents: plan.price * 100,
          method: r() < 0.7 ? 'M-Pesa' : 'cash', reference: r() < 0.7 ? `SL${Math.floor(r() * 1e8)}` : '',
          at, from: at, until: at + 30 * DAY,
        });
      }
    }
    if (r() < 0.8) {
      const uid = `04${Math.floor(r() * 0xffffff).toString(16).padStart(6, '0')}A${i}`.toUpperCase();
      cards.push({ id: uid, holderType: 'member', holderId: id, status: 'active', issuedAt: start, changedAt: start });
    }
  }
  cards.push({ id: '04DEAD01', holderType: 'member', holderId: 'c-demo3', status: 'lost', issuedAt: midnight - 90 * DAY, changedAt: midnight - 20 * DAY });
  staff.forEach((s, i) => cards.push({ id: `04STAFF0${i}`, holderType: 'staff', holderId: s.id, status: 'active', issuedAt: midnight - 200 * DAY, changedAt: midnight - 200 * DAY }));

  const visits = [];
  const hours = [6, 6, 7, 7, 8, 12, 13, 17, 17, 18, 18, 18, 19, 19, 20];
  for (let d = 29; d >= 0; d--) {
    const day = midnight - d * DAY;
    const count = new Date(day).getDay() === 0 ? 8 : 14 + Math.floor(r() * 12);
    for (let k = 0; k < count; k++) {
      const c = pick(clients);
      const inAt = day + pick(hours) * 3600000 + Math.floor(r() * 59) * 60000;
      if (inAt > now) continue;
      const stay = (45 + Math.floor(r() * 60)) * 60000;
      const outAt = inAt + stay > now ? null : inAt + stay;
      if (outAt == null && visits.some((v) => v.holderId === c.id && v.outAt == null)) continue;
      visits.push({ id: newId('v-'), holderType: 'member', holderId: c.id, name: c.name, inAt, outAt, via: pick(['card', 'card', 'qr', 'qr', 'desk']) });
    }
    for (const s of staff.slice(0, 4)) {
      const inAt = day + 5.5 * 3600000;
      if (inAt > now) continue;
      const outAt = day + 14 * 3600000 > now ? null : day + 14 * 3600000;
      visits.push({ id: newId('v-'), holderType: 'staff', holderId: s.id, name: s.name, inAt, outAt, via: 'card' });
    }
  }
  // A few people training right now, whatever time the demo is opened.
  for (const c of clients.slice(5, 12)) {
    if (visits.some((v) => v.holderId === c.id && v.outAt == null)) continue;
    visits.push({ id: newId('v-'), holderType: 'member', holderId: c.id, name: c.name,
      inAt: now - Math.floor(r() * 80 + 5) * 60000, outAt: null, via: 'card' });
  }
  if (!visits.some((v) => v.holderId === 's-sam' && v.outAt == null)) {
    visits.push({ id: newId('v-'), holderType: 'staff', holderId: 's-sam', name: 'Sam Oduor', inAt: now - 3 * 3600000, outAt: null, via: 'card' });
  }

  const classes = [
    ['Morning HIIT', 's-joy', [1, 3, 5], '06:00', 45, 20, 'Main floor'],
    ['Boxing', 's-tom', [2, 4], '18:00', 60, 14, 'Studio'],
    ['Yoga', 's-ann', [2, 6], '07:00', 60, 16, 'Studio'],
    ['Strength club', 's-joy', [2, 4], '17:30', 60, 12, 'Weights room'],
    ['Mobility', 's-ann', [7], '09:00', 45, 16, 'Studio'],
  ].flatMap(([name, staffId, days, start, minutes, capacity, room]) => days.map((weekday) => ({
    id: newId('k-'), name, staffId, weekday, start, minutes, capacity, room,
  })));

  // The cheap start: cards and the printed code. The key is made up.
  const officeSettings = [{ id: 'checkIn', methods: { card: true, printedQr: true, location: false, email: false, rotatingQr: false },
    lat: -1.28638, lng: 36.81723, radius: 100, key: 'ZGVtby1rZXktZm9yLXRoZS1kZW1vLWd5bS1vbmx5ISE' }];
  return { clients, staff, cards, membershipPlans, memberships, memberPayments, visits, classes, officeSettings };
}

export function demoStore() {
  const state = demoGym();
  let listener = () => {};
  const emit = () => listener(structuredClone(state));
  return {
    demo: true,
    onSession(cb) {
      cb({ kind: 'on', gymName: 'Demo Fitness, Nairobi', activeUntil: Date.now() + 30 * DAY, gymId: 'demo-gym' });
    },
    watch(cb) { listener = cb; emit(); },
    async commit(ops) {
      for (const { op, coll, id, data } of ops) {
        const list = state[coll];
        const i = list.findIndex((x) => x.id === id);
        if (op === 'set') {
          if (i < 0) list.push({ id, ...data }); else list[i] = { id, ...data };
        } else if (op === 'update') {
          if (i < 0) throw new Error('That record is gone.');
          list[i] = { ...list[i], ...data };
        } else if (op === 'delete' && i >= 0) list.splice(i, 1);
      }
      emit();
    },
    async signOut() { location.reload(); },
  };
}
