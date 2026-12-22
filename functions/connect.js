// Tells Safaricom where to report payments. Run after deploying:
//
//   npm run connect -- sandbox 600000
//   npm run connect -- production <your Paybill>
//
// The keys are read from Firebase's Secret Manager and never printed.
import { execFileSync } from 'node:child_process';

const PROJECT = 'gym-coach-dd1c5';
const HOSTS = {
  sandbox: 'https://sandbox.safaricom.co.ke',
  production: 'https://api.safaricom.co.ke',
};

const [where, shortCode] = process.argv.slice(2);
const host = HOSTS[where];
if (!host || !/^\d{5,7}$/.test(shortCode ?? '')) {
  console.error('Use: npm run connect -- sandbox|production <Paybill or Till>');
  process.exit(1);
}

const secret = (name) => execFileSync(
  'npx', ['firebase', 'functions:secrets:access', name, '--project', PROJECT],
  { encoding: 'utf8', stdio: ['ignore', 'pipe', 'inherit'], shell: process.platform === 'win32' },
).trim();

async function call(what, url, options) {
  const res = await fetch(url, options);
  const text = await res.text();
  if (!res.ok) throw new Error(`${what} failed (${res.status}): ${text}`);
  return JSON.parse(text);
}

const login = Buffer.from(
  `${secret('MPESA_CONSUMER_KEY')}:${secret('MPESA_CONSUMER_SECRET')}`,
).toString('base64');
const { access_token: accessToken } = await call(
  'Logging in to Safaricom',
  `${host}/oauth/v1/generate?grant_type=client_credentials`,
  { headers: { Authorization: `Basic ${login}` } },
);

const address = `https://africa-south1-${PROJECT}.cloudfunctions.net/paymentIn/${secret('PAYMENT_URL_TOKEN')}`;
const answer = await call('Registering the address', `${host}/mpesa/c2b/v2/registerurl`, {
  method: 'POST',
  headers: { Authorization: `Bearer ${accessToken}`, 'Content-Type': 'application/json' },
  body: JSON.stringify({
    ShortCode: shortCode,
    // If our check can't be reached, let the payment through.
    ResponseType: 'Completed',
    ConfirmationURL: `${address}/confirm`,
    ValidationURL: `${address}/check`,
  }),
});
if (String(answer.ResponseCode) !== '0') {
  throw new Error(`Safaricom refused: ${JSON.stringify(answer)}`);
}
console.log(`Safaricom will report ${where} payments to ${shortCode}.`);
