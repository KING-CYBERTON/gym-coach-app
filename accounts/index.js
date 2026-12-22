// Lets people delete their own login and data, from the app or the website.
// Kept apart from `functions/`, so it can be switched on before M-Pesa is ready.
import { initializeApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { getFirestore } from 'firebase-admin/firestore';
import { getStorage } from 'firebase-admin/storage';
import { HttpsError, onCall } from 'firebase-functions/https';
import { Accounts } from './accounts.js';

initializeApp({ storageBucket: 'gym-coach-dd1c5.firebasestorage.app' });

/** The password must have been typed this recently, not just once long ago. */
const FRESH_SECONDS = 10 * 60;

export const deleteAccount = onCall(
  // A gym with many videos takes a while.
  { region: 'africa-south1', maxInstances: 5, timeoutSeconds: 300 },
  async ({ auth }) => {
    if (!auth) throw new HttpsError('unauthenticated', 'Log in first.');
    if (Date.now() / 1000 - auth.token.auth_time > FRESH_SECONDS) {
      throw new HttpsError('failed-precondition', 'Enter your password again.');
    }
    await new Accounts(getFirestore(), getAuth(), getStorage().bucket()).delete(auth.uid);
    return {};
  },
);
