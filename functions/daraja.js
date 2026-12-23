// Safaricom's payment service, Daraja.

const HOSTS = {
  sandbox: 'https://sandbox.safaricom.co.ke',
  production: 'https://api.safaricom.co.ke',
};

export class Daraja {
  #token;

  constructor({ where, key, secret, fetch = globalThis.fetch }) {
    // The tests stand in for Safaricom at DARAJA_HOST.
    this.host = process.env.DARAJA_HOST ?? HOSTS[where];
    if (!this.host) throw new Error('Choose sandbox or production');
    Object.assign(this, { key, secret, fetch });
  }

  async #call(what, path, options) {
    const res = await this.fetch(`${this.host}${path}`, options);
    const text = await res.text();
    if (!res.ok) throw new Error(`${what} failed (${res.status}): ${text}`);
    return withoutSpaces(JSON.parse(text));
  }

  async #post(what, path, body) {
    if (!this.#token) {
      const login = Buffer.from(`${this.key}:${this.secret}`).toString('base64');
      const answer = await this.#call(
        'Logging in to Safaricom',
        '/oauth/v1/generate?grant_type=client_credentials',
        { headers: { Authorization: `Basic ${login}` } },
      );
      this.#token = answer.access_token;
    }
    return this.#call(what, path, {
      method: 'POST',
      headers: { Authorization: `Bearer ${this.#token}`, 'Content-Type': 'application/json' },
      body: JSON.stringify(body),
    });
  }

  /** Has Safaricom call `address` for each payment to `shortCode`. */
  async reportPayments(shortCode, address) {
    const answer = await this.#post('Registering the address', '/mpesa/c2b/v2/registerurl', {
      ShortCode: shortCode,
      // If our check can't be reached, let the payment through.
      ResponseType: 'Completed',
      ConfirmationURL: `${address}/confirm`,
      ValidationURL: `${address}/check`,
    });
    if (!accepted(answer.ResponseCode)) {
      throw new Error(`Safaricom refused: ${JSON.stringify(answer)}`);
    }
  }

  /**
   * Sends the PIN prompt to a phone. Only for a Paybill. Safaricom posts the
   * result to `address`.
   */
  async askForPin({ shortCode, passkey, phone, shillings, account, address, now = new Date() }) {
    const timestamp = nairobiTime(now).replace(/\D/g, '');
    const answer = await this.#post('Sending the prompt', '/mpesa/stkpush/v1/processrequest', {
      BusinessShortCode: shortCode,
      Password: Buffer.from(`${shortCode}${passkey}${timestamp}`).toString('base64'),
      Timestamp: timestamp,
      TransactionType: 'CustomerPayBillOnline',
      Amount: shillings,
      PartyA: phone,
      PartyB: shortCode,
      PhoneNumber: phone,
      CallBackURL: address,
      AccountReference: account,
      TransactionDesc: 'Gym Coach',
    });
    if (!accepted(answer.ResponseCode)) {
      throw new Error(`Safaricom refused the prompt (code ${answer.ResponseCode})`);
    }
  }

  /** Allows `paymentsBetween`. `phone` is the Safaricom line on the account. */
  async allowLookups(shortCode, phone, address) {
    const answer = await this.#post('Allowing lookups', '/pulltransactions/v1/register', {
      ShortCode: shortCode,
      RequestType: 'Pull',
      NominatedNumber: phone,
      CallBackURL: `${address}/lookup`,
    });
    // 1001 means it was already allowed.
    if (!['1000', '1001'].includes(String(answer.ResponseStatus))) {
      throw new Error(`Safaricom refused: ${JSON.stringify(answer)}`);
    }
  }

  /**
   * Every payment in a period, in the same shape as a confirmation. Safaricom
   * only goes back 48 hours.
   */
  async paymentsBetween(shortCode, from, to) {
    const found = new Map();
    for (let offset = 0; ;) {
      const answer = await this.#post('Looking up payments', '/pulltransactions/v1/query', {
        ShortCode: shortCode,
        StartDate: nairobiTime(from),
        EndDate: nairobiTime(to),
        OffSetValue: String(offset),
      });
      const code = String(answer.ResponseCode);
      if (code === '1001') break;
      const rows = [answer.Response ?? []].flat(Infinity).filter((r) => r?.transactionId);
      if (code !== '1000' || (rows.length === 0 && offset === 0)) {
        // Don't log the answer: it can hold phone numbers. Its field names can't.
        const fields = [...Object.keys(answer), ...Object.keys([answer.Response].flat(Infinity)[0] ?? {})];
        throw new Error(`Safaricom's list could not be read (code ${code}, fields ${fields})`);
      }
      const before = found.size;
      for (const r of rows) {
        found.set(r.transactionId, {
          TransID: r.transactionId,
          TransAmount: r.amount,
          TransTime: String(r.trxDate ?? '').replace(/\D/g, '').slice(0, 14),
          BillRefNumber: r.billreference,
          BusinessShortCode: shortCode,
        });
      }
      // No more pages, or the same page again.
      if (found.size === before) break;
      offset += rows.length;
    }
    return [...found.values()];
  }
}

/** The live service names some fields "Response Status", not "ResponseStatus". */
function withoutSpaces(value) {
  if (Array.isArray(value)) return value.map(withoutSpaces);
  if (value === null || typeof value !== 'object') return value;
  return Object.fromEntries(
    Object.entries(value).map(([name, v]) => [name.replace(/\s/g, ''), withoutSpaces(v)]),
  );
}

/** The documents say "0", but the live service has also answered "00000000". */
const accepted = (code) => /^0+$/.test(String(code));

/** "2026-12-22 18:00:00" */
const nairobiTime = (date) =>
  new Date(date.getTime() + 3 * 60 * 60 * 1000).toISOString().slice(0, 19).replace('T', ' ');
