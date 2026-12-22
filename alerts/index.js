// Alerts for clients whose instructor changes their workout plan. Kept apart
// from `functions/`, so it can be switched on before M-Pesa is ready.
import { initializeApp } from 'firebase-admin/app';
import { getFirestore } from 'firebase-admin/firestore';
import { getMessaging } from 'firebase-admin/messaging';
import { setGlobalOptions } from 'firebase-functions';
import { onDocumentUpdated } from 'firebase-functions/firestore';
import { Alerts, newExercises, newPlanFor } from './alerts.js';

setGlobalOptions({ region: 'africa-south1', maxInstances: 5 });

initializeApp();
const alerts = new Alerts(getFirestore(), getMessaging());

export const clientPlanChanged = onDocumentUpdated('gyms/{gymId}/clients/{clientId}', async (event) => {
  const { gymId, clientId } = event.params;
  if (newPlanFor(event.data.before.data(), event.data.after.data())) {
    await alerts.tell(gymId, clientId);
  }
});

export const planEdited = onDocumentUpdated('gyms/{gymId}/plans/{planId}', async (event) => {
  const { gymId, planId } = event.params;
  if (newExercises(event.data.before.data(), event.data.after.data())) {
    await alerts.planChanged(gymId, planId);
  }
});
