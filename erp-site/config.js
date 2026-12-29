// The product's name, in one place. A placeholder until the name is chosen.
export const BRAND = 'GymDesk';
export const TAGLINE = 'Front desk and office for gyms that use Gym Coach';

// Not secret. `firestore.rules` protects the data. The same project as the
// Gym Coach app, so both see one set of records.
export const FIREBASE = {
  apiKey: 'AIzaSyAy7LzG6k6xrvWyH9ff4ow0TCoA-1NwhHE',
  authDomain: 'gym-coach-dd1c5.firebaseapp.com',
  projectId: 'gym-coach-dd1c5',
  appId: '1:659639572924:web:df3b7078e2d600cd36b3b9',
};

const local = ['localhost', '127.0.0.1'].includes(location.hostname);
const hosted = /(^|\.)(web\.app|firebaseapp\.com|ayopa\.co\.ke)$/.test(location.hostname);

// Made-up data kept in the page, for trying it out: with ?demo, or anywhere
// that isn't the real site or the emulators.
export const DEMO = new URLSearchParams(location.search).has('demo') || !(local || hosted);
export const EMULATOR = local;
