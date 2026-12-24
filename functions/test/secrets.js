// Made-up secrets for the tests, so they never ask Firebase for the real ones.
import { writeFileSync } from 'node:fs';

writeFileSync('.secret.local', `PAYMENT_URL_TOKEN=test-token
MPESA_CONSUMER_KEY=test
MPESA_CONSUMER_SECRET=test
MPESA_PASSKEY=passkey
PAYSTACK_SECRET_KEY=sk_test_paystack
STRIPE_SECRET_KEY=sk_test_stripe
`);
