// The site's pages. All rules are in logic.js; this file only shows them.
import { BRAND, DEMO, TAGLINE } from './config.js';
import { DEFAULT_SETTINGS, METHODS as CHECKIN_METHODS, SLOT_MS, newKey, qrText, settingsProblems, slotAt } from './checkin.js';
import qrcode from './vendor/qrcode.js';
import {
  DAY, METHODS, ROLES, WEEKDAYS, activeCard, averageStay, blockCard, busiestHours, checkIn, checkOut,
  checkOutEveryone, clash, classesOn, enrolCard, holderName, inTheGym, lastPaidDay, memberStatus, membershipOf,
  membershipStatus, memberCounts, newId, newMember, openVisit, planLabel, recordPayment, revenueByMonth, tap, toCsv, visitsByDay,
} from './logic.js';

const $ = (id) => document.getElementById(id);
const esc = (v) => String(v ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const kes = (cents) => `KES ${(cents / 100).toLocaleString('en-KE', { maximumFractionDigits: 2 })}`;
const date = (ms) => (ms == null ? '' : new Date(ms).toLocaleDateString('en-GB', { day: 'numeric', month: 'short', year: 'numeric' }));
const time = (ms) => new Date(ms).toLocaleTimeString('en-GB', { hour: '2-digit', minute: '2-digit' });
const METHOD_NOTES = {
  card: 'Needs a card reader at the desk.',
  printedQr: 'Free. A photo of it works too, so turn on another way if that happens.',
  location: 'Free, needs the gym\u2019s place. A phone can fake its location.',
  email: 'Free. Proves the email, not that they are at the gym.',
  rotatingQr: 'Needs a screen at the desk. A photo stops working within 90 seconds.',
};
const STATUS = { active: 'Active', expiring: 'Runs out this week', expired: 'Expired', none: 'Not paid' };
const badge = (kind, text) => `<span class="badge b-${esc(kind)}">${esc(text)}</span>`;

document.title = BRAND;
$('brand').textContent = BRAND;

let store;
let state = null;
let gymId = null;
let qrTimer = null;
let lastTap = null;
let search = '';
let memberFilter = 'all';

const save = async (ops) => {
  if (!ops.length) return;
  try { await store.commit(ops); } catch (e) { notice(`That wasn\u2019t saved: ${e.message}`); throw e; }
};

// A short message at the bottom of the page, in place of alert, which the
// demo's frame refuses.
function notice(text) {
  const n = $('notice');
  n.textContent = text;
  n.hidden = false;
  clearTimeout(notice.timer);
  notice.timer = setTimeout(() => { n.hidden = true; }, 6000);
}

// Pages

const PAGES = {
  desk() {
    const now = Date.now();
    const inside = inTheGym(state, now);
    const q = search.trim().toLowerCase();
    const people = q.length < 2 ? [] : [
      ...state.clients.map((c) => ({ ...c, holderType: 'member' })),
      ...state.staff.filter((s) => s.active !== false).map((s) => ({ ...s, holderType: 'staff' })),
    ].filter((p) => p.name.toLowerCase().includes(q)).slice(0, 8);
    const todayCount = visitsByDay(state.visits, 1, now)[0].count;
    return `
      <h1>Front desk</h1>
      <div class="row">
        <div class="grow">
          <div class="panel">
            <label for="tap">Tap a card on the reader</label>
            <input id="tap" class="tap" autocomplete="off" placeholder="Waiting for a card…" aria-describedby="tap-help">
            <p id="tap-help" class="muted">The reader types the card's number here. A tap checks the person in, and the next tap checks them out.</p>
            ${lastTap ? `<div class="result r-${esc(lastTap.kind)}" role="status">${esc(lastTap.message)}
              ${lastTap.warning ? `<small class="warning">${esc(lastTap.warning)}</small>` : ''}
              <small>${esc(time(lastTap.at))}${lastTap.kind === 'unknown' ? ` · card ${esc(lastTap.uid)}` : ''}</small></div>` : ''}
          </div>
          <div class="panel gap">
            <label for="find">No card? Find them by name</label>
            <input id="find" value="${esc(search)}" placeholder="Name" autocomplete="off" class="wide">
            <ul class="list">${people.map((p) => {
              const open = openVisit(state, p.holderType, p.id, now);
              const status = p.holderType === 'member' ? memberStatus(state, p.id, now) : 'staff';
              return `<li><span>${esc(p.name)} ${badge(status, p.holderType === 'member' ? STATUS[status] : p.role)}</span>
                ${open ? `<button class="small quiet" data-action="out" data-id="${esc(open.id)}">Check out</button>`
                  : `<button class="small" data-action="in" data-type="${p.holderType}" data-id="${esc(p.id)}">Check in</button>`}</li>`;
            }).join('') || (q.length >= 2 ? '<li class="empty">Nobody by that name.</li>' : '')}</ul>
          </div>
        </div>
        <div class="grow panel">
          <div class="bar spread">
            <h2 class="flush">In the gym now: ${inside.length}</h2>
            ${inside.length ? '<button class="small quiet" data-action="out-all">Check everyone out</button>' : ''}
          </div>
          <p class="muted">${todayCount} member visit${todayCount === 1 ? '' : 's'} today.</p>
          <ul class="list">${inside.map((v) => `<li><span>${esc(v.name)} ${v.holderType === 'staff' ? badge('staff', 'staff') : ''}
            <span class="muted">since ${esc(time(v.inAt))}</span></span>
            <button class="small quiet" data-action="out" data-id="${esc(v.id)}">Check out</button></li>`).join('')
            || '<li class="empty">Nobody is checked in.</li>'}</ul>
        </div>
      </div>`;
  },

  members() {
    const now = Date.now();
    const lastVisit = new Map();
    for (const v of state.visits) if (v.holderType === 'member') lastVisit.set(v.holderId, Math.max(lastVisit.get(v.holderId) ?? 0, v.inAt));
    const planOf = new Map(state.memberships.map((m) => [m.clientId ?? m.id, state.membershipPlans.find((p) => p.id === m.planId)?.name]));
    const q = search.trim().toLowerCase();
    const rows = state.clients
      .filter((c) => memberFilter === 'all' || memberStatus(state, c.id, now) === memberFilter)
      .filter((c) => !q || c.name.toLowerCase().includes(q) || (c.phone ?? '').includes(q))
      .sort((a, b) => a.name.localeCompare(b.name));
    const counts = memberCounts(state, now);
    return `
      <h1>Members</h1>
      <p class="muted">These are the clients in the Gym Coach app, and a member added here shows in the app. Members can pay the gym for membership and their instructor for coaching. The two are kept apart, and the coaching date is the one the app's Fee screen shows.</p>
      <div class="bar">
        <input id="find" value="${esc(search)}" placeholder="Search name or phone" autocomplete="off">
        <select id="member-filter">
          ${['all', 'active', 'expiring', 'expired', 'none'].map((k) => `<option value="${k}" ${memberFilter === k ? 'selected' : ''}>${k === 'all' ? `Everyone (${state.clients.length})` : `${STATUS[k]} (${counts[k]})`}</option>`).join('')}
        </select>
        <button data-action="member-new">Add member</button>
        <button class="quiet" data-action="export-members">Download CSV</button>
      </div>
      <table>
        <thead><tr><th>Name</th><th class="hide-small">Phone</th><th>Membership</th><th>Paid to</th><th class="hide-small">Plan</th><th class="hide-small">Coaching paid to</th><th class="hide-small">Card</th><th class="hide-small">Last visit</th><th></th></tr></thead>
        <tbody>${rows.map((c) => {
          const status = memberStatus(state, c.id, now);
          const card = activeCard(state, 'member', c.id);
          return `<tr><td>${esc(c.name)}</td><td class="hide-small">${esc(c.phone)}</td><td>${badge(status, STATUS[status])}</td>
            <td>${esc(date(lastPaidDay(membershipOf(state, c.id))))}</td><td class="hide-small">${esc(planOf.get(c.id) ?? '')}</td>
            <td class="hide-small">${esc(date(lastPaidDay(c)))}</td>
            <td class="hide-small">${card ? esc(card.id) : '<span class="muted">None</span>'}</td>
            <td class="hide-small">${esc(date(lastVisit.get(c.id)))}</td>
            <td><button class="small" data-action="pay" data-id="${esc(c.id)}">Record payment</button>
              <button class="small quiet" data-action="card-for" data-type="member" data-id="${esc(c.id)}">${card ? 'New card' : 'Give card'}</button>
              <button class="small quiet" data-action="member-edit" data-id="${esc(c.id)}">Edit</button></td></tr>`;
        }).join('') || '<tr><td colspan="9" class="empty">No members match.</td></tr>'}</tbody>
      </table>`;
  },

  staff() {
    const now = Date.now();
    const order = (s) => (s.role === 'instructor' ? 0 : 1);
    const rows = [...state.staff].sort((a, b) => (a.active === false) - (b.active === false) || order(a) - order(b) || a.name.localeCompare(b.name));
    const classCount = (id) => state.classes.filter((k) => k.staffId === id).length;
    return `
      <h1>Instructors and staff</h1>
      <div class="bar"><button data-action="staff-new">Add a person</button></div>
      <table>
        <thead><tr><th>Name</th><th>Role</th><th class="hide-small">Phone</th><th class="hide-small">Teaches</th><th class="num hide-small">Classes a week</th><th class="hide-small">Card</th><th>Now</th><th></th></tr></thead>
        <tbody>${rows.map((s) => {
          const card = activeCard(state, 'staff', s.id);
          const open = openVisit(state, 'staff', s.id, now);
          return `<tr${s.active === false ? ' class="muted"' : ''}><td>${esc(s.name)}${s.active === false ? ' (left)' : ''}</td><td>${badge('staff', s.role)}</td>
            <td class="hide-small">${esc(s.phone)}</td><td class="hide-small">${esc(s.specialties)}</td><td class="num hide-small">${classCount(s.id)}</td>
            <td class="hide-small">${card ? esc(card.id) : '<span class="muted">None</span>'}</td>
            <td>${open ? `In since ${esc(time(open.inAt))}` : '<span class="muted">Out</span>'}</td>
            <td><button class="small quiet" data-action="card-for" data-type="staff" data-id="${esc(s.id)}">${card ? 'New card' : 'Give card'}</button>
              <button class="small quiet" data-action="staff-edit" data-id="${esc(s.id)}">Edit</button></td></tr>`;
        }).join('') || '<tr><td colspan="8" class="empty">Nobody added yet. Add your instructors first.</td></tr>'}</tbody>
      </table>`;
  },

  classes() {
    return `
      <h1>Classes</h1>
      <div class="bar"><button data-action="class-new">Add a class</button><span class="muted">Click a class to change or remove it.</span></div>
      <div class="week">${WEEKDAYS.map((name, i) => `<div class="day"><h3>${name}</h3>${classesOn(state.classes, i + 1).map((k) => `
        <div class="class" data-action="class-edit" data-id="${esc(k.id)}" tabindex="0" role="button">
          <b>${esc(k.start)} ${esc(k.name)}</b>${esc(holderName(state, { holderType: 'staff', holderId: k.staffId }) ?? 'No instructor')}
          · ${esc(k.minutes)} min · ${esc(k.capacity)} places${k.room ? ` · ${esc(k.room)}` : ''}</div>`).join('') || '<p class="empty">No classes</p>'}</div>`).join('')}</div>`;
  },

  cards() {
    const rows = [...state.cards].sort((a, b) => (a.status !== 'active') - (b.status !== 'active') || (b.changedAt ?? 0) - (a.changedAt ?? 0));
    return `
      <h1>Cards</h1>
      <p class="muted">Members and staff tap a card at the front desk to check in and out, so they don't need their phone. Cards don't log anyone in to ${esc(BRAND)}: that still needs your email and password.</p>
      <div class="bar"><button data-action="card-new">Give out a card</button></div>
      <table>
        <thead><tr><th>Card number</th><th>Holder</th><th>Status</th><th class="hide-small">Since</th><th></th></tr></thead>
        <tbody>${rows.map((c) => `<tr><td><code>${esc(c.id)}</code></td>
          <td>${esc(holderName(state, c) ?? 'Removed')} ${c.holderType === 'staff' ? badge('staff', 'staff') : ''}</td>
          <td>${badge(c.status, { active: 'Works', lost: 'Lost, blocked', replaced: 'Replaced' }[c.status] ?? c.status)}</td>
          <td class="hide-small">${esc(date(c.changedAt ?? c.issuedAt))}</td>
          <td>${c.status === 'active' ? `<button class="small danger" data-action="card-lost" data-id="${esc(c.id)}">Report lost</button>` : ''}</td></tr>`).join('')
          || '<tr><td colspan="5" class="empty">No cards given out yet.</td></tr>'}</tbody>
      </table>`;
  },

  money() {
    const now = Date.now();
    const month = revenueByMonth(state.memberPayments, 1, now)[0];
    const payments = [...state.memberPayments].sort((a, b) => b.at - a.at).slice(0, 100);
    return `
      <h1>Plans and payments</h1>
      <div class="kpis">
        <div class="kpi"><b>${esc(kes(month.cents))}</b><span>received this month</span></div>
        <div class="kpi"><b>${month.count}</b><span>payments this month</span></div>
      </div>
      <h2>Membership plans</h2>
      <div class="bar"><button data-action="plan-new">Add a plan</button></div>
      <table>
        <thead><tr><th>Plan</th><th>Length</th><th class="num">Price</th><th></th></tr></thead>
        <tbody>${state.membershipPlans.map((p) => `<tr><td>${esc(p.name)}</td><td>${esc(planLabel(p))}</td>
          <td class="num">${esc(kes(p.price * 100))}</td><td><button class="small quiet" data-action="plan-edit" data-id="${esc(p.id)}">Edit</button></td></tr>`).join('')
          || '<tr><td colspan="4" class="empty">Add a plan, like Monthly or Day pass, before recording payments.</td></tr>'}</tbody>
      </table>
      <h2>Payments</h2>
      <div class="bar"><button data-action="pay">Record payment</button><button class="quiet" data-action="export-payments">Download CSV</button></div>
      <table>
        <thead><tr><th>Date</th><th>Member</th><th>For</th><th class="hide-small">How</th><th class="hide-small">Reference</th><th class="hide-small">Paid to</th><th class="num">Amount</th></tr></thead>
        <tbody>${payments.map((p) => `<tr><td>${esc(date(p.at))}</td><td>${esc(p.name)}</td><td>${esc(p.kind === 'coaching' ? 'Coaching' : p.planName)}</td>
          <td class="hide-small">${esc(p.method)}</td><td class="hide-small">${esc(p.reference)}</td><td class="hide-small">${esc(date(p.until - DAY))}</td>
          <td class="num">${esc(kes(p.cents))}</td></tr>`).join('') || '<tr><td colspan="7" class="empty">No payments yet.</td></tr>'}</tbody>
      </table>`;
  },

  checkin() {
    const set = settings();
    const problems = settingsProblems(set);
    const place = typeof set.lat === 'number' ? `${set.lat.toFixed(5)}, ${set.lng.toFixed(5)}` : 'Not set';
    return `
      <h1>Check-in</h1>
      <p class="muted">Choose how members can check in. Each way works on its own. Start with the printed code, and turn on more as the gym grows.</p>
      ${problems.length ? `<div class="result r-blocked">${problems.map(esc).join('<br>')}</div>` : ''}
      <div class="row gap">
        <div class="grow panel">
          <h2 class="flush">Ways to check in</h2>
          <ul class="list">${Object.entries(CHECKIN_METHODS).map(([k, label]) => `<li><label class="toggle"><input type="checkbox" data-action="method" data-id="${k}" ${set.methods[k] ? 'checked' : ''}> ${esc(label)}</label>
            <span class="muted">${esc(METHOD_NOTES[k])}</span></li>`).join('')}</ul>
        </div>
        <div class="grow panel">
          <h2 class="flush">Where the gym is</h2>
          <p class="muted">Needed only for checking in by the phone being near the gym.</p>
          <p>${esc(place)} · within ${esc(set.radius)} m</p>
          <button class="quiet small" data-action="place">Change</button>
          <h2>QR codes</h2>
          ${set.key ? `<p class="muted">Members scan these in the Gym Coach app.</p>
            <div class="bar">${set.methods.printedQr ? '<button class="small" data-action="print-qr">Show the printed code</button>' : ''}
            ${set.methods.rotatingQr ? '<a class="button small" href="#qr">Open the desk screen</a>' : ''}
            <button class="small quiet" data-action="new-key">Make new codes</button></div>`
            : '<button class="small" data-action="new-key">Make the gym\u2019s codes</button>'}
        </div>
      </div>`;
  },

  qr() {
    return `<div class="qr-screen"><h1>Scan to check in</h1><p class="muted">Open Gym Coach, tap Check in, and scan this code.</p>
      <canvas id="qr" width="360" height="360" aria-label="Check-in code"></canvas>
      <p id="qr-note" class="muted"></p><p><a href="#checkin">Back</a></p></div>`;
  },

  reports() {
    const now = Date.now();
    const counts = memberCounts(state, now);
    const days = visitsByDay(state.visits, 14, now);
    const hours = busiestHours(state.visits.filter((v) => v.inAt > now - 30 * DAY)).slice(5, 23);
    const money = revenueByMonth(state.memberPayments, 6, now);
    const stay = averageStay(state.visits.filter((v) => v.holderType === 'member'));
    const chart = (rows, value, tip) => {
      const max = Math.max(1, ...rows.map(value));
      return `<div class="chart">${rows.map((r) => `<div data-h="${(value(r) / max) * 100}" data-tip="${esc(tip(r))}"></div>`).join('')}</div>`;
    };
    const until = (c) => membershipOf(state, c.id)?.paidUntil ?? 0;
    const expiring = state.clients.filter((c) => memberStatus(state, c.id, now) === 'expiring').sort((a, b) => until(a) - until(b));
    const short = (ms, o) => new Date(ms).toLocaleDateString('en-GB', o);
    return `
      <h1>Reports</h1>
      <div class="kpis">
        <div class="kpi"><b>${counts.active + counts.expiring}</b><span>paid-up members</span></div>
        <div class="kpi"><b>${counts.expiring}</b><span>run out this week</span></div>
        <div class="kpi"><b>${counts.expired}</b><span>expired</span></div>
        <div class="kpi"><b>${days.at(-1).count}</b><span>visits today</span></div>
        <div class="kpi"><b>${stay == null ? '–' : `${stay} min`}</b><span>average stay</span></div>
        <div class="kpi"><b>${esc(kes(money.at(-1).cents))}</b><span>received this month</span></div>
      </div>
      <div class="row">
        <div class="grow panel"><h2 class="flush">Visits, last 14 days</h2>
          ${chart(days, (d) => d.count, (d) => `${short(d.day, { weekday: 'short', day: 'numeric', month: 'short' })}: ${d.count}`)}
          <div class="axis"><span>${esc(short(days[0].day, { day: 'numeric', month: 'short' }))}</span><span>Today</span></div></div>
        <div class="grow panel"><h2 class="flush">Busiest hours, last 30 days</h2>
          ${chart(hours, (h) => h.count, (h) => `${String(h.hour).padStart(2, '0')}:00: ${h.count} check-ins`)}
          <div class="axis"><span>05:00</span><span>14:00</span><span>22:00</span></div></div>
      </div>
      <div class="row gap">
        <div class="grow panel"><h2 class="flush">Money received, last 6 months</h2>
          ${chart(money, (m) => m.cents, (m) => `${short(m.month, { month: 'long' })}: ${kes(m.cents)}`)}
          <div class="axis">${money.map((m) => `<span>${esc(short(m.month, { month: 'short' }))}</span>`).join('')}</div></div>
        <div class="grow panel"><h2 class="flush">Running out this week</h2>
          <ul class="list">${expiring.map((c) => `<li><span>${esc(c.name)} <span class="muted">${esc(c.phone)}</span></span><span>${esc(date(lastPaidDay(membershipOf(state, c.id))))}</span></li>`).join('') || '<li class="empty">Nobody.</li>'}</ul></div>
      </div>
      <div class="bar gap"><button class="quiet" data-action="export-visits">Download visits as CSV</button></div>`;
  },
};

// Forms

function dialog(html, onSubmit, button = 'Save', danger = false) {
  const d = $('dialog');
  const form = $('dialog-form');
  form.innerHTML = `${html}<p class="error" id="form-error" role="alert"></p>
    <div class="actions"><button type="button" class="quiet" data-close>Cancel</button><button type="submit"${danger ? ' class="danger"' : ''}>${esc(button)}</button></div>`;
  form.onsubmit = async (e) => {
    e.preventDefault();
    const fields = Object.fromEntries(new FormData(form));
    try {
      const extra = await onSubmit(fields, e.submitter?.value);
      if (extra !== false) d.close();
    } catch (err) {
      $('form-error').textContent = err.message;
    }
  };
  form.querySelector('[data-close]').onclick = () => d.close();
  d.showModal();
  form.querySelector('input, select')?.focus();
}

const field = (name, label, value = '', attrs = '') =>
  `<label for="f-${name}">${label}</label><input id="f-${name}" name="${name}" value="${esc(value)}" ${attrs}>`;
const choice = (name, label, options, value) =>
  `<label for="f-${name}">${label}</label><select id="f-${name}" name="${name}">${options.map(([v, t]) =>
    `<option value="${esc(v)}" ${String(v) === String(value) ? 'selected' : ''}>${esc(t)}</option>`).join('')}</select>`;
const required = (v, what) => { if (!String(v ?? '').trim()) throw new Error(`Enter ${what}.`); return String(v).trim(); };

function memberForm(c) {
  dialog(`<h2>${c ? 'Edit member' : 'Add member'}</h2>
    ${field('name', 'Name', c?.name, 'required autocomplete="off"')}
    ${field('phone', 'Phone', c?.phone, 'inputmode="tel" autocomplete="off"')}
    ${field('goal', 'Goal', c?.goal, 'autocomplete="off"')}
    ${c ? '' : field('startDate', 'Start date', new Date().toISOString().slice(0, 10), 'type="date"')}
    <p class="muted">Injuries, plans and food are set in the Gym Coach app.</p>`, (f) => {
    const name = required(f.name, 'their name');
    if (c) return save([{ op: 'update', coll: 'clients', id: c.id, data: { name, phone: f.phone.trim(), goal: f.goal.trim() } }]);
    const m = newMember({ name, phone: f.phone.trim(), goal: f.goal.trim(), startDate: f.startDate }, Date.now());
    return save([{ op: 'set', coll: 'clients', id: m.id, data: m }]);
  });
}

function paymentForm(clientId) {
  const members = [...state.clients].sort((a, b) => a.name.localeCompare(b.name));
  const current = membershipOf(state, clientId)?.planId ?? state.membershipPlans[0]?.id;
  const plan = state.membershipPlans.find((p) => p.id === current) ?? state.membershipPlans[0];
  dialog(`<h2>Record payment</h2>
    ${choice('clientId', 'Member', members.map((c) => [c.id, c.name]), clientId)}
    ${choice('kind', 'Paid for', [['membership', 'Gym membership'], ['coaching', 'Coaching, to the instructor']], state.membershipPlans.length ? 'membership' : 'coaching')}
    <div id="for-membership">${state.membershipPlans.length
      ? choice('planId', 'Plan', state.membershipPlans.map((p) => [p.id, `${p.name} (${planLabel(p)}, ${kes(p.price * 100)})`]), plan?.id)
      : '<p class="muted">Add a membership plan under Plans and payments first.</p>'}</div>
    <div id="for-coaching">${field('months', 'Months of coaching', 1, 'type="number" min="1" max="24"')}</div>
    ${field('amount', 'Amount paid (KES)', plan?.price ?? '', 'inputmode="decimal" required')}
    ${choice('method', 'How they paid', METHODS.map((m) => [m, m]), 'M-Pesa')}
    ${field('reference', 'M-Pesa code or receipt number', '', 'autocomplete="off"')}
    <p class="muted" id="pay-preview"></p>`, (f) => save(recordPayment(state, f, Date.now())));
  const f = $('dialog-form').elements;
  const value = (n) => f.namedItem(n)?.value;
  const preview = () => {
    const coaching = value('kind') === 'coaching';
    $('for-membership').hidden = coaching;
    $('for-coaching').hidden = !coaching;
    try {
      const ops = recordPayment(state, { kind: value('kind'), clientId: value('clientId'), planId: value('planId'),
        months: value('months'), amount: 1, method: 'cash' }, Date.now());
      $('pay-preview').textContent = `${coaching ? 'Coaching' : 'Membership'} paid to ${date(ops[0].data.until - DAY)} after this.`;
    } catch { $('pay-preview').textContent = ''; }
  };
  if (f.namedItem('planId')) {
    f.namedItem('planId').onchange = () => {
      f.namedItem('amount').value = state.membershipPlans.find((x) => x.id === value('planId'))?.price ?? '';
      preview();
    };
  }
  f.namedItem('kind').onchange = preview;
  f.namedItem('months').oninput = preview;
  f.namedItem('clientId').onchange = preview;
  preview();
}

function staffForm(s) {
  dialog(`<h2>${s ? 'Edit' : 'Add a person'}</h2>
    ${field('name', 'Name', s?.name, 'required autocomplete="off"')}
    ${choice('role', 'Role', ROLES.map((r) => [r, r[0].toUpperCase() + r.slice(1)]), s?.role ?? 'instructor')}
    ${field('phone', 'Phone', s?.phone, 'inputmode="tel" autocomplete="off"')}
    ${field('email', 'Email', s?.email, 'type="email" autocomplete="off"')}
    ${field('specialties', 'Teaches', s?.specialties, 'placeholder="Strength, yoga, boxing" autocomplete="off"')}
    ${s ? choice('active', 'Still working here', [['yes', 'Yes'], ['no', 'No, they left']], s.active === false ? 'no' : 'yes') : ''}`, (f) => {
    const id = s?.id ?? newId('s-');
    const data = { id, name: required(f.name, 'their name'), role: f.role, phone: f.phone.trim(), email: f.email.trim(),
      specialties: f.specialties.trim(), active: f.active !== 'no' };
    const ops = [{ op: 'set', coll: 'staff', id, data }];
    // Someone who left can't open the gym with their card.
    const card = activeCard(state, 'staff', id);
    if (!data.active && card) ops.push({ op: 'update', coll: 'cards', id: card.id, data: { status: 'replaced', changedAt: Date.now() } });
    return save(ops);
  });
}

function classForm(k) {
  const instructors = state.staff.filter((s) => s.active !== false);
  dialog(`<h2>${k ? 'Change class' : 'Add a class'}</h2>
    ${field('name', 'Class', k?.name, 'required placeholder="Morning HIIT" autocomplete="off"')}
    ${choice('staffId', 'Instructor', [['', 'Nobody yet'], ...instructors.map((s) => [s.id, s.name])], k?.staffId ?? '')}
    ${choice('weekday', 'Day', WEEKDAYS.map((d, i) => [i + 1, d]), k?.weekday ?? 1)}
    ${field('start', 'Starts', k?.start ?? '06:00', 'type="time" required')}
    ${field('minutes', 'Minutes', k?.minutes ?? 60, 'type="number" min="5" max="600" required')}
    ${field('capacity', 'Places', k?.capacity ?? 15, 'type="number" min="1" max="500" required')}
    ${field('room', 'Room', k?.room, 'autocomplete="off"')}
    ${k ? '<p><button type="submit" value="delete" class="danger small" formnovalidate>Remove this class</button></p>' : ''}`, (f, button) => {
    if (button === 'delete') return save([{ op: 'delete', coll: 'classes', id: k.id }]);
    const id = k?.id ?? newId('k-');
    const data = { id, name: required(f.name, 'the class'), staffId: f.staffId || null, weekday: Number(f.weekday),
      start: f.start, minutes: Number(f.minutes), capacity: Number(f.capacity), room: f.room.trim() };
    const other = clash(state.classes, data);
    if (other) throw new Error(`${holderName(state, { holderType: 'staff', holderId: data.staffId })} already teaches ${other.name} at ${other.start} that day.`);
    return save([{ op: 'set', coll: 'classes', id, data }]);
  });
}

function planForm(p) {
  dialog(`<h2>${p ? 'Edit plan' : 'Add a plan'}</h2>
    ${field('name', 'Name', p?.name, 'required placeholder="Monthly" autocomplete="off"')}
    ${field('count', 'Length', p?.count ?? 1, 'type="number" min="1" max="36" required')}
    ${choice('unit', 'In', [['month', 'Months'], ['day', 'Days']], p?.unit ?? 'month')}
    ${field('price', 'Price (KES)', p?.price, 'inputmode="decimal" required')}
    ${p ? '<p><button type="submit" value="delete" class="danger small" formnovalidate>Remove this plan</button> <span class="muted">Past payments keep its name.</span></p>' : ''}`, (f, button) => {
    if (button === 'delete') return save([{ op: 'delete', coll: 'membershipPlans', id: p.id }]);
    const price = Number(f.price);
    if (!(price > 0)) throw new Error('Enter the price.');
    const id = p?.id ?? newId('mp-');
    return save([{ op: 'set', coll: 'membershipPlans', id, data: { id, name: required(f.name, 'a name'), unit: f.unit, count: Number(f.count), price } }]);
  });
}

function cardForm(holderType, holderId) {
  const people = [
    ...[...state.clients].sort((a, b) => a.name.localeCompare(b.name)).map((c) => [`member:${c.id}`, c.name]),
    ...state.staff.filter((s) => s.active !== false).map((s) => [`staff:${s.id}`, `${s.name} (${s.role})`]),
  ];
  dialog(`<h2>Give out a card</h2>
    ${choice('who', 'Card for', people, holderId ? `${holderType}:${holderId}` : people[0]?.[0])}
    ${field('number', 'Tap the new card on the reader now', '', 'required autocomplete="off" placeholder="Card number"')}
    <p class="muted">If they had a card before, it stops working.</p>`, (f) => {
    const [type, id] = f.who.split(':');
    return save(enrolCard(state, { number: f.number, holderType: type, holderId: id }, Date.now()));
  });
  const n = $('dialog-form').elements.namedItem('number');
  n.focus();
  // A reader ends with Enter, which would save before they check the name.
  n.addEventListener('keydown', (e) => { if (e.key === 'Enter') { e.preventDefault(); n.blur(); } });
}

function settings() {
  return { ...DEFAULT_SETTINGS, ...(state.officeSettings.find((x) => x.id === 'checkIn') ?? {}) };
}

function saveSettings(change) {
  const next = { ...settings(), ...change, id: 'checkIn' };
  return save([{ op: 'set', coll: 'officeSettings', id: 'checkIn', data: next }]);
}

function placeForm() {
  const s = settings();
  dialog(`<h2>Where the gym is</h2>
    ${field('lat', 'Latitude', s.lat ?? '', 'inputmode="decimal" placeholder="-1.29207"')}
    ${field('lng', 'Longitude', s.lng ?? '', 'inputmode="decimal" placeholder="36.82195"')}
    <p><button type="button" class="small quiet" id="here">Use this computer\u2019s location</button></p>
    ${field('radius', 'Counts as at the gym within (metres)', s.radius, 'type="number" min="20" max="2000" required')}
    <p class="muted">Copy the numbers from Google Maps: press and hold on the gym, and they show at the top.</p>`, (f) => {
    const lat = Number(f.lat); const lng = Number(f.lng); const radius = Number(f.radius);
    if (!(Math.abs(lat) <= 90 && Math.abs(lng) <= 180) || f.lat === '' || f.lng === '') throw new Error('Enter the latitude and longitude.');
    if (!(radius >= 20 && radius <= 2000)) throw new Error('Enter a distance between 20 and 2,000 metres.');
    return saveSettings({ lat, lng, radius });
  });
  $('here').onclick = () => {
    if (!navigator.geolocation) return ($('form-error').textContent = 'This browser can\u2019t give its location.');
    navigator.geolocation.getCurrentPosition((p) => {
      const f = $('dialog-form').elements;
      f.namedItem('lat').value = p.coords.latitude.toFixed(6);
      f.namedItem('lng').value = p.coords.longitude.toFixed(6);
    }, () => { $('form-error').textContent = 'The location wasn\u2019t shared. Type the numbers instead.'; });
  };
}

function drawQr(canvas, text) {
  const q = qrcode(0, 'M');
  q.addData(text);
  q.make();
  const n = q.getModuleCount();
  const size = canvas.width;
  const cell = Math.floor(size / (n + 8));
  const offset = Math.floor((size - cell * n) / 2);
  const g = canvas.getContext('2d');
  if (!g) return;
  g.fillStyle = '#fff';
  g.fillRect(0, 0, size, size);
  g.fillStyle = '#000';
  for (let r = 0; r < n; r++) for (let c = 0; c < n; c++) if (q.isDark(r, c)) g.fillRect(offset + c * cell, offset + r * cell, cell, cell);
}

async function printedQr() {
  const text = await qrText(settings().key, gymId, 'P');
  dialog(`<h2>Your printed check-in code</h2><p class="muted">Print it and put it up at the entrance. Members scan it in the Gym Coach app.</p>
    <canvas id="print-qr" width="320" height="320" aria-label="Printed check-in code"></canvas>
    <p><button type="button" class="small quiet" id="print">Print</button></p>`, () => true, 'Done');
  drawQr($('print-qr'), text);
  $('print').onclick = () => { try { print(); } catch { /* the demo's frame refuses */ } };
}

// The desk screen: a new code every 30 seconds.
function startQrScreen() {
  clearInterval(qrTimer);
  let shown = null;
  const tick = async () => {
    const canvas = $('qr');
    if (!canvas || page() !== 'qr') return clearInterval(qrTimer);
    const s = settings();
    if (!s.methods.rotatingQr || !s.key) {
      $('qr-note').textContent = 'Turn on the changing QR code, and make the gym\u2019s codes, under Check-in.';
      return;
    }
    const slot = slotAt(Date.now());
    if (slot !== shown) {
      shown = slot;
      drawQr(canvas, await qrText(s.key, gymId, slot));
    }
    $('qr-note').textContent = `New code in ${Math.ceil(((slot + 1) * SLOT_MS - Date.now()) / 1000)} seconds.`;
  };
  tick();
  qrTimer = setInterval(tick, 1000);
}

function download(name, rows) {
  const url = URL.createObjectURL(new Blob([toCsv(rows)], { type: 'text/csv' }));
  const a = Object.assign(document.createElement('a'), { href: url, download: name });
  document.body.append(a); a.click(); a.remove();
  setTimeout(() => URL.revokeObjectURL(url), 1000);
}

// Clicks

const ACTIONS = {
  in: (b) => save(checkIn(state, { holderType: b.dataset.type, holderId: b.dataset.id }, Date.now(), 'desk')).then(() => { search = ''; render(); }),
  out: (b) => save(checkOut(state.visits.find((v) => v.id === b.dataset.id), Date.now())),
  'out-all': () => dialog('<h2>Check everyone out?</h2><p>Everyone still checked in is checked out now, as at closing time.</p>',
    () => save(checkOutEveryone(state, Date.now())), 'Check everyone out'),
  'member-new': () => memberForm(),
  'member-edit': (b) => memberForm(state.clients.find((c) => c.id === b.dataset.id)),
  pay: (b) => paymentForm(b.dataset.id),
  'staff-new': () => staffForm(),
  'staff-edit': (b) => staffForm(state.staff.find((s) => s.id === b.dataset.id)),
  'class-new': () => classForm(),
  'class-edit': (b) => classForm(state.classes.find((k) => k.id === b.dataset.id)),
  'plan-new': () => planForm(),
  'plan-edit': (b) => planForm(state.membershipPlans.find((p) => p.id === b.dataset.id)),
  'card-new': () => cardForm(),
  method: (b) => saveSettings({ methods: { ...settings().methods, [b.dataset.id]: b.checked } }),
  'new-key': () => dialog(`<h2>${settings().key ? 'Make new codes?' : 'Make the gym\u2019s codes'}</h2>
    <p>${settings().key ? 'Printed codes stop working, so print the new one straight away.' : 'This makes the key that signs your QR codes.'}</p>`,
    () => saveSettings({ key: newKey() }), settings().key ? 'Make new codes' : 'Make codes'),
  place: () => placeForm(),
  'print-qr': () => printedQr(),
  'card-for': (b) => cardForm(b.dataset.type, b.dataset.id),
  'card-lost': (b) => dialog(`<h2>Block this card?</h2><p>Card <code>${esc(b.dataset.id)}</code> belongs to ${esc(holderName(state, state.cards.find((c) => c.id === b.dataset.id)) ?? 'nobody now')}. Once blocked, it won\u2019t check anyone in and can\u2019t be given out again.</p>`,
    () => save(blockCard(b.dataset.id, Date.now())), 'Block card', true),
  'export-members': () => download('members.csv', [['Name', 'Phone', 'Membership', 'Paid to', 'Coaching paid to'],
    ...state.clients.map((c) => [c.name, c.phone, STATUS[memberStatus(state, c.id, Date.now())], date(lastPaidDay(membershipOf(state, c.id))), date(lastPaidDay(c))])]),
  'export-payments': () => download('payments.csv', [['Date', 'Member', 'Plan', 'How', 'Reference', 'Amount (KES)', 'Paid to'],
    ...state.memberPayments.sort((a, b) => a.at - b.at).map((p) => [date(p.at), p.name, p.planName, p.method, p.reference, p.cents / 100, date(p.until - DAY)])]),
  'export-visits': () => download('visits.csv', [['Name', 'Member or staff', 'In', 'Out', 'How'],
    ...state.visits.sort((a, b) => a.inAt - b.inAt).map((v) => [v.name, v.holderType, new Date(v.inAt).toLocaleString('en-GB'), v.outAt ? new Date(v.outAt).toLocaleString('en-GB') : '', v.via])]),
};

document.addEventListener('click', (e) => {
  const b = e.target.closest('[data-action]');
  if (b && state && ACTIONS[b.dataset.action]) ACTIONS[b.dataset.action](b);
  else if (page() === 'desk' && !e.target.closest('input, select, textarea, button, a, dialog')) $('tap')?.focus();
});
document.addEventListener('keydown', (e) => {
  if (e.key === 'Enter' && e.target.matches?.('.class')) e.target.click();
});

// Rendering

const page = () => (location.hash.slice(1) in PAGES ? location.hash.slice(1) : 'desk');

function render() {
  if (!state) return;
  const name = page();
  for (const a of $('nav').querySelectorAll('a')) {
    if (a.hash === `#${name}`) a.setAttribute('aria-current', 'page'); else a.removeAttribute('aria-current');
  }
  const focused = document.activeElement?.id;
  const caret = document.activeElement?.selectionStart;
  $('main').innerHTML = PAGES[name]();
  // Set here, because the site's security policy refuses style attributes.
  for (const bar of $('main').querySelectorAll('[data-h]')) bar.style.height = `${bar.dataset.h}%`;
  wire(name);
  if (name === 'qr') startQrScreen();
  if (focused && $(focused) && $('dialog').open === false) {
    $(focused).focus();
    if (caret != null && $(focused).setSelectionRange) $(focused).setSelectionRange(caret, caret);
  } else if (name === 'desk' && !$('dialog').open) $('tap').focus();
}

function wire(name) {
  const find = $('find');
  if (find) find.oninput = () => { search = find.value; render(); };
  const filter = $('member-filter');
  if (filter) filter.onchange = () => { memberFilter = filter.value; render(); };
  if (name === 'desk') {
    const t = $('tap');
    t.onkeydown = async (e) => {
      if (e.key !== 'Enter') return;
      e.preventDefault();
      const value = t.value;
      t.value = '';
      if (!value.trim()) return;
      const now = Date.now();
      const result = tap(state, value, now);
      lastTap = { ...result, at: now };
      try { await save(result.ops); } catch { lastTap = { kind: 'blocked', message: 'That tap wasn\u2019t saved. Tap again.', at: now }; }
      render();
    };
  }
}

addEventListener('hashchange', () => { search = ''; render(); });
// Changes that came in while a form was open.
$('dialog').addEventListener('close', () => render());

// Logging in, and gyms that haven't switched it on

function signedOutPage(message = '') {
  $('nav').hidden = true;
  $('logout').hidden = true;
  $('main').innerHTML = `<div class="center panel">
    <h1>Log in to ${esc(BRAND)}</h1>
    <p class="muted">${esc(TAGLINE)}. Use the email and password of your Gym Coach instructor login.</p>
    <form id="login">
      <label for="email">Email</label><input id="email" type="email" autocomplete="username" required>
      <label for="password">Password</label><input id="password" type="password" autocomplete="current-password" required>
      <button type="submit">Log in</button>
      <p class="error" role="alert" id="login-error">${esc(message)}</p>
    </form>
    <p><button type="button" class="quiet" id="forgot">Forgot your password?</button></p>
    <p class="muted"><a href="?demo">Try the demo</a> with made-up members.</p></div>`;
  $('login').onsubmit = async (e) => {
    e.preventDefault();
    $('login-error').textContent = '';
    try { await store.signIn($('email').value, $('password').value); } catch (err) {
      $('login-error').textContent = /invalid|wrong|not-found/.test(err.code ?? '') ? 'The email or password isn\u2019t right.' : 'Logging in didn\u2019t work. Check your connection and try again.';
    }
  };
  $('forgot').onclick = async () => {
    if (!$('email').value) return ($('login-error').textContent = 'Enter your email first.');
    await store.resetPassword($('email').value).catch(() => {});
    $('login-error').textContent = 'If that email has a login, a link to reset the password is on its way.';
  };
}

function messagePage(title, text) {
  $('nav').hidden = true;
  $('logout').hidden = false;
  $('main').innerHTML = `<div class="center panel"><h1>${esc(title)}</h1><p>${text}</p><p class="muted"><a href="?demo">See the demo</a></p></div>`;
}

async function start() {
  if (DEMO) {
    store = (await import('./demo-store.js')).demoStore();
    $('demo-note').hidden = false;
  } else {
    store = (await import('./firebase-store.js')).firebaseStore();
  }
  $('logout').onclick = () => store.signOut();
  store.onSession((s) => {
    state = null;
    $('gym-name').textContent = s.gymName ?? '';
    gymId = s.gymId ?? null;
    if (s.kind === 'signedOut') return signedOutPage();
    if (s.kind === 'notOwner') return messagePage('This login can\u2019t open the office', `${esc(BRAND)} opens with the gym owner\u2019s Gym Coach login, not a client\u2019s.`);
    if (s.kind === 'locked') return messagePage('Your Gym Coach fee is overdue', `${esc(BRAND)} opens again once the Gym Coach monthly fee is paid.`);
    if (s.kind === 'off') return messagePage(`${BRAND} isn\u2019t switched on for your gym`, `${esc(BRAND)} is a paid add-on for gyms that use Gym Coach. It isn\u2019t part of the Gym Coach monthly fee. Contact Ayopa to switch it on${s.activeUntil ? '. Your last period ended on ' + esc(date(s.activeUntil)) : ''}.`);
    if (s.kind === 'problem') return messagePage('Something went wrong', `${esc(s.message)}. Reload the page to try again.`);
    $('nav').hidden = false;
    $('logout').hidden = store.demo;
    $('main').innerHTML = '<p role="status">Loading your gym…</p>';
    store.watch((next) => { state = next; if (!$('dialog').open) render(); },
      (e) => messagePage('Your gym\u2019s records didn\u2019t open', `${esc(e.message)}. Reload the page to try again.`));
  });
}

start();
