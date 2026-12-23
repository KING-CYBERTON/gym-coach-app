// Which workout a client does today. Follows `nextDay` in `lib/store.dart`: the
// plan day after their last workout, skipping days with no exercises.

const nairobiDay = (date) =>
  new Date(date.getTime() + 3 * 60 * 60 * 1000).toISOString().slice(0, 10);

/** The name of today's workout, or null when the client has no plan. */
export async function todaysWorkoutName(db, gymId, clientId, now) {
  const gym = db.collection('gyms').doc(gymId);
  const [client, workouts] = await Promise.all([
    gym.collection('clients').doc(clientId).get(),
    gym.collection('workouts').where('clientId', '==', clientId).get(),
  ]);
  const newestFirst = workouts.docs.map((d) => d.data())
    .sort((a, b) => Date.parse(b.startedAt) - Date.parse(a.startedAt));

  const last = newestFirst[0];
  if (last && nairobiDay(new Date(last.startedAt)) === nairobiDay(now)) return last.dayName;

  const planId = client.data()?.planId;
  if (!planId) return null;
  const plan = (await gym.collection('plans').doc(planId).get()).data();
  const days = (plan?.days ?? []).filter((d) => d.items.length > 0);
  if (days.length === 0) return null;
  const done = newestFirst.find(
    (w) => w.planId === planId && w.items.some((i) => i.done > 0),
  );
  return days[done ? (done.dayIndex + 1) % days.length : 0].name;
}
