#!/usr/bin/env bash
# Puts the payment functions and the billing website live. Run it in Google
# Cloud Shell or any terminal with Node 22 or newer:
#
#   bash functions/setup.sh sandbox       test money, from the development branch
#   bash functions/setup.sh production    real money, from main or, to test, development
#
# Safe to run again. The keys are typed into Firebase's own hidden prompt.
set -euo pipefail
cd "$(dirname "$0")"

where="${1:-}"
if [[ "$where" != sandbox && "$where" != production ]]; then
  echo "Use: bash functions/setup.sh sandbox|production" >&2
  exit 1
fi
# Real money runs what has been approved into main. Tests of it run from
# development.
branch=$(git rev-parse --abbrev-ref HEAD)
if [[ "$where" == production && "$branch" != main && "$branch" != development ]]; then
  echo "This copy is on '$branch'. Real payments are set up from main or development." >&2
  exit 1
fi
project=gym-coach-dd1c5
env_file=".env.$project"
fb() { npx firebase "$@" --project "$project"; }

ask() { # question, pattern
  local answer
  while true; do
    read -rp "$1: " answer
    if [[ "$answer" =~ ^$2$ ]]; then
      echo "$answer"
      return
    fi
    echo "That doesn't look right. Try again." >&2
  done
}

npm ci --no-audit --no-fund
# Deployed together, because all groups and the website share one project.
npm ci --no-audit --no-fund --prefix ../accounts
npm ci --no-audit --no-fund --prefix ../alerts
npm ci --no-audit --no-fund --prefix ../mcp
npx firebase login --no-localhost

# What each instructor pays a month, in shillings.
price=300
# What the Claude assistant add-on costs a month. 0 keeps it off sale, hidden
# on the website and in the app. About $10; M-Pesa takes only shillings.
assistant_price=1300
paybill=4573835
# Safaricom's own test Paybill.
if [[ "$where" == sandbox ]]; then paybill=174379; fi
echo "Setting up $where payments: KES $price a month, and KES $assistant_price for the Claude assistant, to Paybill $paybill."
phone=$(ask "Safaricom number on that Paybill, like 254712345678" '254[17][0-9]{8}')
cat > "$env_file" <<EOF
MONTHLY_KES=$price
ASSISTANT_KES=$assistant_price
FREE_DAYS=14
MPESA_SHORT_CODE=$paybill
MPESA_WHERE=$where
EOF

for name in MPESA_CONSUMER_KEY MPESA_CONSUMER_SECRET MPESA_PASSKEY; do
  echo "Paste $name for $where. It stays hidden."
  fb functions:secrets:set "$name"
done

# Paying by card stays off until cards.sh is given real keys.
for name in PAYSTACK_SECRET_KEY STRIPE_SECRET_KEY; do
  if ! fb functions:secrets:access "$name" >/dev/null 2>&1; then
    printf off | fb functions:secrets:set "$name" --data-file=-
  fi
done

# Kept between runs, because Safaricom accepts the live address only once. Never
# shared between test and real money, so a test payment can't count as real.
if [[ "$(fb functions:secrets:access PAYMENT_URL_TOKEN 2>/dev/null || true)" != "$where-"* ]]; then
  token="$where-$(node -e "console.log(require('crypto').randomBytes(32).toString('hex'))")"
  printf '%s' "$token" | fb functions:secrets:set PAYMENT_URL_TOKEN --data-file=-
fi

# A project's first deploy often fails, because Google needs a few minutes to
# give its own services access.
for try in 1 2 3; do
  if npm run deploy; then break; fi
  if [[ "$try" == 3 ]]; then
    echo "The deploy failed 3 times, so Safaricom was not contacted. Your keys are saved." >&2
    echo "To finish later without typing them again, run this:" >&2
    echo "  cd '$PWD' && npm run deploy && node connect.js $where $paybill $phone" >&2
    exit 1
  fi
  echo "The deploy didn't finish. Trying again in 3 minutes. Leave this open."
  sleep 180
done

if ! node connect.js "$where" "$paybill" "$phone"; then
  echo "Safaricom didn't accept every step. The lines above say what that means."
fi
echo "Done: https://$project.web.app"
echo "The same website opens at https://gymcoach.ayopa.co.ke once that address is"
echo "connected. The README says how."
