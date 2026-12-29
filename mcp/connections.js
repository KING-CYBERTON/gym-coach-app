// Which agents, such as Claude, may use which gym.
//
// - `agentCodes/{hash}` is a sign-in under way. It works once, for two minutes.
// - `agentConnections/{id}` is an agent an instructor allowed. Only hashes of
//   its tokens are kept.
//
// No security rule opens either to the app or the website. A token holds the
// id of its connection, so checking one reads a single document.
import { createHash, randomBytes, timingSafeEqual } from 'node:crypto';
import { Timestamp } from 'firebase-admin/firestore';

const MINUTE = 60 * 1000;
export const CODE_MINUTES = 2;
export const ACCESS_MINUTES = 60;
export const REFRESH_DAYS = 90;
/** An answer that got lost on the way can be asked for again this long. */
export const RETRY_MINUTES = 2;

const hash = (s) => createHash('sha256').update(s).digest('hex');
const secret = () => randomBytes(32).toString('base64url');
const same = (a, b) => typeof a === 'string' && typeof b === 'string'
  && a.length === b.length && timingSafeEqual(Buffer.from(a), Buffer.from(b));

/** The connection's id in a token of this kind, or null when it isn't one. */
const idIn = (token, kind) =>
  new RegExp(`^${kind}_([A-Za-z0-9]{20})_[A-Za-z0-9_-]{43}$`).exec(token ?? '')?.[1] ?? null;

export class Connections {
  constructor(db, now = () => new Date()) {
    Object.assign(this, { db, now });
  }

  #in(ms) {
    return Timestamp.fromMillis(this.now().getTime() + ms);
  }

  #passed(at) {
    return at.toMillis() <= this.now().getTime();
  }

  /** Remembers that an instructor said yes. Returns the code for the agent. */
  async approve(gymId, { agent, canWrite, clientId, redirectUri, challenge }) {
    const code = secret();
    await this.db.doc(`agentCodes/${hash(code)}`).set({
      gymId, agent, canWrite, clientId, redirectUri, challenge,
      expiresAt: this.#in(CODE_MINUTES * MINUTE),
    });
    return code;
  }

  /** Swaps a code for tokens. Null when anything about it isn't right. */
  async redeem({ code, clientId, redirectUri, verifier }) {
    if (!code || !verifier) return null;
    const ref = this.db.doc(`agentCodes/${hash(code)}`);
    const connection = this.db.collection('agentConnections').doc();
    return this.db.runTransaction(async (tx) => {
      const asked = (await tx.get(ref)).data();
      if (!asked) return null;
      // Used up even when the rest is wrong, so nobody gets a second guess.
      tx.delete(ref);
      const challenge = createHash('sha256').update(verifier).digest('base64url');
      if (this.#passed(asked.expiresAt) || asked.clientId !== clientId
        || asked.redirectUri !== redirectUri || !same(challenge, asked.challenge)) return null;
      const { tokens, saved } = this.#newTokens(connection.id);
      const { gymId, agent, canWrite } = asked;
      const createdAt = Timestamp.fromDate(this.now());
      tx.set(connection, {
        gymId, agent, canWrite, clientId, createdAt, usedAt: createdAt, ...saved,
      });
      return tokens;
    });
  }

  #newTokens(id) {
    const access = `gca_${id}_${secret()}`;
    const refresh = `gcr_${id}_${secret()}`;
    return {
      tokens: { access, refresh, seconds: ACCESS_MINUTES * 60 },
      saved: {
        access: hash(access),
        accessUntil: this.#in(ACCESS_MINUTES * MINUTE),
        refresh: hash(refresh),
        refreshUntil: this.#in(REFRESH_DAYS * 24 * 60 * MINUTE),
      },
    };
  }

  /**
   * New tokens for an old refresh token, or null. `stillAllowed(gymId, since)`
   * says whether the instructor's login is still good.
   */
  async refresh({ token, clientId }, stillAllowed) {
    const id = idIn(token, 'gcr');
    if (!id) return null;
    const ref = this.db.doc(`agentConnections/${id}`);
    const before = (await ref.get()).data();
    if (!before) return null;
    if (!await stillAllowed(before.gymId, before.createdAt.toDate())) {
      await ref.delete();
      return null;
    }
    return this.db.runTransaction(async (tx) => {
      const c = (await tx.get(ref)).data();
      if (!c || c.clientId !== clientId || this.#passed(c.refreshUntil)) return null;
      const given = hash(token);
      const isRetry = same(given, c.lastRefresh) && !this.#passed(c.lastRefreshUntil);
      if (!same(given, c.refresh) && !isRetry) {
        // An old token means that two parties hold it, so neither keeps it.
        if (same(given, c.lastRefresh)) tx.delete(ref);
        return null;
      }
      const { tokens, saved } = this.#newTokens(id);
      tx.update(ref, {
        ...saved,
        lastRefresh: given,
        // A retry doesn't extend the time for retrying.
        lastRefreshUntil: isRetry ? c.lastRefreshUntil : this.#in(RETRY_MINUTES * MINUTE),
      });
      return tokens;
    });
  }

  /** The connection behind an access token, or null. */
  async find(token) {
    const id = idIn(token, 'gca');
    if (!id) return null;
    const ref = this.db.doc(`agentConnections/${id}`);
    const c = (await ref.get()).data();
    if (!c || !same(hash(token), c.access) || this.#passed(c.accessUntil)) return null;
    // Once an hour is enough to show when it was last used.
    if (this.now().getTime() - c.usedAt.toMillis() > 60 * MINUTE) {
      await ref.update({ usedAt: Timestamp.fromDate(this.now()) });
    }
    return { id, gymId: c.gymId, agent: c.agent, canWrite: c.canWrite };
  }

  /** What an instructor sees about their connections, newest first. */
  async list(gymId) {
    const found = await this.db.collection('agentConnections').where('gymId', '==', gymId).get();
    return found.docs
      .filter((d) => !this.#passed(d.data().refreshUntil))
      .sort((a, b) => b.data().createdAt.toMillis() - a.data().createdAt.toMillis())
      .map((d) => ({
        id: d.id,
        agent: d.data().agent,
        canWrite: d.data().canWrite,
        createdAt: d.data().createdAt.toDate().toISOString(),
        usedAt: d.data().usedAt.toDate().toISOString(),
      }));
  }

  /** Returns false when this gym has no such connection. */
  async remove(gymId, id) {
    if (!/^[A-Za-z0-9]{20}$/.test(id ?? '')) return false;
    const ref = this.db.doc(`agentConnections/${id}`);
    if ((await ref.get()).data()?.gymId !== gymId) return false;
    await ref.delete();
    return true;
  }
}
