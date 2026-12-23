// Tells a client's phones that their instructor changed the workout plan.
//
// - `users/{login}/phones/{Firebase installation id}` is written by the app
//   when a client turns on reminders.
// - `alerts/{gym}_{client}` says when they were last told.
import { isDeepStrictEqual } from 'node:util';
import { Timestamp } from 'firebase-admin/firestore';

/** An instructor edits a plan in many small steps, which are one alert. */
export const QUIET_MINUTES = 30;

const GONE = new Set([
  'messaging/installation-id-not-registered',
  'messaging/registration-token-not-registered',
]);

/** Whether a client's own record changed in a way that changes their workouts. */
export const newPlanFor = (before, after) =>
  before.planId !== after.planId || !isDeepStrictEqual(before.overrides, after.overrides);

/** Whether a plan's exercises changed, and not only its name. */
export const newExercises = (before, after) => !isDeepStrictEqual(before.days, after.days);

export class Alerts {
  constructor(db, messaging, now = () => new Date()) {
    Object.assign(this, { db, messaging, now });
  }

  /** Tells everyone on a plan. */
  async planChanged(gymId, planId) {
    const clients = await this.db.collection(`gyms/${gymId}/clients`)
      .where('planId', '==', planId).get();
    await Promise.all(clients.docs.map((c) => this.tell(gymId, c.id)));
  }

  /** Tells one client. Returns how many phones got it. */
  async tell(gymId, clientId) {
    const logins = await this.db.collection('users')
      .where('gymId', '==', gymId).where('clientId', '==', clientId).get();
    // A locked gym shows its clients nothing, so there is nothing to open.
    const open = logins.docs.filter((l) => {
      const locksAt = l.data().gymLocksAt;
      return !locksAt || locksAt.toDate() > this.now();
    });
    const phones = (await Promise.all(open.map((l) => l.ref.collection('phones').get())))
      .flatMap((s) => s.docs);
    if (phones.length === 0 || !(await this.#isDue(gymId, clientId))) return 0;

    const sent = await this.messaging.sendEachForMulticast({
      fids: phones.map((p) => p.id),
      notification: {
        title: 'Your plan has changed',
        body: 'Your instructor changed your workouts. Open Gym Coach to see them.',
      },
      android: { priority: 'high', notification: { channelId: 'reminders', tag: 'plan' } },
    });
    // The app was removed from these phones, or its reminders turned off.
    await Promise.all(sent.responses.map((r, i) =>
      GONE.has(r.error?.code) ? phones[i].ref.delete() : null));
    return sent.successCount;
  }

  #isDue(gymId, clientId) {
    const ref = this.db.doc(`alerts/${gymId}_${clientId}`);
    return this.db.runTransaction(async (tx) => {
      const last = (await tx.get(ref)).data()?.at.toDate() ?? new Date(0);
      if (this.now() - last < QUIET_MINUTES * 60000) return false;
      tx.set(ref, { at: Timestamp.fromDate(this.now()) });
      return true;
    });
  }
}
