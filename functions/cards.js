// Card payments: Paystack in Africa and Stripe in the rest of the world. Both
// take the money on their own page, so no card number ever reaches us.
//
// The fee is the same everywhere and is charged in Kenyan shillings, so it is
// counted exactly like an M-Pesa payment.
//
// Each has `start`, which opens a payment page, and `paid`, which asks whether
// a payment really went through. Nothing else is believed.

/** A secret key that takes real money, or any key while testing. */
export function keyWorks(key, where) {
  const kind = /^(?:sk|rk)_(live|test)_\w+$/.exec(key)?.[1];
  return kind === 'live' || (kind === 'test' && where === 'sandbox');
}

async function call(what, fetch, url, options) {
  const res = await fetch(url, options);
  const text = await res.text();
  if (!res.ok) throw new Error(`${what} failed (${res.status}): ${text.slice(0, 500)}`);
  return JSON.parse(text);
}

export class Paystack {
  constructor({ key, fetch = globalThis.fetch }) {
    // The tests stand in for Paystack at PAYSTACK_HOST.
    this.host = process.env.PAYSTACK_HOST ?? 'https://api.paystack.co';
    this.headers = { Authorization: `Bearer ${key}`, 'Content-Type': 'application/json' };
    this.fetch = fetch;
  }

  async start({ id, cents, email, page }) {
    const { data } = await call('Opening Paystack', this.fetch, `${this.host}/transaction/initialize`, {
      method: 'POST',
      headers: this.headers,
      body: JSON.stringify({
        reference: id, amount: cents, currency: 'KES', email, callback_url: `${page}?paid=${id}`,
      }),
    });
    return { url: data.authorization_url, ref: id };
  }

  async paid({ id, cents }) {
    const { data } = await call(
      'Asking Paystack', this.fetch, `${this.host}/transaction/verify/${id}`, { headers: this.headers },
    );
    if (data.status !== 'success') return false;
    if (data.reference !== id || data.currency !== 'KES' || data.amount < cents) {
      throw new Error(`Paystack payment ${id} is not what was asked for`);
    }
    return true;
  }
}

export class Stripe {
  constructor({ key, fetch = globalThis.fetch }) {
    // The tests stand in for Stripe at STRIPE_HOST.
    this.host = process.env.STRIPE_HOST ?? 'https://api.stripe.com';
    this.headers = { Authorization: `Bearer ${key}`, 'Stripe-Version': '2026-12-16.endive' };
    this.fetch = fetch;
  }

  async start({ id, cents, email, account, page }) {
    const session = await call('Opening Stripe', this.fetch, `${this.host}/v1/checkout/sessions`, {
      method: 'POST',
      headers: { ...this.headers, 'Idempotency-Key': id },
      body: new URLSearchParams({
        mode: 'payment',
        client_reference_id: id,
        customer_email: email,
        'line_items[0][quantity]': '1',
        'line_items[0][price_data][currency]': 'kes',
        'line_items[0][price_data][unit_amount]': String(cents),
        'line_items[0][price_data][product_data][name]': 'Gym Coach monthly fee',
        'payment_intent_data[description]': `Gym Coach ${account}, ${id}`,
        success_url: `${page}?paid=${id}`,
        cancel_url: page,
      }),
    });
    return { url: session.url, ref: session.id };
  }

  async paid({ id, ref }) {
    const session = await call(
      'Asking Stripe', this.fetch, `${this.host}/v1/checkout/sessions/${encodeURIComponent(ref)}`,
      { headers: this.headers },
    );
    if (session.payment_status !== 'paid') return false;
    if (session.client_reference_id !== id) throw new Error(`Stripe payment ${id} is not what was asked for`);
    return true;
  }
}

/** Which payment a call from Paystack or Stripe is about, or null. */
export function readCardCall(method, body) {
  const id = method === 'paystack' ? body?.data?.reference : body?.data?.object?.client_reference_id;
  return isCardId(id) ? id : null;
}

/** Shown to the instructor as the payment's code, so it has no look-alikes. */
export const isCardId = (id) => typeof id === 'string' && /^(PS|ST)[A-HJKMNP-Z2-9]{10}$/.test(id);
