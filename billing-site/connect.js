// Where an instructor lets Claude or another agent into their gym, and sees or
// ends the connections. `mcp/` does the work. An agent opens this page with its
// request in the address.
import { initializeApp } from 'https://www.gstatic.com/firebasejs/13.5.1/firebase-app.js';
import {
  connectAuthEmulator, initializeAuth, inMemoryPersistence, sendPasswordResetEmail,
  signInWithEmailAndPassword, signOut,
} from 'https://www.gstatic.com/firebasejs/13.5.1/firebase-auth.js';

// Not secret, as in billing.js.
const local = location.hostname === 'localhost' || location.hostname === '127.0.0.1';
const app = initializeApp({
  apiKey: 'AIzaSyAy7LzG6k6xrvWyH9ff4ow0TCoA-1NwhHE',
  authDomain: 'gym-coach-dd1c5.firebaseapp.com',
  projectId: local ? 'demo-gym-coach' : 'gym-coach-dd1c5',
  appId: '1:659639572924:web:df3b7078e2d600cd36b3b9',
});
// Forgotten when the page closes, so each connection needs the password.
const auth = initializeAuth(app, { persistence: inMemoryPersistence });
if (local) connectAuthEmulator(auth, 'http://127.0.0.1:9099', { disableWarnings: true });

const $ = (id) => document.getElementById(id);
const show = (name) => {
  for (const id of ['loading', 'problem', 'ask', 'list']) $(id).hidden = id !== name;
};
const note = (id, text, kind = '') => {
  $(id).textContent = text;
  $(id).className = `note ${kind}`;
};

const OFFLINE = "Can't reach the internet. Check your connection and try again.";
const PROBLEMS = {
  'auth/invalid-credential': "The email or password isn't right.",
  'auth/wrong-password': "The email or password isn't right.",
  'auth/user-not-found': "The email or password isn't right.",
  'auth/invalid-email': 'Enter a full email address.',
  'auth/too-many-requests': 'Too many tries. Wait a few minutes, then try again.',
  'auth/network-request-failed': OFFLINE,
};

/** A problem already worded for the person. */
class Told extends Error {}

async function call(path, body) {
  const headers = { 'Content-Type': 'application/json' };
  if (auth.currentUser) headers.Authorization = `Bearer ${await auth.currentUser.getIdToken()}`;
  let answer;
  try {
    answer = await fetch(path, body
      ? { method: 'POST', headers, body: JSON.stringify(body) } : { headers });
  } catch {
    throw new Told(OFFLINE);
  }
  const data = await answer.json().catch(() => ({}));
  if (!answer.ok) throw new Told(data.problem ?? "That didn't work. Try again.");
  return data;
}

const params = new URLSearchParams(location.search);
const request = params.has('redirect_uri') || params.has('client_id')
  ? Object.fromEntries(params) : null;

async function start() {
  if (request) {
    try {
      const { agent, host, no } = await call('/oauth/request', { request });
      const own = ['localhost', '127.0.0.1', '[::1]'].includes(host);
      document.querySelector('.agent').textContent = own ? 'an app' : agent;
      $('host').textContent = own ? 'this computer' : host;
      $('own-computer').hidden = !own;
      $('no').addEventListener('click', () => location.assign(no));
    } catch (e) {
      $('problem-text').textContent = e instanceof Told ? e.message : "That didn't work. Try again.";
      show('problem');
      return;
    }
    $('go').textContent = 'Log in and connect';
  }
  $('for-agent').hidden = !request;
  $('write-row').hidden = !request;
  $('no').hidden = !request;
  $('for-list').hidden = Boolean(request);
  show('ask');
}

$('login-form').addEventListener('submit', async (event) => {
  event.preventDefault();
  $('go').disabled = true;
  note('note', request ? 'Connecting…' : 'Logging in…');
  try {
    await signInWithEmailAndPassword(auth, $('email').value.trim(), $('password').value);
    if (request) {
      const { to } = await call('/oauth/approve', { request, canWrite: $('write').checked });
      location.assign(to);
      return;
    }
    await list();
    $('password').value = '';
    $('list').querySelector('h1').focus();
  } catch (e) {
    note('note', e instanceof Told ? e.message : PROBLEMS[e.code] ?? "That didn't work. Try again.", 'bad');
    if (auth.currentUser) await signOut(auth);
  }
  $('go').disabled = false;
});

$('forgot').addEventListener('click', async () => {
  const email = $('email').value.trim();
  if (!email) {
    note('note', 'Enter your email first.', 'bad');
    $('email').focus();
    return;
  }
  try {
    await sendPasswordResetEmail(auth, email);
    note('note', 'If there is a login with that email, we sent it a link to choose a new password.');
  } catch (e) {
    note('note', PROBLEMS[e.code] ?? "That didn't work. Try again.", 'bad');
  }
});

const day = (iso) => new Date(iso).toLocaleDateString('en-GB', {
  timeZone: 'Africa/Nairobi', day: 'numeric', month: 'long', year: 'numeric',
});

async function list() {
  const { address, connections } = await call('/oauth/connections');
  $('address').textContent = address;
  $('none').hidden = connections.length > 0;
  $('connections').replaceChildren(...connections.map((c) => {
    const row = document.createElement('li');
    const text = document.createElement('span');
    text.textContent = `${c.agent}, since ${day(c.createdAt)}. ${c.canWrite ? 'Can see and change things.' : 'Can only see things.'}`;
    const button = document.createElement('button');
    button.className = 'quiet';
    button.textContent = 'Disconnect';
    button.setAttribute('aria-label', `Disconnect ${c.agent}, connected ${day(c.createdAt)}`);
    button.addEventListener('click', async () => {
      button.disabled = true;
      try {
        await call('/oauth/disconnect', { id: c.id });
        await list();
        note('list-note', 'Disconnected.', 'good');
      } catch (e) {
        button.disabled = false;
        note('list-note', e instanceof Told ? e.message : "That didn't work. Try again.", 'bad');
      }
    });
    row.append(text, button);
    return row;
  }));
  show('list');
}

start();
