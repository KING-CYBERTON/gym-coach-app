// Runs the whole way in against local copies of Firebase: the website's
// addresses, the sign-in and the tools, with a real MCP client. Needs Java.
// Run `npm test`.
import assert from 'node:assert/strict';
import { createHash, randomBytes } from 'node:crypto';
import { before, beforeEach, test } from 'node:test';
import { Client } from '@modelcontextprotocol/sdk/client/index.js';
import { StreamableHTTPClientTransport } from '@modelcontextprotocol/sdk/client/streamableHttp.js';
import { initializeApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { getFirestore, Timestamp } from 'firebase-admin/firestore';
import { Connections, REFRESH_DAYS, RETRY_MINUTES } from '../connections.js';
import { dayIn, monthAfter, stageOn } from '../gym.js';
import { agentAt } from '../oauth.js';

const PROJECT = 'demo-gym-coach';
const SITE = 'http://127.0.0.1:5000';
const CLAUDE = 'https://claude.ai/api/mcp/auth_callback';
const PASSWORD = 'a long password';
initializeApp({ projectId: PROJECT });
const db = getFirestore();
const auth = getAuth();

const DAY = 24 * 60 * 60 * 1000;
const today = () => dayIn(Date.now());
const daysAgo = (n) => dayIn(Date.now() - n * DAY);

const post = (path, body, token) => fetch(SITE + path, {
  method: 'POST',
  headers: { 'Content-Type': 'application/json', ...(token && { Authorization: `Bearer ${token}` }) },
  body: JSON.stringify(body),
});
const form = (path, fields) => fetch(SITE + path, { method: 'POST', body: new URLSearchParams(fields) });

/** Logs in the way the website does. */
async function login(uid) {
  const answer = await fetch(
    `http://${process.env.FIREBASE_AUTH_EMULATOR_HOST}/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=x`,
    { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ email: `${uid}@example.com`, password: PASSWORD, returnSecureToken: true }) },
  );
  return (await answer.json()).idToken;
}

const target = { sets: 3, reps: 8, kg: 20, rest: 60 };
async function addGym(uid) {
  const gym = `gyms/${uid}`;
  const docs = {
    [`users/${uid}`]: { gymId: uid, clientId: null },
    [`users/${uid}-client`]: { gymId: uid, clientId: 'amy' },
    [`modules/${uid}`]: {
      assistantOn: true, assistantCreditCents: 0, assistantPaidUntil: Timestamp.fromMillis(Date.now() + DAY),
    },
    [gym]: { name: `Gym of ${uid}` },
    [`${gym}/exercises/squat`]: { id: 'squat', name: 'Goblet squat', move: 'squat', note: '', videoPath: '', timed: false },
    [`${gym}/exercises/plank`]: { id: 'plank', name: 'Plank', move: 'plank', note: '', videoPath: 'v', timed: true },
    [`${gym}/plans/base`]: {
      id: 'base', name: 'Base', stage: 'weeks2to4', days: [
        { name: 'Day A', items: [{ id: 'i1', exerciseId: 'squat', target }] },
        { name: 'Empty', items: [] },
        { name: 'Day B', items: [{ id: 'i2', exerciseId: 'plank', target: { sets: 2, reps: 30, kg: 0, rest: 45 } }] },
      ],
    },
    [`${gym}/clients/amy`]: {
      id: 'amy', name: 'Amy', goal: 'Get fit', injuries: 'Left knee', startDate: `${daysAgo(10)}T00:00:00.000`,
      planId: 'base', inviteCode: 'SECRETCD', paidUntil: Date.now() - 5 * DAY,
      overrides: { i1: { ...target, kg: 12.5 } }, unlocked: ['squat'], trainingDays: [1, 3],
    },
    [`${gym}/workouts/w1`]: {
      id: 'w1', clientId: 'amy', planId: 'base', dayIndex: 0, dayName: 'Day A',
      startedAt: new Date(Date.now() - 2 * DAY).toISOString(),
      items: [{ id: 'i1', exerciseId: 'squat', name: 'Goblet squat', timed: false, target, done: 3 }],
      current: 0, restUntil: null, finishedAt: new Date(Date.now() - 2 * DAY).toISOString(),
    },
  };
  await Promise.all(Object.entries(docs).map(([path, data]) => db.doc(path).set(data)));
  await Promise.all([uid, `${uid}-client`].map((u) => auth.createUser({ uid: u, email: `${u}@example.com`, password: PASSWORD })));
}

const pkce = () => {
  const verifier = randomBytes(32).toString('base64url');
  return { verifier, challenge: createHash('sha256').update(verifier).digest('base64url') };
};
const requestOf = (challenge, more = {}) => ({
  response_type: 'code', client_id: 'client_x', redirect_uri: CLAUDE, state: 's t&te',
  code_challenge: challenge, code_challenge_method: 'S256', resource: `${SITE}/mcp`, ...more,
});

/** Tokens for an instructor's gym, through every step. */
async function connect(uid, canWrite = true) {
  const { verifier, challenge } = pkce();
  const answer = await post('/oauth/approve', { request: requestOf(challenge), canWrite }, await login(uid));
  assert.equal(answer.status, 200);
  const code = new URL((await answer.json()).to).searchParams.get('code');
  const tokens = await form('/oauth/token', {
    grant_type: 'authorization_code', code, client_id: 'client_x', redirect_uri: CLAUDE, code_verifier: verifier,
  });
  assert.equal(tokens.status, 200);
  return tokens.json();
}

async function clientWith(token) {
  const client = new Client({ name: 'test', version: '1' });
  await client.connect(new StreamableHTTPClientTransport(new URL(`${SITE}/mcp`), {
    requestInit: { headers: { Authorization: `Bearer ${token}` } },
  }));
  return {
    client,
    async call(name, args = {}) {
      const { content, isError } = await client.callTool({ name, arguments: args });
      if (isError) throw new Error(content[0].text);
      return JSON.parse(content[0].text);
    },
  };
}
const openGym = async (uid, canWrite) => clientWith((await connect(uid, canWrite)).access_token);
const saved = async (path) => (await db.doc(`gyms/coach/${path}`).get()).data();

before(async () => {
  // The first call starts the function.
  await fetch(`${SITE}/.well-known/oauth-authorization-server`);
});

beforeEach(async () => {
  await fetch(
    `http://${process.env.FIRESTORE_EMULATOR_HOST}/emulator/v1/projects/${PROJECT}/databases/(default)/documents`,
    { method: 'DELETE' },
  );
  const { users } = await auth.listUsers();
  if (users.length > 0) await auth.deleteUsers(users.map((u) => u.uid));
  await Promise.all([addGym('coach'), addGym('rival')]);
});

test('an agent finds its own way in, as Claude does', async () => {
  let asked;
  let verifier;
  let client;
  let tokens;
  const provider = {
    redirectUrl: CLAUDE,
    clientMetadata: { client_name: 'Claude', redirect_uris: [CLAUDE], token_endpoint_auth_method: 'none' },
    state: () => 'abc',
    clientInformation: () => client,
    saveClientInformation: (c) => { client = c; },
    tokens: () => tokens,
    saveTokens: (t) => { tokens = t; },
    redirectToAuthorization: (url) => { asked = url; },
    saveCodeVerifier: (v) => { verifier = v; },
    codeVerifier: () => verifier,
  };
  const transport = () => new StreamableHTTPClientTransport(new URL(`${SITE}/mcp`), { authProvider: provider });
  const first = transport();
  await assert.rejects(new Client({ name: 'test', version: '1' }).connect(first), /Unauthorized/);
  assert.equal(asked.origin + asked.pathname, `${SITE}/connect`);
  assert.equal((await fetch(asked)).status, 200);

  const request = Object.fromEntries(asked.searchParams);
  const shown = await (await post('/oauth/request', { request })).json();
  assert.equal(shown.agent, 'Claude');
  assert.equal(shown.host, 'claude.ai');
  assert.equal(new URL(shown.no).searchParams.get('error'), 'access_denied');

  const { to } = await (await post('/oauth/approve', { request, canWrite: true }, await login('coach'))).json();
  const back = new URL(to);
  assert.equal(back.origin + back.pathname, CLAUDE);
  assert.equal(back.searchParams.get('state'), 'abc');
  assert.equal(back.searchParams.get('iss'), SITE);
  await first.finishAuth(back.searchParams.get('code'));

  const agent = new Client({ name: 'test', version: '1' });
  await agent.connect(transport());
  assert.match(agent.getInstructions(), /Injuries are private/);
  assert.equal((await agent.listTools()).tools.length, 13);
  const { content } = await agent.callTool({ name: 'gym_overview', arguments: {} });
  assert.equal(JSON.parse(content[0].text).gym, 'Gym of coach');
});

test('only the instructor, freshly logged in, can let an agent in', async () => {
  const request = requestOf(pkce().challenge);
  assert.equal((await post('/oauth/approve', { request })).status, 401);
  assert.equal((await post('/oauth/approve', { request }, 'nonsense')).status, 401);
  assert.equal((await post('/oauth/approve', { request }, await login('coach-client'))).status, 403);
});

test('a request that leads anywhere else is refused', async () => {
  const { challenge } = pkce();
  for (const wrong of [
    { redirect_uri: 'https://evil.example/api/mcp/auth_callback' },
    { redirect_uri: 'https://claude.ai.evil.example/api/mcp/auth_callback' },
    { redirect_uri: `${CLAUDE}?x=1` },
    { redirect_uri: 'http://localhost@evil.example/' },
    { redirect_uri: 'javascript:alert(1)' },
    { redirect_uri: undefined },
    { code_challenge_method: 'plain' },
    { code_challenge: undefined },
    { resource: 'https://other.example/mcp' },
  ]) {
    const request = requestOf(challenge, wrong);
    assert.equal((await post('/oauth/approve', { request }, await login('coach'))).status, 400, JSON.stringify(wrong));
  }
  assert.equal((await post('/oauth/register', { redirect_uris: ['https://evil.example/'] })).status, 400);
  assert.equal(agentAt('http://localhost:3118/callback'), 'An app on this computer');
  assert.equal(agentAt('http://[::1]:3118/callback'), 'An app on this computer');
  assert.equal(agentAt('https://chatgpt.com/connector/oauth/abc_1'), 'ChatGPT');
});

test('without a good token there is only a pointer to the sign-in', async () => {
  for (const token of [undefined, 'x', `gca_${'a'.repeat(20)}_${'b'.repeat(43)}`]) {
    const answer = await post('/mcp', { jsonrpc: '2.0', id: 1, method: 'tools/list' }, token);
    assert.equal(answer.status, 401);
    assert.match(answer.headers.get('www-authenticate'), /resource_metadata="http:\/\/127\.0\.0\.1:5000\/\.well-known\/oauth-protected-resource\/mcp"/);
  }
  const { refresh_token: refresh } = await connect('coach');
  assert.equal((await post('/mcp', {}, refresh)).status, 401);
});

test('a code works once, and only for who asked', async () => {
  const connections = new Connections(db);
  const { verifier, challenge } = pkce();
  const terms = { agent: 'Claude', canWrite: false, clientId: 'c', redirectUri: CLAUDE, challenge };
  const right = { clientId: 'c', redirectUri: CLAUDE, verifier };
  for (const wrong of [{ clientId: 'd' }, { redirectUri: 'x' }, { verifier: 'x' }]) {
    const code = await connections.approve('coach', terms);
    assert.equal(await connections.redeem({ code, ...right, ...wrong }), null);
    assert.equal(await connections.redeem({ code, ...right }), null, 'a wrong try uses it up');
  }
  const code = await connections.approve('coach', terms);
  assert.ok(await connections.redeem({ code, ...right }));
  assert.equal(await connections.redeem({ code, ...right }), null);
  const late = await connections.approve('coach', terms);
  const later = new Connections(db, () => new Date(Date.now() + 3 * 60000));
  assert.equal(await later.redeem({ code: late, ...right }), null);
});

test('tokens run out, are renewed, and stop when an old one comes back', async () => {
  let now = Date.now();
  const connections = new Connections(db, () => new Date(now));
  const { verifier, challenge } = pkce();
  const start = async () => connections.redeem({
    code: await connections.approve('coach', { agent: 'Claude', canWrite: true, clientId: 'c', redirectUri: CLAUDE, challenge }),
    clientId: 'c', redirectUri: CLAUDE, verifier,
  });
  const renew = (token, clientId = 'c', ok = true) => connections.refresh({ token, clientId }, async () => ok);

  const first = await start();
  assert.equal((await connections.find(first.access)).gymId, 'coach');
  now += 61 * 60000;
  assert.equal(await connections.find(first.access), null);
  assert.equal(await renew(first.refresh, 'other'), null);
  const second = await renew(first.refresh);
  assert.ok(await connections.find(second.access));
  // The answer got lost, so the agent asks again.
  const again = await renew(first.refresh);
  assert.ok(await connections.find(again.access));
  now += (RETRY_MINUTES + 1) * 60000;
  assert.equal(await renew(first.refresh), null);
  assert.equal(await connections.find(again.access), null);

  const idle = await start();
  now += (REFRESH_DAYS + 1) * DAY;
  assert.equal(await renew(idle.refresh), null);
  const gone = await start();
  assert.equal(await renew(gone.refresh, 'c', false), null);
  assert.equal(await connections.find(gone.access), null);
});

test('a new password ends the connection at the next renewal', async () => {
  const { refresh_token: token } = await connect('coach');
  const fields = { grant_type: 'refresh_token', client_id: 'client_x' };
  const renewed = await form('/oauth/token', { ...fields, refresh_token: token });
  assert.equal(renewed.status, 200);
  // Firebase counts in whole seconds.
  await new Promise((done) => { setTimeout(done, 1100); });
  await auth.updateUser('coach', { password: 'another password' });
  const refused = await form('/oauth/token', { ...fields, refresh_token: (await renewed.json()).refresh_token });
  assert.equal(refused.status, 400);
  assert.equal((await refused.json()).error, 'invalid_grant');
});

test('an instructor sees and ends only their own connections', async () => {
  const { access_token: token } = await connect('coach', false);
  const [mine, theirs] = await Promise.all([login('coach'), login('rival')]);
  const list = async (who) => (await (await fetch(`${SITE}/oauth/connections`, { headers: { Authorization: `Bearer ${who}` } })).json()).connections;
  const [connection] = await list(mine);
  assert.equal(connection.agent, 'Claude');
  assert.equal(connection.canWrite, false);
  assert.deepEqual(await list(theirs), []);
  assert.equal((await post('/oauth/disconnect', { id: connection.id }, theirs)).status, 404);
  assert.equal((await post('/oauth/disconnect', { id: connection.id }, mine)).status, 200);
  assert.equal((await post('/mcp', {}, token)).status, 401);
});

test('a connection that can only read has no tools that change things', async () => {
  const { client, call } = await openGym('coach', false);
  const { tools } = await client.listTools();
  assert.equal(tools.length, 6);
  assert.ok(tools.every((t) => t.annotations.readOnlyHint));
  await assert.rejects(call('save_client', { client_id: 'amy', name: 'X' }), /not found/);
  assert.equal((await saved('clients/amy')).name, 'Amy');
});

test('a locked gym is closed here too', async () => {
  const { call } = await openGym('coach');
  await db.doc('billing/coach').set({ paidUntil: Timestamp.fromMillis(1), locksAt: Timestamp.fromMillis(2) });
  await assert.rejects(call('list_clients'), /locked/);
  await assert.rejects(call('save_client', { name: 'New' }), /locked/);
});

test('only a gym that paid for the assistant and switched it on can use it', async () => {
  const modules = db.doc('modules/coach');
  const { call } = await openGym('coach');
  const connecting = async () => {
    const answer = await post('/oauth/approve', { request: requestOf(pkce().challenge), canWrite: true }, await login('coach'));
    return [answer.status, (await answer.json()).problem];
  };
  const closed = async (why) => {
    await assert.rejects(call('list_clients'), why);
    await assert.rejects(call('save_client', { name: 'New' }), why);
    const [status, problem] = await connecting();
    assert.equal(status, 403);
    assert.match(problem, why);
  };
  await modules.update({ assistantOn: false });
  await closed(/switched off/);
  await modules.update({ assistantOn: true, assistantPaidUntil: Timestamp.fromMillis(Date.now() - 1000) });
  await closed(/isn't paid for/);
  // Part of a month doesn't open it.
  await modules.set({ assistantOn: false, assistantPaidUntil: null, assistantCreditCents: 100 });
  await closed(/isn't paid for/);
  await modules.delete();
  await closed(/isn't paid for/);
  // The connection is kept, so paying opens it again.
  await modules.set({ assistantOn: true, assistantPaidUntil: Timestamp.fromMillis(Date.now() + DAY) });
  assert.equal((await call('list_clients')).clients.length, 1);
  assert.equal((await connecting())[0], 200);
  assert.equal((await db.collection('gyms/coach/clients').get()).size, 1);
});

test('reading shows what the app shows', async () => {
  const { call } = await openGym('coach');
  const overview = await call('gym_overview');
  assert.equal(overview.today, today());
  assert.deepEqual(overview.last_30_days, { workouts: 1, clients_who_trained: 1, sets: 3 });
  assert.deepEqual(overview.needs_attention.payment_overdue, [{ id: 'amy', name: 'Amy' }]);
  assert.deepEqual(overview.needs_attention.plan_for_another_stage, []);

  const { clients: [amy] } = await call('list_clients', { search: 'am' });
  assert.equal(amy.time_in, 'Week 2');
  // The empty day is skipped, as in the app.
  assert.equal(amy.next_workout, 'Day B');
  assert.equal(amy.last_workout, daysAgo(2));
  assert.deepEqual(amy.training_days, ['Mon', 'Wed']);

  const one = await call('get_client', { client_id: 'amy' });
  assert.doesNotMatch(JSON.stringify(one), /SECRETCD/);
  const item = one.plan.days[0].items[0];
  assert.equal(item.kg, 12.5);
  assert.equal(item.plan_says.kg, 20);
  assert.equal(one.plan.days[2].items[0].seconds, 30);
  assert.equal(one.recent_workouts[0].exercises[0].sets_done, 3);

  assert.equal((await call('client_workouts', { client_id: 'amy', days: 1 })).workouts.length, 0);
  assert.equal((await call('client_workouts', { client_id: 'amy' })).workouts.length, 1);
  assert.deepEqual((await call('list_plans')).plans[0].clients, [{ id: 'amy', name: 'Amy' }]);
  await assert.rejects(call('get_client', { client_id: 'nobody' }), /no client/);
  await assert.rejects(call('get_client', { client_id: '../../rival' }), /Invalid/i);
});

test('clients are saved the way the app reads them', async () => {
  const { call } = await openGym('coach');
  const { client_id: id } = await call('save_client', { name: ' Ben ', training_days: ['Sun', 'Tue'], start_date: '2026-12-01' });
  assert.deepEqual(await saved(`clients/${id}`), {
    id, name: 'Ben', goal: '', injuries: '', startDate: '2026-12-01T00:00:00.000', planId: null,
    inviteCode: null, paidUntil: null, overrides: {}, unlocked: [], trainingDays: [2, 7],
  });
  await call('save_client', { client_id: 'amy', goal: 'Run' });
  const amy = await saved('clients/amy');
  assert.equal(amy.goal, 'Run');
  assert.equal(amy.injuries, 'Left knee');
  assert.equal(amy.inviteCode, 'SECRETCD');
  await assert.rejects(call('save_client', { goal: 'x' }), /needs a name/);
  await assert.rejects(call('save_client', { client_id: 'amy', start_date: '2026-02-31' }), /Invalid/i);
  await assert.rejects(call('save_client', { client_id: 'amy', paidUntil: 5 }), /Unrecognized/i);
});

test('one client can have their own numbers, until the plan changes', async () => {
  const { call } = await openGym('coach');
  await call('set_client_target', { client_id: 'amy', item_id: 'i1', reps: 6 });
  assert.deepEqual((await saved('clients/amy')).overrides, { i1: { sets: 3, reps: 6, kg: 12.5, rest: 60 } });
  await assert.rejects(call('set_client_target', { client_id: 'amy', item_id: 'i1' }), /Give the numbers/);
  await assert.rejects(call('set_client_target', { client_id: 'amy', item_id: 'i9', reps: 6 }), /isn't in/);
  await call('set_client_target', { client_id: 'amy', item_id: 'i1', reset: true });
  assert.deepEqual((await saved('clients/amy')).overrides, {});

  await call('set_client_target', { client_id: 'amy', item_id: 'i2', reps: 40 });
  assert.equal((await call('assign_plan', { client_id: 'amy', plan_id: 'base' })).already, true);
  assert.ok((await saved('clients/amy')).overrides.i2);
  await call('assign_plan', { client_id: 'amy', plan_id: null });
  const amy = await saved('clients/amy');
  assert.equal(amy.planId, null);
  assert.deepEqual(amy.overrides, {});
  await call('assign_plan', { client_id: 'amy', plan_id: 'base' });
  assert.deepEqual((await saved('clients/amy')).unlocked.sort(), ['plank', 'squat']);
});

test('payments add a month from today, or from the last paid day', async () => {
  const { call } = await openGym('coach');
  const first = await call('record_client_payment', { client_id: 'amy' });
  assert.equal(first.paid_through, monthAfter(today()));
  const second = await call('record_client_payment', { client_id: 'amy' });
  assert.equal(second.paid_through, monthAfter(first.paid_through));
  await call('record_client_payment', { client_id: 'amy', paid_through: '2027-01-31' });
  // The end of the day in Kenya.
  assert.equal((await saved('clients/amy')).paidUntil, Date.parse('2027-02-01T00:00:00+03:00'));
});

test('plans keep the ids that clients\' numbers hang on', async () => {
  const { call } = await openGym('coach');
  const days = [{ name: 'Day A', items: [{ item_id: 'i1', exercise_id: 'squat', sets: 5 }, { exercise_id: 'plank', reps: 20 }] }];
  assert.equal((await call('save_plan', { plan_id: 'base', days })).clients_on_it, 1);
  const { name, stage, days: [{ items }] } = await saved('plans/base');
  assert.deepEqual([name, stage], ['Base', 'weeks2to4']);
  assert.deepEqual(items[0], { id: 'i1', exerciseId: 'squat', target: { ...target, sets: 5 } });
  assert.deepEqual(items[1].target, { sets: 3, reps: 20, kg: 0, rest: 60 });
  assert.deepEqual((await saved('clients/amy')).unlocked.sort(), ['plank', 'squat']);

  const wrong = (items) => call('save_plan', { plan_id: 'base', days: [{ name: 'A', items }] });
  await assert.rejects(wrong([{ exercise_id: 'nope' }]), /no exercise/);
  await assert.rejects(wrong([{ item_id: 'i9', exercise_id: 'squat' }]), /no item/);
  await assert.rejects(wrong([{ item_id: 'i1', exercise_id: 'plank' }]), /another exercise/);
  await assert.rejects(wrong([{ item_id: 'i1', exercise_id: 'squat' }, { item_id: 'i1', exercise_id: 'squat' }]), /twice/);
  await assert.rejects(call('save_plan', { name: 'New' }), /needs a name, a stage and days/);
  const { plan_id: id } = await call('save_plan', { name: 'New', stage: 'week1', days: [{ name: 'A', items: [{ exercise_id: 'squat' }] }] });
  assert.equal((await saved(`plans/${id}`)).id, id);
});

test('exercises and food are saved whole', async () => {
  const { call } = await openGym('coach');
  await assert.rejects(call('save_exercise', { name: 'goblet SQUAT' }), /already an exercise called Goblet squat/);
  const { exercise_id: id } = await call('save_exercise', { name: 'Side plank', counted_in: 'seconds' });
  assert.deepEqual(await saved(`exercises/${id}`), { id, name: 'Side plank', move: null, note: '', videoPath: '', timed: true });
  await call('save_exercise', { exercise_id: 'plank', note: 'Breathe.' });
  assert.equal((await saved('exercises/plank')).videoPath, 'v');

  await call('set_food_plan', { client_id: 'amy', daily_calories: 1900, meals: [{ time: 'lunch', food: 'Githeri', days: ['Mon'] }] });
  await call('set_food_plan', { client_id: 'amy', advice: 'Drink water.' });
  const { meals: [meal], ...food } = await saved('foodPlans/amy');
  assert.deepEqual(food, { id: 'amy', calories: 1900, advice: 'Drink water.' });
  assert.deepEqual(meal, { id: meal.id, time: 'lunch', food: 'Githeri', calories: 0, days: [1] });
  assert.equal((await call('get_client', { client_id: 'amy' })).food_plan.meals[0].calories, null);
});

test('no change ever reaches another gym', async () => {
  await db.doc('gyms/rival/clients/zoe').set({ id: 'zoe', name: 'Zoe' });
  const { call } = await openGym('coach');
  await assert.rejects(call('get_client', { client_id: 'zoe' }), /no client/);
  await assert.rejects(call('save_client', { client_id: 'zoe', name: 'X' }), /no client/);
  await assert.rejects(call('record_client_payment', { client_id: 'zoe' }), /no client/);
  await call('save_client', { client_id: 'amy', name: 'Changed' });
  assert.equal((await db.doc('gyms/rival/clients/amy').get()).data().name, 'Amy');
});

test('months and stages count as in the app', () => {
  assert.equal(monthAfter('2026-01-31'), '2026-02-28');
  assert.equal(monthAfter('2026-12-15'), '2027-01-15');
  assert.equal(stageOn('2026-12-01', '2026-12-07'), 'week1');
  assert.equal(stageOn('2026-12-01', '2026-12-08'), 'weeks2to4');
  assert.equal(stageOn('2026-01-31', '2026-02-28'), 'month2');
  assert.equal(stageOn('2026-01-31', '2026-03-31'), 'month3');
});
