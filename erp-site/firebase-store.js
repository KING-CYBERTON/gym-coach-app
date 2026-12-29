// The real gym, in the Gym Coach Firestore. Members are the app's clients, so a
// member added here shows in the instructor's app, and a payment recorded here
// moves the paid-to date the app shows.
import { initializeApp } from 'https://www.gstatic.com/firebasejs/13.5.1/firebase-app.js';
import {
  browserLocalPersistence, connectAuthEmulator, initializeAuth, onAuthStateChanged,
  sendPasswordResetEmail, signInWithEmailAndPassword, signOut,
} from 'https://www.gstatic.com/firebasejs/13.5.1/firebase-auth.js';
import {
  collection, connectFirestoreEmulator, doc, getDoc, getFirestore, onSnapshot, query, where, writeBatch,
} from 'https://www.gstatic.com/firebasejs/13.5.1/firebase-firestore.js';
import { EMULATOR, FIREBASE } from './config.js';
import { DAY } from './logic.js';

const COLLECTIONS = ['clients', 'staff', 'cards', 'membershipPlans', 'memberships', 'memberPayments', 'visits', 'classes', 'officeSettings'];
const millis = (t) => (t && typeof t.toMillis === 'function' ? t.toMillis() : t ?? null);

export function firebaseStore() {
  const app = initializeApp({ ...FIREBASE, projectId: EMULATOR ? 'demo-gym-coach' : FIREBASE.projectId });
  const auth = initializeAuth(app, { persistence: browserLocalPersistence });
  const db = getFirestore(app);
  if (EMULATOR) {
    connectAuthEmulator(auth, 'http://127.0.0.1:9099', { disableWarnings: true });
    connectFirestoreEmulator(db, '127.0.0.1', 8080);
  }
  let gymId = null;
  let stops = [];
  const stop = () => { stops.forEach((s) => s()); stops = []; };

  return {
    demo: false,
    signIn: (email, password) => signInWithEmailAndPassword(auth, email, password),
    resetPassword: (email) => sendPasswordResetEmail(auth, email),
    signOut: () => { stop(); return signOut(auth); },

    onSession(cb) {
      onAuthStateChanged(auth, async (user) => {
        stop();
        gymId = null;
        if (!user) return cb({ kind: 'signedOut' });
        try {
          const me = (await getDoc(doc(db, 'users', user.uid))).data();
          // Only a gym's own login runs its office. Clients and logins without a gym can't.
          if (!me || me.clientId != null || me.gymId !== user.uid) return cb({ kind: 'notOwner', email: user.email });
          const [gym, billing, modules] = await Promise.all(
            [doc(db, 'gyms', user.uid), doc(db, 'billing', user.uid), doc(db, 'modules', user.uid)].map(getDoc),
          );
          const gymName = gym.data()?.name ?? 'Your gym';
          const locksAt = millis(billing.data()?.locksAt);
          if (locksAt != null && locksAt < Date.now()) return cb({ kind: 'locked', gymName });
          // FitOffice is an add-on, like the assistant: see `modules` in firestore.rules.
          const activeUntil = millis(modules.data()?.officePaidUntil);
          if (activeUntil == null || activeUntil < Date.now()) return cb({ kind: 'off', gymName, activeUntil });
          gymId = user.uid;
          cb({ kind: 'on', gymName, activeUntil, gymId });
        } catch (e) {
          cb({ kind: 'problem', message: e.message });
        }
      });
    },

    watch(cb, onError) {
      const state = Object.fromEntries(COLLECTIONS.map((c) => [c, []]));
      const ready = new Set();
      for (const name of COLLECTIONS) {
        let q = collection(db, 'gyms', gymId, name);
        // Older visits aren't on any page, and every one read costs.
        if (name === 'visits') q = query(q, where('inAt', '>', Date.now() - 35 * DAY));
        stops.push(onSnapshot(q, (snap) => {
          state[name] = snap.docs.map((d) => ({ id: d.id, ...d.data() }));
          ready.add(name);
          if (ready.size === COLLECTIONS.length) cb({ ...state });
        }, (e) => onError?.(e)));
      }
    },

    async commit(ops) {
      const batch = writeBatch(db);
      for (const { op, coll, id, data } of ops) {
        const ref = doc(db, 'gyms', gymId, coll, id);
        if (op === 'set') batch.set(ref, data);
        else if (op === 'update') batch.update(ref, data);
        else if (op === 'delete') batch.delete(ref);
      }
      await batch.commit();
    },
  };
}
