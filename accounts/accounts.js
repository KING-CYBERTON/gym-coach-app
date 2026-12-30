// Deletes a login and everything kept about its person.
//
// - A client's login takes their details, workouts, food plan and code with it.
// - An instructor's login takes the whole gym: exercises, videos, plans, and
//   every client's records. The clients' logins stay, without a gym, because
//   they belong to the clients.
// - Every login takes the motivation recordings its person backed up online,
//   under `users/{uid}/` in storage.
// - `payments/{code}` stays, as a record of money received, without the name of
//   who paid. So do a gym's member payments from the web office, without the
//   member's name, until the gym itself is deleted.
//
// The login goes last. If anything before it fails, the person can still log in
// and delete again, and each step can be repeated.
import { FieldValue } from 'firebase-admin/firestore';

const RECORDS = ['clients', 'workouts', 'foodPlans', 'plans', 'exercises',
  // The web office's records (erp-site/).
  'staff', 'cards', 'visits', 'classes', 'membershipPlans', 'memberships', 'memberPayments',
  'officeSettings'];

export class Accounts {
  constructor(db, auth, bucket) {
    Object.assign(this, { db, auth, bucket });
  }

  async delete(uid) {
    const me = this.db.doc(`users/${uid}`);
    const profile = (await me.get()).data();
    // A gym has the id of its instructor's login. It is checked too, because the
    // profile may be gone after a first try that didn't finish.
    const gym = this.db.doc(`gyms/${uid}`);
    if (profile?.gymId === uid || (await gym.get()).exists) {
      await this.#deleteGym(gym);
    } else {
      if (profile?.clientId) await this.#deleteClient(profile);
      await this.db.doc(`checkInCodes/${uid}`).delete();
      await this.db.recursiveDelete(me);
    }
    await this.bucket.deleteFiles({ prefix: `users/${uid}/` });
    await this.auth.deleteUser(uid).catch((e) => {
      if (e.code !== 'auth/user-not-found') throw e;
    });
  }

  async #deleteClient({ gymId, clientId }) {
    const gym = this.db.doc(`gyms/${gymId}`);
    await this.#deleteAll(gym.collection('workouts').where('clientId', '==', clientId));
    await this.#deleteAll(this.#invites(gymId).where('clientId', '==', clientId));
    await gym.collection('foodPlans').doc(clientId).delete();
    // What the web office keeps about them as a member.
    const asMember = (name) => gym.collection(name)
      .where('holderType', '==', 'member').where('holderId', '==', clientId);
    await this.#deleteAll(asMember('visits'));
    await this.#deleteAll(asMember('cards'));
    await gym.collection('memberships').doc(clientId).delete();
    const writer = this.db.bulkWriter();
    const paid = await gym.collection('memberPayments').where('clientId', '==', clientId).get();
    for (const p of paid.docs) {
      writer.update(p.ref, { clientId: FieldValue.delete(), name: FieldValue.delete() });
    }
    await writer.close();
    await gym.collection('clients').doc(clientId).delete();
  }

  async #deleteGym(gym) {
    // Logins first. Without a profile nobody's app adds to the gym again, or
    // opens a new bill for it.
    const logins = await this.db.collection('users').where('gymId', '==', gym.id).get();
    for (const login of logins.docs) await this.db.recursiveDelete(login.ref);

    await this.bucket.deleteFiles({ prefix: `gyms/${gym.id}/` });
    await this.#deleteAll(this.#invites(gym.id));
    await this.#deleteBilling(gym.id);
    // Claude and other agents that `mcp/` let into the gym.
    for (const name of ['agentConnections', 'agentCodes']) {
      await this.#deleteAll(this.db.collection(name).where('gymId', '==', gym.id));
    }
    for (const name of RECORDS) await this.db.recursiveDelete(gym.collection(name));
    await gym.delete();
  }

  /** All at once, because a payment can arrive at any moment. */
  async #deleteBilling(gymId) {
    const batch = this.db.batch()
      .delete(this.db.doc(`billing/${gymId}`))
      .delete(this.db.doc(`modules/${gymId}`));
    const ofGym = (name) => this.db.collection(name).where('gymId', '==', gymId).get();
    const [accounts, prompts, payments] = await Promise.all(
      ['accounts', 'prompts', 'payments'].map(ofGym),
    );
    for (const found of [...accounts.docs, ...prompts.docs]) batch.delete(found.ref);
    for (const paid of payments.docs) batch.update(paid.ref, { payer: FieldValue.delete() });
    await batch.commit();
  }

  #invites(gymId) {
    return this.db.collection('invites').where('gymId', '==', gymId);
  }

  async #deleteAll(query) {
    const writer = this.db.bulkWriter();
    for (const found of (await query.get()).docs) writer.delete(found.ref);
    await writer.close();
  }
}
