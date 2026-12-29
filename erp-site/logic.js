// The gym's rules, with no screen and no database. Every change comes back as
// a list of writes, so the demo and Firestore save it the same way and the
// tests can check it without either.
//
// Times are numbers (milliseconds), like `paidUntil` on a Gym Coach client, so
// the security rules and the app read them the same way.

export const DAY = 86400000;
const EXPIRING_DAYS = 7;
// A visit left open longer than this was a forgotten check-out.
export const STALE_VISIT = 14 * 3600000;

export const ROLES = ['instructor', 'front desk', 'manager', 'cleaner', 'other'];
export const METHODS = ['cash', 'M-Pesa', 'card', 'bank'];

export function newId(prefix = '') {
  const bytes = new Uint8Array(10);
  globalThis.crypto.getRandomValues(bytes);
  return prefix + [...bytes].map((b) => b.toString(36).padStart(2, '0')).join('').slice(0, 16);
}

const midnight = (ms) => {
  const d = new Date(ms);
  return new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime();
};

/** The same day next month, or that month's last day when it is shorter. */
export function monthsAfter(ms, count) {
  const d = new Date(ms);
  const last = new Date(d.getFullYear(), d.getMonth() + count + 1, 0).getDate();
  return new Date(d.getFullYear(), d.getMonth() + count, Math.min(d.getDate(), last)).getTime();
}

// Card readers type the card's number, sometimes with spaces or colons.
export function cardNumber(text) {
  return String(text ?? '').replace(/[\s:-]/g, '').toUpperCase();
}

// Members
//
// A member can pay two people: the gym, for membership, and their instructor,
// for coaching. The gym's paid-to date is on `memberships/{clientId}`. The
// coaching one is the client's own `paidUntil`, which the app's Fee screen
// keeps. Where the instructor owns the gym, they are still two payments.

/** The member's gym membership: plan and paid-to date. */
export function membershipOf(state, clientId) {
  return state.memberships.find((m) => (m.clientId ?? m.id) === clientId) ?? null;
}

/** Active, expiring within a week, expired, or never paid. Takes a membership or a client. */
export function membershipStatus(paid, now) {
  const until = paid?.paidUntil;
  if (typeof until !== 'number') return 'none';
  if (until <= now) return 'expired';
  return until - now <= EXPIRING_DAYS * DAY ? 'expiring' : 'active';
}

/** The day it is paid to, shown to people: the day before `paidUntil`. */
export function lastPaidDay(paid) {
  return typeof paid?.paidUntil === 'number' ? paid.paidUntil - DAY : null;
}

export function memberStatus(state, clientId, now) {
  return membershipStatus(membershipOf(state, clientId), now);
}

/** A client as the Gym Coach app saves one, so the instructor sees them there too. */
export function newMember({ name, phone = '', goal = '', startDate }, now) {
  const start = new Date(startDate ? Date.parse(startDate) : now);
  return {
    id: newId('c-'),
    name: name.trim(),
    goal,
    injuries: '',
    startDate: new Date(start.getFullYear(), start.getMonth(), start.getDate()).toISOString(),
    planId: null,
    inviteCode: null,
    paidUntil: null,
    overrides: {},
    unlocked: [],
    trainingDays: [],
    phone,
  };
}

/** Where a payment for `plan` moves a paid-to date. */
export function renewedUntil(paid, plan, now) {
  const from = typeof paid?.paidUntil === 'number' && paid.paidUntil > now
    ? paid.paidUntil
    : midnight(now);
  return plan.unit === 'month' ? monthsAfter(from, plan.count) : from + plan.count * DAY;
}

/**
 * A payment to the gym for a membership plan, or to the instructor for
 * coaching. Each moves its own paid-to date and nothing else.
 */
export function recordPayment(state, { kind = 'membership', clientId, planId, months, amount, method, reference = '' }, now) {
  const client = state.clients.find((c) => c.id === clientId);
  if (!client) throw new Error('Choose a member.');
  const coaching = kind === 'coaching';
  const plan = coaching
    ? { id: null, name: 'Coaching', unit: 'month', count: Number(months) }
    : state.membershipPlans.find((p) => p.id === planId);
  if (!plan) throw new Error('Choose a plan.');
  if (!(plan.count >= 1)) throw new Error('Enter how many months it pays for.');
  const cents = Math.round(Number(amount ?? plan.price) * 100);
  if (!(cents > 0)) throw new Error('Enter the amount paid.');
  if (!METHODS.includes(method)) throw new Error('Choose how they paid.');
  const before = coaching ? client : membershipOf(state, clientId);
  const until = renewedUntil(before, plan, now);
  const id = newId('p-');
  const from = before?.paidUntil > now ? before.paidUntil : midnight(now);
  const ops = [{ op: 'set', coll: 'memberPayments', id, data: {
    id, kind: coaching ? 'coaching' : 'membership', clientId, name: client.name, planId: plan.id, planName: plan.name,
    cents, method, reference: reference.trim(), at: now, from, until,
  } }];
  if (coaching) {
    // The same field the app's Fee screen moves.
    ops.push({ op: 'update', coll: 'clients', id: clientId, data: { paidUntil: until } });
  } else {
    ops.push({ op: 'set', coll: 'memberships', id: clientId, data: {
      id: clientId, clientId, planId, paidUntil: until, since: membershipOf(state, clientId)?.since ?? now,
    } });
  }
  return ops;
}

export function planLabel(plan) {
  const unit = plan.unit === 'month' ? 'month' : 'day';
  return `${plan.count} ${unit}${plan.count === 1 ? '' : 's'}`;
}

// Cards

/** Gives a card to a member or staff member. Their earlier card stops working. */
export function enrolCard(state, { number, holderType, holderId }, now) {
  const uid = cardNumber(number);
  if (uid.length < 4) throw new Error('Tap the card on the reader, or type its number.');
  const taken = state.cards.find((c) => c.id === uid);
  if (taken && taken.status === 'active'
      && !(taken.holderType === holderType && taken.holderId === holderId)) {
    throw new Error(`That card already belongs to ${holderName(state, taken) ?? 'someone else'}.`);
  }
  if (taken && taken.status === 'lost') throw new Error('That card was reported lost. Use another card.');
  const ops = state.cards
    .filter((c) => c.status === 'active' && c.holderType === holderType && c.holderId === holderId && c.id !== uid)
    .map((c) => ({ op: 'update', coll: 'cards', id: c.id, data: { status: 'replaced', changedAt: now } }));
  ops.push({ op: 'set', coll: 'cards', id: uid, data: {
    id: uid, holderType, holderId, status: 'active', issuedAt: now, changedAt: now,
  } });
  return ops;
}

/** A lost card stops opening the gym, and can't be given to anyone again. */
export function blockCard(cardId, now) {
  return [{ op: 'update', coll: 'cards', id: cardId, data: { status: 'lost', changedAt: now } }];
}

export function activeCard(state, holderType, holderId) {
  return state.cards.find((c) => c.status === 'active' && c.holderType === holderType && c.holderId === holderId);
}

export function holder(state, { holderType, holderId }) {
  return holderType === 'staff'
    ? state.staff.find((s) => s.id === holderId)
    : state.clients.find((c) => c.id === holderId);
}

export function holderName(state, ref) {
  return holder(state, ref)?.name;
}

// Check-ins and check-outs

export function openVisit(state, holderType, holderId, now) {
  return state.visits.find((v) => v.outAt == null && v.holderType === holderType
    && v.holderId === holderId && now - v.inAt < STALE_VISIT);
}

/** Who is in the gym now, newest first. */
export function inTheGym(state, now) {
  return state.visits
    .filter((v) => v.outAt == null && now - v.inAt < STALE_VISIT)
    .sort((a, b) => b.inAt - a.inAt);
}

export function checkIn(state, ref, now, via = 'desk') {
  const person = holder(state, ref);
  if (!person) throw new Error('Choose who is checking in.');
  if (openVisit(state, ref.holderType, ref.holderId, now)) throw new Error(`${person.name} is already checked in.`);
  const id = newId('v-');
  return [{ op: 'set', coll: 'visits', id, data: {
    id, holderType: ref.holderType, holderId: ref.holderId, name: person.name, inAt: now, outAt: null, via,
  } }];
}

export function checkOut(visit, now) {
  return [{ op: 'update', coll: 'visits', id: visit.id, data: { outAt: now } }];
}

/** At closing time: everyone still checked in, checked out now. */
export function checkOutEveryone(state, now) {
  return inTheGym(state, now).flatMap((v) => checkOut(v, now));
}

/**
 * What a tap on the reader does: checks the card's holder in, or out when
 * they're already in. Members with an expired or no membership are still let
 * through, with a warning for the front desk.
 */
export function tap(state, number, now) {
  const uid = cardNumber(number);
  const card = state.cards.find((c) => c.id === uid);
  if (!card) return { kind: 'unknown', uid, ops: [], message: 'This card isn\u2019t registered. Give it to someone under Cards.' };
  if (card.status !== 'active') {
    return { kind: 'blocked', uid, ops: [], message: card.status === 'lost'
      ? 'This card was reported lost. Keep it and check the person\u2019s ID.'
      : 'This card was replaced by a newer one.' };
  }
  const person = holder(state, card);
  if (!person || person.active === false) {
    return { kind: 'blocked', uid, ops: [], message: 'This card\u2019s holder is no longer on the list.' };
  }
  const open = openVisit(state, card.holderType, card.holderId, now);
  if (open) return { kind: 'out', uid, person, ops: checkOut(open, now), message: `${person.name} checked out.` };
  const status = card.holderType === 'member' ? memberStatus(state, person.id, now) : 'staff';
  const warning = { expired: 'Their membership has run out.', none: 'They have no paid membership.',
    expiring: 'Their membership runs out within a week.' }[status];
  return { kind: 'in', uid, person, status, warning,
    ops: checkIn(state, card, now, 'card'), message: `${person.name} checked in.` };
}

// Reports

export function visitsByDay(visits, days, now, holderType = 'member') {
  const end = midnight(now);
  const out = [];
  for (let i = days - 1; i >= 0; i--) {
    const start = new Date(end - i * DAY + 12 * 3600000);
    const day = new Date(start.getFullYear(), start.getMonth(), start.getDate()).getTime();
    out.push({ day, count: 0 });
  }
  for (const v of visits) {
    if (v.holderType !== holderType) continue;
    const row = out.find((r) => r.day === midnight(v.inAt));
    if (row) row.count++;
  }
  return out;
}

export function busiestHours(visits, holderType = 'member') {
  const hours = Array.from({ length: 24 }, (_, hour) => ({ hour, count: 0 }));
  for (const v of visits) if (v.holderType === holderType) hours[new Date(v.inAt).getHours()].count++;
  return hours;
}

export function revenueByMonth(payments, months, now) {
  const d = new Date(now);
  const out = [];
  for (let i = months - 1; i >= 0; i--) {
    const m = new Date(d.getFullYear(), d.getMonth() - i, 1);
    out.push({ month: m.getTime(), cents: 0, count: 0 });
  }
  for (const p of payments) {
    const at = new Date(p.at);
    const key = new Date(at.getFullYear(), at.getMonth(), 1).getTime();
    const row = out.find((r) => r.month === key);
    if (row) { row.cents += p.cents; row.count++; }
  }
  return out;
}

export function memberCounts(state, now) {
  const counts = { active: 0, expiring: 0, expired: 0, none: 0 };
  for (const c of state.clients) counts[memberStatus(state, c.id, now)]++;
  return counts;
}

/** Minutes between check-in and check-out, for visits that have both. */
export function averageStay(visits) {
  const done = visits.filter((v) => v.outAt != null && v.outAt > v.inAt && v.outAt - v.inAt < STALE_VISIT);
  if (!done.length) return null;
  return Math.round(done.reduce((s, v) => s + (v.outAt - v.inAt), 0) / done.length / 60000);
}

export function toCsv(rows) {
  const cell = (v) => {
    const s = v == null ? '' : String(v);
    // A leading = or + would run as a formula in a spreadsheet.
    const safe = /^[=+\-@]/.test(s) ? `'${s}` : s;
    return /[",\n]/.test(safe) ? `"${safe.replace(/"/g, '""')}"` : safe;
  };
  return rows.map((r) => r.map(cell).join(',')).join('\n') + '\n';
}

// Classes

export const WEEKDAYS = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];

export function classesOn(classes, weekday) {
  return classes.filter((c) => c.weekday === weekday).sort((a, b) => a.start.localeCompare(b.start));
}

/** A class that overlaps another for the same instructor on the same day. */
export function clash(classes, candidate) {
  const mins = (t) => Number(t.slice(0, 2)) * 60 + Number(t.slice(3, 5));
  const s = mins(candidate.start);
  const e = s + Number(candidate.minutes);
  return classes.find((c) => c.id !== candidate.id && c.weekday === candidate.weekday
    && c.staffId && c.staffId === candidate.staffId
    && mins(c.start) < e && s < mins(c.start) + Number(c.minutes));
}
