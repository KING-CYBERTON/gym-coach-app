// Lets an instructor use their gym from Claude and other agents, over MCP.
// Kept apart from `functions/`, so it can be switched on without the payments.
import { initializeApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { getFirestore } from 'firebase-admin/firestore';
import { logger } from 'firebase-functions';
import { onRequest } from 'firebase-functions/https';
import { createApp } from './app.js';

initializeApp();

// Agents sign in to this address, so it must be the one the website opens at.
const site = process.env.FUNCTIONS_EMULATOR ? 'http://127.0.0.1:5000' : 'https://gymcoach.ayopa.co.ke';

// In Belgium because Firebase's websites can't pass requests on to Johannesburg.
export const mcp = onRequest(
  { region: 'europe-west1', maxInstances: 5, memory: '512MiB', timeoutSeconds: 60 },
  createApp({ db: getFirestore(), auth: getAuth(), site, logger }),
);
