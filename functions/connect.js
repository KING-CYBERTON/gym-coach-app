// Tells Safaricom where to report payments. Run after deploying:
//
//   npm run connect -- sandbox 600000 2547XXXXXXXX
//   npm run connect -- production <your Paybill> <Safaricom line on the account>
//
// The keys are read from Firebase's Secret Manager and never printed.
import { execFileSync } from 'node:child_process';
import { Daraja } from './daraja.js';

const PROJECT = 'gym-coach-dd1c5';

const [where, shortCode, phone] = process.argv.slice(2);
if (!['sandbox', 'production'].includes(where)
  || !/^\d{5,7}$/.test(shortCode ?? '') || !/^254\d{9}$/.test(phone ?? '')) {
  console.error('Use: npm run connect -- sandbox|production <Paybill or Till> <2547XXXXXXXX>');
  process.exit(1);
}

const secret = (name) => execFileSync(
  'npx', ['firebase', 'functions:secrets:access', name, '--project', PROJECT],
  { encoding: 'utf8', stdio: ['ignore', 'pipe', 'inherit'], shell: process.platform === 'win32' },
).trim();

const daraja = new Daraja({
  where,
  key: secret('MPESA_CONSUMER_KEY'),
  secret: secret('MPESA_CONSUMER_SECRET'),
});
const address = `https://africa-south1-${PROJECT}.cloudfunctions.net/paymentIn/${secret('PAYMENT_URL_TOKEN')}`;

// One refusal doesn't stop the other step, so this can be run again.
async function step(done, ifRefused, action) {
  try {
    await action();
    console.log(done);
  } catch (error) {
    console.error(`${error.message}\n${ifRefused}`);
    process.exitCode = 1;
  }
}

await step(
  `Safaricom will report ${where} payments to ${shortCode}.`,
  'If this command connected the Paybill before, that is expected and it still works: Safaricom takes the live address only once.',
  () => daraja.reportPayments(shortCode, address),
);
await step(
  'Missed payments can be looked up.',
  'Missed payments can\'t be looked up yet. Payments are still reported as they happen.',
  () => daraja.allowLookups(shortCode, phone, address),
);
