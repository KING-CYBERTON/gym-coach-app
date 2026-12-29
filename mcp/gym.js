// What an agent can see and do in one gym. The records are the ones in
// `lib/models.dart`, and the rules follow `lib/store.dart`: change them together.
// The app stops loading a whole gym over one record it can't read, so nothing
// is saved here that `tools.js` hasn't checked.
import { randomBytes } from 'node:crypto';
import { FieldPath, FieldValue } from 'firebase-admin/firestore';

/** Something the person can put right, worded for them. */
export class Problem extends Error {}

const DAY = 24 * 60 * 60 * 1000;
/** Kenya is three hours ahead of UTC all year. */
const KENYA = 3 * 60 * 60 * 1000;
export const dayIn = (ms) => new Date(ms + KENYA).toISOString().slice(0, 10);
const midnight = (day) => Date.parse(`${day}T00:00:00Z`) - KENYA;
const addDays = (day, n) => new Date(Date.parse(day) + n * DAY).toISOString().slice(0, 10);
const daysBetween = (a, b) => Math.round((Date.parse(b) - Date.parse(a)) / DAY);

export const WEEKDAYS = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const names = (days) => [...(days ?? [])].sort().map((d) => WEEKDAYS[d - 1]);
const numbers = (days) => [...new Set(days.map((d) => WEEKDAYS.indexOf(d) + 1))].sort();

export const STAGES = {
  week1: 'Week 1', weeks2to4: 'Weeks 2 to 4', month2: 'Month 2', month3: 'Month 3 and up',
};
export const MEAL_TIMES = ['breakfast', 'morning', 'lunch', 'afternoon', 'dinner'];

const lastDayOf = (year, month) => new Date(Date.UTC(year, month, 0)).getUTCDate();

/** As `_fullMonthsBetween`: from the 31st, a shorter month ends on its last day. */
function fullMonths(from, to) {
  const [y1, m1, d1] = from.split('-').map(Number);
  const [y2, m2, d2] = to.split('-').map(Number);
  const months = (y2 - y1) * 12 + m2 - m1;
  return d2 >= Math.min(d1, lastDayOf(y2, m2)) ? months : months - 1;
}

export function monthAfter(day) {
  const [y, m, d] = day.split('-').map(Number);
  const [year, month] = m === 12 ? [y + 1, 1] : [y, m + 1];
  const two = (n) => String(n).padStart(2, '0');
  return `${year}-${two(month)}-${two(Math.min(d, lastDayOf(year, month)))}`;
}

export function stageOn(start, today) {
  const months = fullMonths(start, today);
  if (months >= 2) return 'month3';
  if (months === 1) return 'month2';
  return daysBetween(start, today) < 7 ? 'week1' : 'weeks2to4';
}

function timeIn(start, today) {
  const days = daysBetween(start, today);
  if (days < 0) return 'Not started';
  const months = fullMonths(start, today);
  return months >= 1 ? `Month ${months + 1}` : `Week ${Math.floor(days / 7) + 1}`;
}

const startOf = (client) => client.startDate.slice(0, 10);
/** The last day that is paid for. */
const paidThrough = (client) =>
  typeof client.paidUntil === 'number' ? dayIn(client.paidUntil - 1) : null;

const sum = (list, of) => list.reduce((n, x) => n + of(x), 0);
const setsDone = (w) => sum(w.items, (i) => i.done);
const setsTotal = (w) => sum(w.items, (i) => i.target.sets);
const newestFirst = (a, b) => Date.parse(b.startedAt) - Date.parse(a.startedAt);
const byName = (a, b) => a.name.toLowerCase().localeCompare(b.name.toLowerCase());
const newId = () => Date.now().toString(36) + randomBytes(5).toString('hex');

const showTarget = (t, timed) => ({
  sets: t.sets, [timed ? 'seconds' : 'reps']: t.reps, kg: t.kg, rest_seconds: t.rest,
});
const sameTarget = (a, b) => ['sets', 'reps', 'kg', 'rest'].every((k) => a[k] === b[k]);
/** `given` in the tools' words, over `base` in the app's. */
const readTarget = (given, base) => ({
  sets: given.sets ?? base.sets,
  reps: given.reps ?? base.reps,
  kg: given.kg ?? base.kg,
  rest: given.rest_seconds ?? base.rest,
});
const NEW_TARGET = { sets: 3, reps: 10, kg: 0, rest: 60 };

const usableDays = (plan) => (plan?.days ?? []).filter((d) => d.items.length > 0);
const exercisesIn = (days) => [...new Set(days.flatMap((d) => d.items.map((i) => i.exerciseId)))];

/** The plan day after their last workout, so a missed session skips nothing. */
function nextDay(client, plan, workouts) {
  const days = usableDays(plan);
  if (days.length === 0) return null;
  const last = workouts
    .filter((w) => w.clientId === client.id && w.planId === client.planId && setsDone(w) > 0)
    .sort(newestFirst)[0];
  return days[last ? (last.dayIndex + 1) % days.length : 0];
}

export class Gym {
  constructor(db, id, now = () => new Date()) {
    Object.assign(this, { db, id, now, ref: db.collection('gyms').doc(id) });
  }

  get today() {
    return dayIn(this.now().getTime());
  }

  /**
   * Follows `runs` in `firestore.rules`, which don't apply to this code, and
   * `assistantOpen` in `functions/billing.js`: the assistant is an add-on that
   * is paid for and then switched on in the app. Returns the gym's billing.
   */
  async checkOpen() {
    const [login, billing, modules] = await Promise.all(
      ['users', 'billing', 'modules'].map((name) => this.db.doc(`${name}/${this.id}`).get()),
    );
    if (login.data()?.gymId !== this.id) throw new Problem('This gym no longer exists.');
    const locksAt = billing.data()?.locksAt;
    if (locksAt && locksAt.toDate() <= this.now()) {
      throw new Problem('The gym is locked because its monthly Gym Coach fee is late. The instructor can pay on the Gym Coach website. Nothing is lost, and everything opens again after payment.');
    }
    const { assistantPaidUntil: paidUntil, assistantOn } = modules.data() ?? {};
    if (!(paidUntil?.toDate() > this.now())) {
      throw new Problem("The Claude assistant is a paid add-on, and it isn't paid for now. The instructor can pay for it on the Gym Coach website, then switch it on in the app.");
    }
    if (assistantOn !== true) {
      throw new Problem('The Claude assistant is switched off. The instructor can switch it on in the Gym Coach app: open the account menu and choose Claude assistant.');
    }
    return billing.data();
  }

  async #all(name) {
    return (await this.ref.collection(name).get()).docs.map((d) => d.data());
  }

  /** As in the app, five weeks is enough to know which plan day comes next. */
  async #recent(days = 35) {
    const from = new Date(this.now().getTime() - days * DAY).toISOString();
    const found = await this.ref.collection('workouts').where('startedAt', '>', from).get();
    return found.docs.map((d) => d.data()).sort(newestFirst);
  }

  async #one(name, id, what, tx) {
    const ref = this.ref.collection(name).doc(id);
    const data = (await (tx ? tx.get(ref) : ref.get())).data();
    if (!data) throw new Problem(`There is no ${what} with the id ${id}.`);
    return data;
  }

  #summary(client, plans, workouts) {
    const { today } = this;
    const plan = plans.get(client.planId);
    const paid = paidThrough(client);
    const last = workouts.find((w) => w.clientId === client.id && setsDone(w) > 0);
    return {
      id: client.id,
      name: client.name,
      goal: client.goal,
      injuries: client.injuries,
      start_date: startOf(client),
      time_in: timeIn(startOf(client), today),
      stage: stageOn(startOf(client), today),
      training_days: names(client.trainingDays),
      plan: plan ? { id: plan.id, name: plan.name, stage: plan.stage } : null,
      next_workout: nextDay(client, plan, workouts)?.name ?? null,
      last_workout: last ? dayIn(Date.parse(last.startedAt)) : null,
      paid_through: paid,
      payment: paid === null ? 'never recorded' : paid < today ? 'overdue' : 'paid',
    };
  }

  // Reading

  async overview(fee) {
    const [gym, clients, planList, workouts] = await Promise.all([
      this.ref.get(), this.#all('clients'), this.#all('plans'), this.#recent(),
    ]);
    const plans = new Map(planList.map((p) => [p.id, p]));
    const people = clients.sort(byName).map((c) => this.#summary(c, plans, workouts));
    const nameOf = new Map(clients.map((c) => [c.id, c.name]));
    const brief = (test) => people.filter(test).map(({ id, name }) => ({ id, name }));
    const month = workouts.filter((w) => setsDone(w) > 0
      && Date.parse(w.startedAt) > this.now().getTime() - 30 * DAY);
    const quietSince = addDays(this.today, -14);
    return {
      gym: gym.data()?.name ?? '',
      today: this.today,
      clients: clients.length,
      training_today: workouts
        .filter((w) => dayIn(Date.parse(w.startedAt)) === this.today)
        .reverse()
        .map((w) => ({
          client_id: w.clientId,
          name: nameOf.get(w.clientId) ?? 'Removed client',
          workout: w.dayName,
          sets_done: setsDone(w),
          sets_total: setsTotal(w),
          now_on: w.finishedAt ? null : w.items[w.current]?.name ?? null,
          finished: w.finishedAt != null,
        })),
      last_30_days: {
        workouts: month.length,
        clients_who_trained: new Set(month.map((w) => w.clientId)).size,
        sets: sum(month, setsDone),
      },
      needs_attention: {
        payment_overdue: brief((c) => c.payment === 'overdue'),
        payment_never_recorded: brief((c) => c.payment === 'never recorded'),
        no_plan: brief((c) => !c.plan),
        plan_for_another_stage: people
          .filter((c) => c.plan && c.plan.stage !== c.stage)
          .map((c) => ({ id: c.id, name: c.name, time_in: c.time_in, plan: c.plan.name, plan_stage: STAGES[c.plan.stage] })),
        no_workout_in_14_days: brief((c) => c.start_date < quietSince
          && (!c.last_workout || c.last_workout < quietSince)),
      },
      gym_coach_fee: fee?.paidUntil
        ? { paid_until: dayIn(fee.paidUntil.toMillis()), locks_on: dayIn(fee.locksAt.toMillis()) } : null,
    };
  }

  async clients(search = '') {
    const [clients, plans, workouts] = await Promise.all([
      this.#all('clients'), this.#all('plans'), this.#recent(),
    ]);
    const byId = new Map(plans.map((p) => [p.id, p]));
    const wanted = search.trim().toLowerCase();
    return {
      clients: clients.filter((c) => c.name.toLowerCase().includes(wanted))
        .sort(byName).map((c) => this.#summary(c, byId, workouts)),
    };
  }

  async client(id) {
    const [client, plans, exercises, workouts, food] = await Promise.all([
      this.#one('clients', id, 'client'), this.#all('plans'), this.#all('exercises'),
      this.#recent(), this.ref.collection('foodPlans').doc(id).get(),
    ]);
    const byId = new Map(plans.map((p) => [p.id, p]));
    const plan = byId.get(client.planId);
    return {
      ...this.#summary(client, byId, workouts),
      plan: plan ? this.#showPlan(plan, exercises, client.overrides) : null,
      food_plan: this.#showFood(food.data()),
      recent_workouts: workouts.filter((w) => w.clientId === id).slice(0, 5).map(this.#showWorkout),
    };
  }

  async workouts(clientId, days) {
    await this.#one('clients', clientId, 'client');
    const from = this.now().getTime() - days * DAY;
    // Filtered here, because Firestore would need an index for both at once.
    const found = await this.ref.collection('workouts').where('clientId', '==', clientId).get();
    const all = found.docs.map((d) => d.data())
      .filter((w) => Date.parse(w.startedAt) >= from).sort(newestFirst);
    return { workouts: all.slice(0, 100).map(this.#showWorkout), more: all.length > 100 };
  }

  #showWorkout = (w) => ({
    date: dayIn(Date.parse(w.startedAt)),
    workout: w.dayName,
    finished: w.finishedAt != null,
    exercises: w.items.map((i) => ({
      name: i.name, sets_done: i.done, target: showTarget(i.target, i.timed),
    })),
  });

  #showPlan(plan, exercises, overrides) {
    const byId = new Map(exercises.map((e) => [e.id, e]));
    return {
      id: plan.id,
      name: plan.name,
      stage: plan.stage,
      days: plan.days.map((d) => ({
        name: d.name,
        items: d.items.map((i) => {
          const e = byId.get(i.exerciseId);
          const own = overrides?.[i.id];
          return {
            item_id: i.id,
            exercise_id: i.exerciseId,
            exercise: e?.name ?? 'Removed exercise',
            ...showTarget(own ?? i.target, e?.timed),
            ...(own ? { only_for_this_client: true, plan_says: showTarget(i.target, e?.timed) } : {}),
          };
        }),
      })),
    };
  }

  #showFood(food) {
    if (!food) return null;
    return {
      daily_calories: food.calories || null,
      advice: food.advice,
      meals: food.meals.map((m) => ({
        time: m.time, food: m.food, calories: m.calories || null,
        days: m.days.length ? names(m.days) : 'every day',
      })),
    };
  }

  async plans() {
    const [plans, exercises, clients] = await Promise.all([
      this.#all('plans'), this.#all('exercises'), this.#all('clients'),
    ]);
    const order = Object.keys(STAGES);
    return {
      plans: plans
        .sort((a, b) => order.indexOf(a.stage) - order.indexOf(b.stage) || byName(a, b))
        .map((p) => ({
          ...this.#showPlan(p, exercises),
          clients: clients.filter((c) => c.planId === p.id).sort(byName)
            .map(({ id, name }) => ({ id, name })),
        })),
    };
  }

  async exercises() {
    return {
      exercises: (await this.#all('exercises')).sort(byName).map((e) => ({
        id: e.id, name: e.name, note: e.note, counted_in: e.timed ? 'seconds' : 'reps',
        has_video: Boolean(e.videoPath),
      })),
    };
  }

  // Changing. Only the fields that change are written, so nothing an open app
  // saved at the same moment is lost.

  async saveClient({ client_id: id, name, goal, injuries, start_date: start, training_days: days }) {
    const changes = {
      ...(name !== undefined && { name }),
      ...(goal !== undefined && { goal }),
      ...(injuries !== undefined && { injuries }),
      ...(start !== undefined && { startDate: `${start}T00:00:00.000` }),
      ...(days !== undefined && { trainingDays: numbers(days) }),
    };
    if (id) {
      if (Object.keys(changes).length === 0) throw new Problem('Nothing to change was given.');
      await this.db.runTransaction(async (tx) => {
        await this.#one('clients', id, 'client', tx);
        tx.update(this.ref.collection('clients').doc(id), changes);
      });
      return { client_id: id, saved: true };
    }
    if (!name) throw new Problem('A new client needs a name.');
    const added = newId();
    await this.ref.collection('clients').doc(added).create({
      id: added, goal: '', injuries: '', startDate: `${this.today}T00:00:00.000`,
      planId: null, inviteCode: null, paidUntil: null, overrides: {}, unlocked: [],
      trainingDays: [], ...changes,
    });
    return { client_id: added, added: true };
  }

  assignPlan({ client_id: id, plan_id: planId }) {
    return this.db.runTransaction(async (tx) => {
      const client = await this.#one('clients', id, 'client', tx);
      const plan = planId ? await this.#one('plans', planId, 'plan', tx) : null;
      if ((client.planId ?? null) === planId) return { client_id: id, already: true };
      const exercises = exercisesIn(plan?.days ?? []);
      tx.update(this.ref.collection('clients').doc(id), {
        planId,
        // Their own numbers belonged to the plan before.
        overrides: {},
        ...(exercises.length && { unlocked: FieldValue.arrayUnion(...exercises) }),
      });
      return { client_id: id, plan: plan?.name ?? null };
    });
  }

  setClientTarget({ client_id: id, item_id: itemId, reset, ...given }) {
    const changed = Object.values(given).some((v) => v !== undefined);
    if (Boolean(reset) === changed) {
      throw new Problem('Give the numbers to change, or reset, and not both.');
    }
    return this.db.runTransaction(async (tx) => {
      const client = await this.#one('clients', id, 'client', tx);
      if (!client.planId) throw new Problem('This client has no plan yet.');
      const plan = await this.#one('plans', client.planId, 'plan', tx);
      const item = plan.days.flatMap((d) => d.items).find((i) => i.id === itemId);
      if (!item) throw new Problem("That exercise isn't in this client's plan.");
      const target = reset ? item.target
        : readTarget(given, client.overrides?.[itemId] ?? item.target);
      tx.update(this.ref.collection('clients').doc(id), new FieldPath('overrides', itemId),
        sameTarget(target, item.target) ? FieldValue.delete() : target);
      return { client_id: id, item_id: itemId, target: showTarget(target, false) };
    });
  }

  /** Paying early loses no days, and paying late counts from today. */
  recordPayment({ client_id: id, paid_through: day }) {
    return this.db.runTransaction(async (tx) => {
      const client = await this.#one('clients', id, 'client', tx);
      const before = paidThrough(client);
      const { today } = this;
      const through = day ?? monthAfter(before && before >= today ? before : today);
      tx.update(this.ref.collection('clients').doc(id), { paidUntil: midnight(addDays(through, 1)) });
      return { client_id: id, name: client.name, paid_through: through, before };
    });
  }

  saveExercise({ exercise_id: id, name, note, counted_in: unit }) {
    const changes = {
      ...(name !== undefined && { name }),
      ...(note !== undefined && { note }),
      ...(unit !== undefined && { timed: unit === 'seconds' }),
    };
    const all = this.ref.collection('exercises');
    return this.db.runTransaction(async (tx) => {
      const existing = (await tx.get(all)).docs.map((d) => d.data());
      if (id && !existing.some((e) => e.id === id)) {
        throw new Problem(`There is no exercise with the id ${id}.`);
      }
      if (!id && !name) throw new Problem('A new exercise needs a name.');
      if (Object.keys(changes).length === 0) throw new Problem('Nothing to change was given.');
      const twin = name && existing.find((e) => e.id !== id
        && e.name.trim().toLowerCase() === name.toLowerCase());
      if (twin) throw new Problem(`There is already an exercise called ${twin.name}, with the id ${twin.id}.`);
      if (id) {
        tx.update(all.doc(id), changes);
        return { exercise_id: id, saved: true };
      }
      const added = newId();
      // The app finds the animation by the name.
      tx.create(all.doc(added), { id: added, move: null, note: '', videoPath: '', timed: false, ...changes });
      return { exercise_id: added, added: true };
    });
  }

  savePlan({ plan_id: id, name, stage, days }) {
    return this.db.runTransaction(async (tx) => {
      const before = id ? await this.#one('plans', id, 'plan', tx) : null;
      if (!before && !(name && stage && days)) {
        throw new Problem('A new plan needs a name, a stage and days.');
      }
      if (before && !name && !stage && !days) throw new Problem('Nothing to change was given.');
      const [exercises, clients] = await Promise.all([
        tx.get(this.ref.collection('exercises')),
        id ? tx.get(this.ref.collection('clients').where('planId', '==', id)) : { docs: [] },
      ]);
      const plan = {
        id: before?.id ?? newId(),
        name: name ?? before.name,
        stage: stage ?? before.stage,
        days: days
          ? this.#readDays(days, before, new Set(exercises.docs.map((d) => d.id))) : before.days,
      };
      tx.set(this.ref.collection('plans').doc(plan.id), plan);
      const used = exercisesIn(plan.days);
      for (const c of clients.docs) {
        if (used.some((e) => !c.data().unlocked?.includes(e))) {
          tx.update(c.ref, { unlocked: FieldValue.arrayUnion(...used) });
        }
      }
      return { plan_id: plan.id, [before ? 'saved' : 'added']: true, clients_on_it: clients.docs.length };
    });
  }

  /** Items keep their ids, because clients' own numbers are kept by them. */
  #readDays(days, before, exercises) {
    const old = new Map((before?.days ?? []).flatMap((d) => d.items).map((i) => [i.id, i]));
    const seen = new Set();
    return days.map((d) => ({
      name: d.name,
      items: d.items.map(({ item_id: itemId, exercise_id: exerciseId, ...given }) => {
        if (!exercises.has(exerciseId)) throw new Problem(`There is no exercise with the id ${exerciseId}. Add it with save_exercise first.`);
        const kept = itemId ? old.get(itemId) : null;
        if (itemId && !kept) throw new Problem(`This plan has no item with the id ${itemId}. Leave item_id out for a new one.`);
        if (kept && kept.exerciseId !== exerciseId) throw new Problem(`The item ${itemId} is for another exercise. Leave item_id out for a new one.`);
        if (kept && seen.has(itemId)) throw new Problem(`The item ${itemId} is there twice.`);
        seen.add(itemId);
        return { id: kept?.id ?? newId(), exerciseId, target: readTarget(given, kept?.target ?? NEW_TARGET) };
      }),
    }));
  }

  saveFood({ client_id: id, daily_calories: calories, advice, meals }) {
    if (calories === undefined && advice === undefined && meals === undefined) {
      throw new Problem('Nothing to change was given.');
    }
    const ref = this.ref.collection('foodPlans').doc(id);
    return this.db.runTransaction(async (tx) => {
      await this.#one('clients', id, 'client', tx);
      const before = (await tx.get(ref)).data() ?? { calories: 0, advice: '', meals: [] };
      tx.set(ref, {
        id,
        calories: calories ?? before.calories,
        advice: advice ?? before.advice,
        meals: meals
          ? meals.map((m) => ({
            id: newId(), time: m.time, food: m.food, calories: m.calories ?? 0,
            days: numbers(m.days ?? []),
          }))
          : before.meals,
      });
      return { client_id: id, saved: true };
    });
  }
}
