#!/usr/bin/env bash
# Signs the newest Google Play bundle. Run it in Google Cloud Shell, logged in
# as the owner of the Firebase project:
#
#   bash play/sign.sh
#
# The first run makes the upload key and keeps it, with its password, in the
# project's Secret Manager. Later runs use the same key. Neither is printed or
# left on the disk.
set -euo pipefail

project=gym-coach-dd1c5
secret=play-upload-key
bundle=https://github.com/KING-CYBERTON/gym-coach-app/releases/download/${TAG:-test-main}/gym-coach-play-unsigned.aab
out=${1:-$HOME/gym-coach-play.aab}

umask 077
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
gc() { gcloud --project "$project" --quiet "$@"; }

echo 'Fetching the newest bundle'
curl -fsSL -o "$work/app.aab" "$bundle"

gc services enable secretmanager.googleapis.com
# Listing, unlike opening, tells "there is no key yet" from "not allowed" or
# "no internet". A second key must never be made by mistake.
found=$(gc secrets list --format='value(name.basename())')
if ! grep -qx "$secret" <<< "$found"; then
  echo 'Making your upload key'
  KEY_PASSWORD=$(openssl rand -hex 24)
  export KEY_PASSWORD
  keytool -genkeypair -keystore "$work/new.p12" -storetype PKCS12 \
    -storepass:env KEY_PASSWORD -alias upload -keyalg RSA -keysize 4096 \
    -validity 10950 -dname 'CN=Gym Coach' 2> /dev/null
  # The password on the first line, then the key. Saved as one secret, so one
  # can't be there without the other.
  { echo "$KEY_PASSWORD"; base64 -w0 "$work/new.p12"; } |
    gc secrets create "$secret" --replication-policy=automatic --data-file=-
fi

# Always signs with what was saved, which proves that it can be read back.
gc secrets versions access latest --secret="$secret" > "$work/saved"
KEY_PASSWORD=$(head -n1 "$work/saved")
export KEY_PASSWORD
tail -n +2 "$work/saved" | base64 -d > "$work/key.p12"

echo 'Signing'
jarsigner -keystore "$work/key.p12" -storetype PKCS12 \
  -storepass:env KEY_PASSWORD -sigalg SHA256withRSA -digestalg SHA-256 \
  -signedjar "$work/signed.aab" "$work/app.aab" upload > /dev/null
jarsigner -verify "$work/signed.aab" | grep -q '^jar verified'
mv "$work/signed.aab" "$out"

echo "Done. Your signed bundle: $out"
echo 'Its key has this SHA-256 fingerprint, which Play Console also shows:'
keytool -list -v -keystore "$work/key.p12" -storepass:env KEY_PASSWORD \
  -alias upload 2> /dev/null | grep 'SHA256:'
if command -v cloudshell > /dev/null; then cloudshell download "$out"; fi
