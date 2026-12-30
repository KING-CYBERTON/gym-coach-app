// How members check themselves in from the Gym Coach app. Each gym turns the
// ways on or off. `checkin/` in Firebase checks every app check-in; this file
// only makes the QR codes the app scans.
//
// A QR code holds `GCIN1.<gym id>.<slot>.<signature>`. The signature is made
// with the gym's own key, so nobody can make a code for a gym from its id.
// - Printed: slot `P`. It never changes, so a photo of it works anywhere. It is
//   the cheap start; a gym where photos get passed around turns on another way.
// - Changing: slot is the 30-second window it was shown in, so a photo of it
//   stops working within about a minute and a half.
// Each way stands alone: none needs another to be on.

export const METHODS = {
  card: 'Card tap at the front desk',
  printedQr: 'Printed QR code',
  location: 'Phone near the gym',
  email: 'Code sent by email',
  rotatingQr: 'Changing QR code on a desk screen',
};

// The cheap start: a printed code, and cards for gyms that have a reader. The
// rest are turned on as the gym grows.
export const DEFAULT_SETTINGS = {
  id: 'checkIn',
  methods: { card: true, printedQr: true, location: false, email: false, rotatingQr: false },
  lat: null,
  lng: null,
  radius: 100,
  key: null,
};

export const SLOT_MS = 30000;
export const slotAt = (ms) => Math.floor(ms / SLOT_MS);

const b64url = (bytes) => btoa(String.fromCharCode(...bytes)).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');

export function newKey() {
  return b64url(globalThis.crypto.getRandomValues(new Uint8Array(32)));
}

const fromB64url = (s) => Uint8Array.from(atob(s.replace(/-/g, '+').replace(/_/g, '/')), (c) => c.charCodeAt(0));

/** The text of a QR code for `slot`: a 30-second window, or 'P' for the printed one. */
export async function qrText(key, gymId, slot) {
  const k = await crypto.subtle.importKey('raw', fromB64url(key), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
  const mac = new Uint8Array(await crypto.subtle.sign('HMAC', k, new TextEncoder().encode(`${gymId}.${slot}`)));
  return `GCIN1.${gymId}.${slot}.${b64url(mac.slice(0, 16))}`;
}

/** Problems with the settings that would stop app check-ins working. */
export function settingsProblems(s) {
  const out = [];
  const needsPlace = s.methods.location;
  if (needsPlace && (typeof s.lat !== 'number' || typeof s.lng !== 'number')) {
    out.push('Set where the gym is, so the app can check the phone is near it.');
  }
  if (needsPlace && !(s.radius >= 20 && s.radius <= 2000)) out.push('Set a distance between 20 and 2,000 metres.');
  if ((s.methods.printedQr || s.methods.rotatingQr) && !s.key) out.push('Make the gym\u2019s QR key.');
  return out;
}
