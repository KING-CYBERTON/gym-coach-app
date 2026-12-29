#!/usr/bin/env bash
# Switches paying by card on or off, and puts it live. Run setup.sh first, then
# this from the same folder:
#
#   bash cards.sh
#
# Safe to run again. The keys are typed into Firebase's own hidden prompt.
set -euo pipefail
cd "$(dirname "$0")"

project=gym-coach-dd1c5
if [[ ! -f ".env.$project" ]]; then
  echo "M-Pesa isn't set up in this folder. Run setup.sh first, or use the folder it was run in." >&2
  exit 1
fi
live='^(sk|rk)_live_[A-Za-z0-9_]+$'
if grep -q '^MPESA_WHERE=sandbox$' ".env.$project"; then live='^(sk|rk)_(live|test)_[A-Za-z0-9_]+$'; fi
fb() { npx firebase "$@" --project "$project"; }
state() { # secret name
  if [[ "$(fb functions:secrets:access "$1" 2>/dev/null || true)" =~ $live ]]; then echo on; else echo off; fi
}

npm ci --no-audit --no-fund
npm ci --no-audit --no-fund --prefix ../accounts
npm ci --no-audit --no-fund --prefix ../alerts
npm ci --no-audit --no-fund --prefix ../mcp

for card in Paystack Stripe; do
  name="$(echo "$card" | tr '[:lower:]' '[:upper:]')_SECRET_KEY"
  if ! fb functions:secrets:access "$name" >/dev/null 2>&1; then
    printf off | fb functions:secrets:set "$name" --data-file=-
  fi
  read -rp "$card is $(state "$name"). Enter a new secret key for it? (y/N) " answer
  if [[ "$answer" =~ ^[Yy] ]]; then
    echo "Paste the $card secret key, or type off. It stays hidden."
    echo "If you're asked to re-deploy now, answer no. That comes next."
    fb functions:secrets:set "$name"
    echo "$card is now $(state "$name")."
  fi
done

npm run deploy
echo "Done: https://gymcoach.ayopa.co.ke/billing"
