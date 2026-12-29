// What a gym has paid, and until when it can use the app.
//
// - `billing/{gymId}` is what the instructor's app shows. Only this code writes
//   it. After `locksAt` the security rules close the gym's data to everyone.
// - `users/{login}.gymLocksAt` is a copy of that date for each of the gym's
//   logins, for `storage.rules` and the clients' app.
// - `accounts/{number}` says which gym an account number belongs to.
// - `prompts/{id}` is one payment started on the billing website, by PIN prompt
//   or by card, and how it ended. The website watches it.
// - `payments/{code}` is every payment, once, by its M-Pesa code or, for a card,
//   the id of its prompt. `gymId` is null until the payment is matched to a gym.
// - `modules/{gymId}` is what a gym has paid for on top of the monthly fee.
//   Only the Claude assistant for now: `assistantPaidUntil` and
//   `assistantCreditCents` are written here, and `assistantOn` by the
//   instructor, who switches it on once it is paid for. Its payments carry the
//   gym's account number with -AI at the end, like GC-920618-AI.
import { randomBytes, randomInt } from 'node:crypto';
import { FieldValue, Timestamp } from 'firebase-admin/firestore';

const DAY = 24 * 60 * 60 * 1000;
const NAIROBI = 3 * 60 * 60 * 1000;

/** Days after the due date before the app locks. */
export const GRACE_DAYS = 3;
const TRIES_A_DAY = 5;
/** Limits on PIN prompts, because they can be sent to any phone. */
const PROMPTS_A_DAY = 10;
const PROMPT_GAP = 60 * 1000;
/** How long to keep asking whether a card payment went through. */
const CARD_WAIT = 3 * DAY;
/** How many payments the app can list. */
const RECENT = 12;

/** The same time next month in Nairobi, or the last day of a shorter month. */
export function addMonths(date, months) {
  const d = new Date(date.getTime() + NAIROBI);
  const day = d.getUTCDate();
  d.setUTCDate(1);
  d.setUTCMonth(d.getUTCMonth() + months);
  const last = new Date(Date.UTC(d.getUTCFullYear(), d.getUTCMonth() + 1, 0)).getUTCDate();
  d.setUTCDate(Math.min(day, last));
  return new Date(d.getTime() - NAIROBI);
}

/** Adds a payment to what a gym already has. Part payments wait as credit. */
export function applyPayment(billing, cents, monthlyCents, now) {
  const total = billing.creditCents + cents;
  const months = Math.floor(total / monthlyCents);
  const creditCents = total - months * monthlyCents;
  if (months === 0) return { ...billing, creditCents };
  // Paying late but before the lock counts from the due date. After the lock
  // it counts from today, so nobody pays for days they couldn't use.
  const from = now > billing.locksAt ? now : billing.paidUntil;
  const paidUntil = addMonths(from, months);
  return { creditCents, paidUntil, locksAt: lockAfter(paidUntil) };
}

/** Undoes `applyPayment`, taking back whole months the rest can't cover. */
export function removePayment(billing, cents, monthlyCents) {
  const left = billing.creditCents - cents;
  const months = left < 0 ? Math.ceil(-left / monthlyCents) : 0;
  const paidUntil = addMonths(billing.paidUntil, -months);
  return {
    creditCents: left + months * monthlyCents,
    paidUntil,
    locksAt: months === 0 ? billing.locksAt : lockAfter(paidUntil),
  };
}

const nairobiDay = (date) => new Date(date.getTime() + NAIROBI).toISOString().slice(0, 10);

const lockAfter = (paidUntil) => new Date(paidUntil.getTime() + GRACE_DAYS * DAY);

/** What an instructor types when paying. The Paybill takes other payments too. */
export const accountName = (number) => `GC-${number.replace(/\D/g, '')}`;

/** The add-ons a gym can pay for, by what ends their account number. */
const MODULE_ENDINGS = { AI: 'assistant' };

/** The account number for paying for an add-on. Twelve characters at most. */
export const moduleAccount = (account, module) =>
  `${accountName(account)}-${Object.keys(MODULE_ENDINGS).find((k) => MODULE_ENDINGS[k] === module)}`;

/**
 * Reads a typed account number, however it is spaced or written. `ours` is
 * false for a payment that isn't marked as Gym Coach's.
 */
export function readAccount(typed) {
  const text = String(typed ?? '').toUpperCase().replace(/[^A-Z0-9]/g, '');
  const [, prefix, number = '', ending] = /^(GC)?(\d+)([A-Z]+)?$/.exec(text) ?? [];
  // Only GC- numbers can be for an add-on. Anything else after the digits
  // isn't a number we gave out.
  if (ending && !(prefix && MODULE_ENDINGS[ending])) return { ours: false, number: '', module: null };
  return { ours: prefix !== undefined, number, module: ending ? MODULE_ENDINGS[ending] : null };
}

/** Adds a payment for an add-on. Part payments wait as credit, as for the fee. */
export function applyModulePayment(module, cents, priceCents, now) {
  const total = (module.creditCents ?? 0) + cents;
  const months = Math.floor(total / priceCents);
  const creditCents = total - months * priceCents;
  if (months === 0) return { ...module, creditCents };
  // A lapsed add-on starts again from today.
  const paidUntil = module.paidUntil && module.paidUntil > now ? module.paidUntil : now;
  return { creditCents, paidUntil: addMonths(paidUntil, months) };
}

/** Undoes `applyModulePayment`. */
export function removeModulePayment(module, cents, priceCents) {
  const left = (module.creditCents ?? 0) - cents;
  const months = left < 0 ? Math.ceil(-left / priceCents) : 0;
  return {
    creditCents: left + months * priceCents,
    paidUntil: module.paidUntil && addMonths(module.paidUntil, -months),
  };
}

/**
 * Whether a gym may use the Claude assistant now: paid for, switched on by the
 * instructor, and the gym itself not locked. `modules` and `billing` are the
 * gym's two records, or undefined.
 */
export function assistantOpen(modules, billing, now = new Date()) {
  const date = (v) => (v?.toDate ? v.toDate() : v);
  return modules?.assistantOn === true
    && date(modules.assistantPaidUntil) > now
    && !(date(billing?.locksAt) <= now);
}

/** A Safaricom number as 2547XXXXXXXX or 2541XXXXXXXX, or null. */
export function cleanPhone(typed) {
  const digits = String(typed ?? '').replace(/\D/g, '');
  const m = /^(?:254|0)?([17]\d{8})$/.exec(digits);
  return m && `254${m[1]}`;
}

/** What to ask for so that, with the credit, it makes a month. */
export const shillingsDue = (monthlyCents, creditCents) =>
  Math.max(1, Math.ceil((monthlyCents - creditCents) / 100));

// Without letters and digits that look alike.
const LETTERS = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
const cardId = (method) => (method === 'stripe' ? 'ST' : 'PS')
  + Array.from({ length: 10 }, () => LETTERS[randomInt(LETTERS.length)]).join('');

const PROMPT_PROBLEMS = {
  1: 'lowBalance', 1032: 'cancelled', 1037: 'noAnswer', 1019: 'noAnswer', 2001: 'wrongPin',
};

/** How a PIN prompt ended, or null if this isn't a result. */
export function readPromptResult(body) {
  const result = body?.Body?.stkCallback;
  if (result?.ResultCode === undefined) return null;
  if (Number(result.ResultCode) !== 0) {
    return { paid: false, reason: PROMPT_PROBLEMS[result.ResultCode] ?? 'failed' };
  }
  const item = Object.fromEntries(
    (result.CallbackMetadata?.Item ?? []).map((i) => [i.Name, i.Value]),
  );
  const payment = readPayment({
    TransID: item.MpesaReceiptNumber,
    TransAmount: item.Amount,
    TransTime: item.TransactionDate,
  });
  return payment && { paid: true, payment };
}

/** Safaricom's confirmation, or null if it isn't one. */
export function readPayment(body) {
  const code = String(body?.TransID ?? '').trim().toUpperCase();
  const cents = Math.round(Number(body?.TransAmount) * 100);
  if (!/^[A-Z0-9]{8,20}$/.test(code) || !(cents > 0)) return null;
  const t = /^(\d{4})(\d\d)(\d\d)(\d\d)(\d\d)(\d\d)$/.exec(body.TransTime);
  const paidAt = new Date(t ? `${t[1]}-${t[2]}-${t[3]}T${t[4]}:${t[5]}:${t[6]}+03:00` : NaN);
  return {
    code,
    cents,
    typedAccount: String(body.BillRefNumber ?? '').slice(0, 50),
    shortCode: String(body.BusinessShortCode ?? ''),
    // For finding out who sent a payment that matches no gym.
    payer: [body.FirstName, body.MiddleName, body.LastName].filter(Boolean).join(' ').slice(0, 100),
    paidAt: Number.isNaN(paidAt.getTime()) ? null : paidAt,
  };
}

/** Records payments Safaricom has but never reported. */
export async function findMissed(daraja, billing, shortCode, now) {
  // An hour inside the limit of 48.
  const from = new Date(now.getTime() - 47 * 60 * 60 * 1000);
  const codes = [];
  let unread = 0;
  const rows = await daraja.paymentsBetween(shortCode, from, now);
  for (const row of rows) {
    const payment = readPayment(row);
    if (!payment) unread++;
    else {
      const { repeated, notOurs } = await billing.receive(payment);
      if (!repeated && !notOurs) codes.push(payment.code);
    }
  }
  return { found: rows.length, codes, unread };
}

export class Billing {
  /** `assistantCents` is 0 while the Claude assistant isn't for sale. */
  constructor(db, { monthlyCents, freeDays, assistantCents = 0, now = () => new Date() }) {
    if (!(monthlyCents > 0)) throw new Error('MONTHLY_KES must be more than 0');
    if (!(assistantCents >= 0)) throw new Error('ASSISTANT_KES must be 0 or more');
    Object.assign(this, { db, monthlyCents, freeDays, assistantCents, now });
  }

  /** What an add-on costs a month, or 0 when it isn't for sale. */
  priceOf(module) {
    return module === 'assistant' ? this.assistantCents : 0;
  }

  #gym(id) { return this.db.collection('billing').doc(id); }
  #account(number) { return this.db.collection('accounts').doc(number); }
  #prompt(id) { return this.db.collection('prompts').doc(id); }
  #payment(code) { return this.db.collection('payments').doc(code); }
  #modules(id) { return this.db.collection('modules').doc(id); }

  /** Gives a gym its account number and free days, the first time only. */
  open(gymId) {
    return this.db.runTransaction(async (tx) => {
      const gym = await tx.get(this.#gym(gymId));
      if (gym.exists) {
        // Numbers given out before they started with GC-.
        const { account } = gym.data();
        if (account !== accountName(account)) {
          tx.update(gym.ref, { account: accountName(account) });
        }
        return;
      }
      let number;
      do {
        number = String(randomInt(100000, 1000000));
      } while ((await tx.get(this.#account(number))).exists);
      const paidUntil = new Date(this.now().getTime() + this.freeDays * DAY);
      tx.create(this.#account(number), { gymId });
      tx.create(this.#gym(gymId), {
        account: accountName(number),
        paidUntil,
        locksAt: lockAfter(paidUntil),
        creditCents: 0,
        lastPayment: null,
        recentPayments: [],
      });
    });
  }

  /** Copies the gym's lock date to its logins, or to just one of them. */
  copyLock(gymId, uid) {
    return this.db.runTransaction(async (tx) => {
      const locksAt = (await tx.get(this.#gym(gymId))).data()?.locksAt;
      if (!locksAt) return;
      const users = this.db.collection('users');
      const logins = uid
        ? [await tx.get(users.doc(uid))]
        : (await tx.get(users.where('gymId', '==', gymId))).docs;
      for (const login of logins) {
        if (login.exists && !login.data().gymLocksAt?.isEqual(locksAt)) {
          tx.update(login.ref, { gymLocksAt: locksAt });
        }
      }
    });
  }

  /** False only for a GC- number that no gym has. */
  async accepts(typedAccount) {
    const { ours, number } = readAccount(typedAccount);
    return !ours || (await this.#account(number).get()).exists;
  }

  /**
   * Records a payment once, however many times Safaricom sends it. One for
   * another business on the same Paybill isn't recorded at all. A gym's number
   * without GC- could be either, so only that gym can claim it by its code.
   */
  receive(payment) {
    return this.db.runTransaction(async (tx) => {
      const ref = this.#payment(payment.code);
      const saved = await tx.get(ref);
      if (saved.exists) return { repeated: true, gymId: saved.data().gymId };
      const { ours, number, module: asked } = readAccount(payment.typedAccount);
      const owner = number ? (await tx.get(this.#account(number))).data()?.gymId ?? null : null;
      if (!ours && !owner) return { notOurs: true, gymId: null };
      const gymId = ours ? owner : null;
      // Money sent for an add-on that isn't for sale goes to the monthly fee.
      const module = gymId && this.priceOf(asked) > 0 ? asked : null;
      if (module) {
        this.#creditModule(tx, await tx.get(this.#modules(gymId)), module, payment);
      } else if (gymId) {
        this.#credit(tx, await tx.get(this.#gym(gymId)), payment);
      }
      tx.create(ref, {
        ...payment,
        gymId,
        onlyFor: ours ? null : owner,
        // Without GC- it may be another business's customer.
        payer: ours ? payment.payer ?? '' : '',
        // The price it was counted at, in case it is taken back later.
        monthlyCents: gymId && !module ? this.monthlyCents : null,
        ...(module && { module, moduleCents: this.priceOf(module) }),
        receivedAt: FieldValue.serverTimestamp(),
      });
      return { repeated: false, gymId, module };
    });
  }

  /**
   * Notes that a PIN prompt is about to be sent or a card page opened, unless
   * there were too many. With `module`, it pays for that add-on instead of the
   * monthly fee.
   */
  startPrompt(gymId, { method = 'mpesa', module = null } = {}) {
    const byPhone = method === 'mpesa';
    return this.db.runTransaction(async (tx) => {
      const gym = await tx.get(this.#gym(gymId));
      if (!gym.exists) return { refused: 'noBilling' };
      if (module && !(this.priceOf(module) > 0)) return { refused: 'notForSale' };
      const added = module ? (await tx.get(this.#modules(gymId))).data() : null;
      const now = this.now();
      const today = nairobiDay(now);
      const { account, creditCents, prompts } = gym.data();
      const sent = prompts?.day === today ? prompts.count : 0;
      if (sent >= PROMPTS_A_DAY) return { refused: 'tooMany' };
      if (byPhone && prompts?.at && now - prompts.at.toDate() < PROMPT_GAP) return { refused: 'tooSoon' };
      const id = byPhone ? randomBytes(12).toString('hex') : cardId(method);
      const shillings = module
        ? shillingsDue(this.priceOf(module), added?.[`${module}CreditCents`] ?? 0)
        : shillingsDue(this.monthlyCents, creditCents);
      tx.create(this.#prompt(id), {
        gymId, method, cents: shillings * 100, status: 'waiting', reason: null, createdAt: now,
        ...(module && { module }),
      });
      const at = byPhone ? now : prompts?.at ?? null;
      tx.update(gym.ref, { prompts: { day: today, count: sent + 1, at } });
      return {
        id,
        shillings,
        cents: shillings * 100,
        account: module ? moduleAccount(account, module) : accountName(account),
      };
    });
  }

  /** The prompt never reached Safaricom, or was refused, declined or ignored. */
  promptFailed(id, reason) {
    return this.db.runTransaction(async (tx) => {
      const prompt = await tx.get(this.#prompt(id));
      if (prompt.data()?.status === 'waiting') {
        tx.update(prompt.ref, { status: 'failed', reason });
      }
    });
  }

  /**
   * Records a payment made with a PIN prompt or a card. Safaricom may also report
   * a prompt as an ordinary Paybill payment with the same code, which `receive`
   * counts once.
   */
  async promptPaid(id, payment) {
    const prompt = await this.#prompt(id).get();
    if (!prompt.exists) return null;
    const { gymId, module } = prompt.data();
    const { account } = (await this.#gym(gymId).get()).data();
    const typedAccount = module ? moduleAccount(account, module) : accountName(account);
    const result = await this.receive({ ...payment, typedAccount });
    await prompt.ref.update({ status: 'paid', reason: null, code: payment.code });
    return result;
  }

  /** Keeps what Paystack or Stripe calls this payment, to ask about it later. */
  cardStarted(id, ref) {
    return this.#prompt(id).update({ ref });
  }

  /**
   * Asks whether a card payment went through and counts it if so, once. `cards`
   * has Paystack and Stripe by name. `gymId` limits it to that gym's payments.
   */
  async settleCard(id, cards, gymId) {
    const { ref, cents, ...prompt } = (await this.#prompt(id).get()).data() ?? {};
    if (!ref || prompt.status === 'paid' || (gymId && prompt.gymId !== gymId)) return false;
    const card = cards[prompt.method];
    if (!card || !await card.paid({ id, ref, cents })) return false;
    await this.promptPaid(id, { code: id, cents, paidAt: this.now(), method: prompt.method });
    return true;
  }

  /** Settles the latest card payments that were started and never heard of. */
  async settleCards(cards) {
    const since = new Date(this.now().getTime() - CARD_WAIT);
    const recent = await this.db.collection('prompts').where('createdAt', '>', since).get();
    const waiting = recent.docs.filter((p) => p.data().ref && p.data().status === 'waiting');
    const settled = [];
    const problems = [];
    for (const { id } of waiting) {
      try {
        if (await this.settleCard(id, cards)) settled.push(id);
      } catch (e) {
        problems.push(e.message);
      }
    }
    return { settled, problems };
  }

  /** Uses a payment that matched no gym. Wrong codes are limited per day. */
  claim(gymId, code) {
    return this.db.runTransaction(async (tx) => {
      const gym = await tx.get(this.#gym(gymId));
      if (!gym.exists) return 'noBilling';
      const today = nairobiDay(this.now());
      const { wrongCodes } = gym.data();
      const wrong = wrongCodes?.day === today ? wrongCodes.count : 0;
      if (wrong >= TRIES_A_DAY) return 'tooMany';
      const ref = this.#payment(code);
      const payment = (await tx.get(ref)).data();
      // Trying a payment this gym already has is not a guess.
      if (payment?.gymId === gymId) return payment.reversed ? 'notFound' : 'counted';
      const others = payment?.onlyFor && payment.onlyFor !== gymId;
      if (!payment || payment.gymId || payment.reversed || others) {
        tx.update(gym.ref, { wrongCodes: { day: today, count: wrong + 1 } });
        return 'notFound';
      }
      this.#credit(tx, gym, payment);
      tx.update(ref, {
        gymId,
        monthlyCents: this.monthlyCents,
        claimedAt: FieldValue.serverTimestamp(),
      });
      return 'claimed';
    });
  }

  /** Takes a reversed payment back from its gym, once. */
  takeBack(code) {
    return this.db.runTransaction(async (tx) => {
      const ref = this.#payment(code);
      const payment = (await tx.get(ref)).data();
      if (!payment?.reversed || payment.takenBackAt) return false;
      if (payment.module) {
        const modules = payment.gymId && await tx.get(this.#modules(payment.gymId));
        if (modules?.exists) {
          const m = payment.module;
          const after = removeModulePayment(
            {
              creditCents: modules.data()[`${m}CreditCents`],
              paidUntil: modules.data()[`${m}PaidUntil`]?.toDate(),
            },
            payment.cents, payment.moduleCents,
          );
          tx.update(modules.ref, {
            [`${m}CreditCents`]: after.creditCents,
            [`${m}PaidUntil`]: after.paidUntil ?? null,
          });
        }
        tx.update(ref, { takenBackAt: FieldValue.serverTimestamp() });
        return true;
      }
      const gym = payment.gymId && await tx.get(this.#gym(payment.gymId));
      // The payment stays on record after a gym deletes its account.
      if (gym?.exists) {
        const { creditCents, paidUntil, lastPayment, recentPayments = [] } = gym.data();
        tx.update(gym.ref, {
          ...removePayment(
            { creditCents, paidUntil: paidUntil.toDate(), locksAt: gym.data().locksAt.toDate() },
            payment.cents, payment.monthlyCents,
          ),
          lastPayment: lastPayment?.code === code ? null : lastPayment,
          recentPayments: recentPayments.filter((p) => p.code !== code),
        });
      }
      tx.update(ref, { takenBackAt: FieldValue.serverTimestamp() });
      return true;
    });
  }

  #creditModule(tx, modules, module, payment) {
    const data = modules.data() ?? {};
    const after = applyModulePayment(
      {
        creditCents: data[`${module}CreditCents`] ?? 0,
        paidUntil: data[`${module}PaidUntil`]?.toDate(),
      },
      payment.cents, this.priceOf(module), this.now(),
    );
    const paidAt = payment.paidAt ?? this.now();
    // Off until the instructor switches it on in the app.
    tx.set(modules.ref, {
      [`${module}PaidUntil`]: after.paidUntil ?? null,
      [`${module}CreditCents`]: after.creditCents,
      [`${module}LastPayment`]: {
        code: payment.code,
        cents: payment.cents,
        at: paidAt instanceof Timestamp ? paidAt : Timestamp.fromDate(paidAt),
      },
      ...(!modules.exists && { [`${module}On`]: false }),
    }, { merge: true });
  }

  #credit(tx, gym, payment) {
    const { creditCents, paidUntil, locksAt, recentPayments = [] } = gym.data();
    const after = applyPayment(
      { creditCents, paidUntil: paidUntil.toDate(), locksAt: locksAt.toDate() },
      payment.cents, this.monthlyCents, this.now(),
    );
    // A new payment carries a Date, a claimed one the Timestamp it was saved as.
    const paidAt = payment.paidAt ?? this.now();
    const lastPayment = {
      code: payment.code,
      cents: payment.cents,
      at: paidAt instanceof Timestamp ? paidAt : Timestamp.fromDate(paidAt),
    };
    tx.update(gym.ref, {
      ...after,
      lastPayment,
      // Newest first. A claimed payment can be older than ones already listed.
      recentPayments: [lastPayment, ...recentPayments]
        .sort((a, b) => b.at.toMillis() - a.at.toMillis())
        .slice(0, RECENT),
    });
  }
}
