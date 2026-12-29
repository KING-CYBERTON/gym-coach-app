// Members checking themselves in from the Gym Coach app. Each gym chooses the
// ways it accepts in its web office, FitOffice (erp-site/), and each way stands
// alone:
// - a printed QR code, the default: cheap, but a photo of it works anywhere;
// - a QR code on a desk screen that changes every 30 seconds;
// - the phone being near the gym, by its location (which a phone can fake);
// - a code sent to the member's login email (which proves the inbox, not that
//   they are at the gym).
// Card taps happen at the desk itself and never come through here.
//
// The phone's location is used for the answer and never saved.
import { createHash, createHmac, randomBytes, randomInt, timingSafeEqual } from 'node:crypto';

export const SLOT_MS = 30000;
// A changing code is accepted for its own window and the two before it, so a
// slow scan still works but a photo stops working within about 90 seconds.
const SLOTS_BACK = 2;
const STALE_VISIT = 14 * 3600000;
const CODE_MS = 10 * 60000;
const CODE_GAP_MS = 60000;
const CODE_TRIES = 5;
// A location less precise than this can't say which building the phone is in.
const WORST_ACCURACY = 150;

export class CheckInProblem extends Error {}
const no = (message) => { throw new CheckInProblem(message); };

export function readQr(text) {
  const m = /^GCIN1\.([A-Za-z0-9_-]{1,128})\.(P|\d{1,12})\.([A-Za-z0-9_-]{22})$/.exec(String(text ?? '').trim());
  return m ? { gymId: m[1], slot: m[2], sig: m[3] } : null;
}

export function signature(key, gymId, slot) {
  return createHmac('sha256', Buffer.from(key, 'base64url')).update(`${gymId}.${slot}`).digest().subarray(0, 16);
}

/** Whether a scanned code is this gym's, and still current if it is a changing one. */
export function qrOk(key, qr, now) {
  if (!key || !qr) return false;
  const want = signature(key, qr.gymId, qr.slot);
  const got = Buffer.from(qr.sig, 'base64url');
  if (got.length !== want.length || !timingSafeEqual(got, want)) return false;
  if (qr.slot === 'P') return true;
  const current = Math.floor(now / SLOT_MS);
  const slot = Number(qr.slot);
  return slot <= current + 1 && slot >= current - SLOTS_BACK;
}

/** Metres between two points on the earth. */
export function distance(a, b) {
  const rad = (d) => (d * Math.PI) / 180;
  const dLat = rad(b.lat - a.lat);
  const dLng = rad(b.lng - a.lng);
  const h = Math.sin(dLat / 2) ** 2 + Math.cos(rad(a.lat)) * Math.cos(rad(b.lat)) * Math.sin(dLng / 2) ** 2;
  return 2 * 6371000 * Math.asin(Math.sqrt(h));
}

export function nearGym(settings, place) {
  if (typeof settings.lat !== 'number' || typeof settings.lng !== 'number') no('This gym hasn\u2019t set where it is yet. Check in at the front desk.');
  const { lat, lng, accuracy } = place ?? {};
  if (![lat, lng, accuracy].every((n) => typeof n === 'number' && Number.isFinite(n))) no('Your phone didn\u2019t give its location. Turn on location and try again.');
  if (accuracy > WORST_ACCURACY) no('Your phone\u2019s location isn\u2019t precise enough yet. Step outside or wait a moment, then try again.');
  // The phone may be anywhere within its accuracy, so give it that much benefit.
  if (distance(settings, { lat, lng }) - accuracy > settings.radius) no('You don\u2019t seem to be at the gym. Check in when you get there.');
}

export const codeHash = (uid, code) => createHash('sha256').update(`${uid}:${code}`).digest('hex');

/**
 * The work, on any store with get, set, update and openVisits. The real one is
 * Firestore (index.js); the tests use one kept in memory.
 */
export class CheckIns {
  constructor(store, now = Date.now) {
    Object.assign(this, { store, now });
  }

  async #member(uid) {
    const me = await this.store.get(`users/${uid}`);
    if (!me?.clientId) no('Only gym members check in here.');
    const gymId = me.gymId;
    const [modules, billing, settings, client] = await Promise.all([
      this.store.get(`modules/${gymId}`), this.store.get(`billing/${gymId}`),
      this.store.get(`gyms/${gymId}/officeSettings/checkIn`), this.store.get(`gyms/${gymId}/clients/${me.clientId}`),
    ]);
    const now = this.now();
    if (!client) no('Your gym no longer has you as a member.');
    if (!(modules?.officePaidUntil > now) || (billing?.locksAt != null && billing.locksAt < now)) {
      no('Your gym doesn\u2019t take check-ins from the app right now. Check in at the front desk.');
    }
    return { gymId, clientId: me.clientId, name: client.name, settings: settings ?? { methods: {} }, now };
  }

  /** The ways this member's gym accepts from the app. */
  async options(uid) {
    const { settings } = await this.#member(uid);
    return { methods: ['printedQr', 'rotatingQr', 'location', 'email'].filter((m) => settings.methods?.[m]) };
  }

  async sendCode(uid, email) {
    const m = await this.#member(uid);
    if (!m.settings.methods?.email) no('Your gym doesn\u2019t send check-in codes by email.');
    if (!email) no('Your login has no email to send a code to.');
    const old = await this.store.get(`checkInCodes/${uid}`);
    if (old && m.now - old.sentAt < CODE_GAP_MS) no('A code is already on its way. Wait a minute before asking for another.');
    const code = String(randomInt(0, 1000000)).padStart(6, '0');
    await this.store.set(`checkInCodes/${uid}`, { hash: codeHash(uid, code), sentAt: m.now, expiresAt: m.now + CODE_MS, tries: 0 });
    // The Firebase "Trigger Email from Firestore" extension sends what is added here.
    await this.store.add('mail', { to: email, message: {
      subject: `Your check-in code: ${code}`,
      text: `Your code to check in at the gym is ${code}. It works for 10 minutes. If you didn't ask for it, ignore this email.`,
    } });
    return { sent: true };
  }

  /** Checks the member in, or out when they are already in. */
  async checkIn(uid, { method, qr, place, code }) {
    const m = await this.#member(uid);
    const on = m.settings.methods ?? {};
    if (method === 'qr') {
      const scanned = readQr(qr);
      if (!scanned) no('That isn\u2019t a gym check-in code.');
      if (scanned.gymId !== m.gymId) no('That code is for another gym.');
      if (!on[scanned.slot === 'P' ? 'printedQr' : 'rotatingQr']) no('Your gym doesn\u2019t take that code any more. Ask at the front desk.');
      if (!qrOk(m.settings.key, scanned, m.now)) {
        no(scanned.slot === 'P' ? 'That code no longer works. Ask at the front desk for the new one.' : 'That code has changed. Scan the one on the screen now.');
      }
    } else if (method === 'location') {
      if (!on.location) no('Your gym doesn\u2019t take check-ins by location.');
      nearGym(m.settings, place);
    } else if (method === 'email') {
      if (!on.email) no('Your gym doesn\u2019t send check-in codes by email.');
      const saved = await this.store.get(`checkInCodes/${uid}`);
      if (!saved || saved.expiresAt < m.now || saved.tries >= CODE_TRIES) no('That code has run out. Ask for a new one.');
      if (codeHash(uid, String(code ?? '').trim()) !== saved.hash) {
        await this.store.update(`checkInCodes/${uid}`, { tries: saved.tries + 1 });
        no('That code isn\u2019t right. Check the email and try again.');
      }
      // Each code works once.
      await this.store.update(`checkInCodes/${uid}`, { tries: CODE_TRIES });
    } else {
      no('Choose how to check in.');
    }

    const open = (await this.store.openVisits(m.gymId, m.clientId))
      .filter((v) => m.now - v.inAt < STALE_VISIT)
      .sort((a, b) => b.inAt - a.inAt)[0];
    if (open) {
      await this.store.update(`gyms/${m.gymId}/visits/${open.id}`, { outAt: m.now });
      return { kind: 'out', message: `Checked out. See you next time, ${m.name.split(' ')[0]}.` };
    }
    // Without a paid membership the desk decides, not the app.
    const membership = await this.store.get(`gyms/${m.gymId}/memberships/${m.clientId}`);
    if (!(membership?.paidUntil > m.now)) no('Your gym membership isn\u2019t paid up. Check in at the front desk.');
    const id = `v-${randomBytes(8).toString('hex')}`;
    await this.store.set(`gyms/${m.gymId}/visits/${id}`, {
      id, holderType: 'member', holderId: m.clientId, name: m.name, inAt: m.now, outAt: null, via: method === 'qr' ? 'qr' : method,
    });
    return { kind: 'in', message: `Checked in. Enjoy your session, ${m.name.split(' ')[0]}.` };
  }
}
