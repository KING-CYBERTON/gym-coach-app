// Deletes a login and its data for someone without the app. `accounts/` does
// the work.
import { initializeApp } from 'https://www.gstatic.com/firebasejs/13.5.1/firebase-app.js';
import {
  connectAuthEmulator, initializeAuth, inMemoryPersistence, sendPasswordResetEmail,
  signInWithEmailAndPassword, signOut,
} from 'https://www.gstatic.com/firebasejs/13.5.1/firebase-auth.js';
import {
  connectFunctionsEmulator, getFunctions, httpsCallable,
} from 'https://www.gstatic.com/firebasejs/13.5.1/firebase-functions.js';

// Not secret, as in billing.js.
const local = location.hostname === 'localhost' || location.hostname === '127.0.0.1';
const app = initializeApp({
  apiKey: 'AIzaSyAy7LzG6k6xrvWyH9ff4ow0TCoA-1NwhHE',
  authDomain: 'gym-coach-dd1c5.firebaseapp.com',
  projectId: local ? 'demo-gym-coach' : 'gym-coach-dd1c5',
  appId: '1:659639572924:web:df3b7078e2d600cd36b3b9',
});
const auth = initializeAuth(app, { persistence: inMemoryPersistence });
const functions = getFunctions(app, 'africa-south1');
if (local) {
  connectAuthEmulator(auth, 'http://127.0.0.1:9099', { disableWarnings: true });
  connectFunctionsEmulator(functions, '127.0.0.1', 5001);
}

const $ = (id) => document.getElementById(id);
const note = (text, kind = '') => {
  $('note').textContent = text;
  $('note').className = `note ${kind}`;
};

const PROBLEMS = {
  'auth/invalid-credential': "The email or password isn't right.",
  'auth/wrong-password': "The email or password isn't right.",
  'auth/user-not-found': "The email or password isn't right.",
  'auth/invalid-email': 'Enter a full email address.',
  'auth/too-many-requests': 'Too many tries. Wait a few minutes, then try again.',
  'auth/network-request-failed': "Can't reach the internet. Check your connection and try again.",
};

$('delete-form').addEventListener('submit', async (event) => {
  event.preventDefault();
  const button = event.submitter;
  button.disabled = true;
  note('Deleting. Keep this page open…');
  try {
    await signInWithEmailAndPassword(auth, $('email').value.trim(), $('password').value);
    await httpsCallable(functions, 'deleteAccount', { timeout: 300000 })();
    await signOut(auth);
    $('ask').hidden = true;
    $('done').hidden = false;
    $('done').querySelector('h1').focus();
  } catch (e) {
    note(PROBLEMS[e.code] ?? "Your account isn't fully deleted yet. Try again, or write to us.", 'bad');
  } finally {
    button.disabled = false;
  }
});

$('forgot').addEventListener('click', async () => {
  const email = $('email').value.trim();
  if (!email) {
    note('Enter your email first.', 'bad');
    $('email').focus();
    return;
  }
  try {
    await sendPasswordResetEmail(auth, email);
    note('If there is a login with that email, we sent it a link to choose a new password.');
  } catch (e) {
    note(PROBLEMS[e.code] ?? "That didn't work. Try again.", 'bad');
  }
});
