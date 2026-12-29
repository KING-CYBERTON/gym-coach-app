// The web addresses behind the agent connection. `firebase.json` sends these
// paths of the website here.
//
// - `/mcp` is the MCP server itself.
// - `/.well-known/…` and `/oauth/register` and `/oauth/token` are for agents.
// - `/oauth/request`, `/oauth/approve`, `/oauth/connections` and
//   `/oauth/disconnect` are for our own page, `billing-site/connect.html`.
import { StreamableHTTPServerTransport } from '@modelcontextprotocol/sdk/server/streamableHttp.js';
import { Connections } from './connections.js';
import { Gym, Problem } from './gym.js';
import {
  agentAt, readRequest, register, resourceMetadata, returnTo, SCOPE, serverMetadata,
} from './oauth.js';
import { serverFor } from './tools.js';

/** The password must have been typed this recently. */
const FRESH_SECONDS = 10 * 60;

export function createApp({ db, auth, site, logger, now = () => new Date() }) {
  const connections = new Connections(db, now);

  const bearer = (req) => /^Bearer ([^\s]+)$/i.exec(req.get('authorization') ?? '')?.[1];

  /** The instructor on our own page, by their Firebase login. */
  async function instructor(req, res) {
    let login;
    try {
      login = await auth.verifyIdToken(bearer(req) ?? '', true);
    } catch {
      res.status(401).json({ problem: 'Log in again.' });
      return null;
    }
    if (now().getTime() / 1000 - login.auth_time > FRESH_SECONDS) {
      res.status(401).json({ problem: 'Log in again.' });
      return null;
    }
    const profile = (await db.doc(`users/${login.uid}`).get()).data();
    if (profile?.gymId !== login.uid) {
      res.status(403).json({ problem: 'Only instructors can connect an assistant. Use the login that runs the gym.' });
      return null;
    }
    return login.uid;
  }

  /** False once the login is gone, switched off, or has a new password. */
  async function stillAllowed(uid, since) {
    try {
      const user = await auth.getUser(uid);
      return !user.disabled
        && !(user.tokensValidAfterTime && new Date(user.tokensValidAfterTime) > since);
    } catch (e) {
      if (e.code === 'auth/user-not-found') return false;
      throw e;
    }
  }

  async function mcp(req, res) {
    const connection = await connections.find(bearer(req));
    if (!connection) {
      res.set('WWW-Authenticate', `Bearer resource_metadata="${site}/.well-known/oauth-protected-resource/mcp", scope="${SCOPE}"${bearer(req) ? ', error="invalid_token"' : ''}`)
        .status(401).json({ error: 'invalid_token', error_description: 'Connect to Gym Coach first' });
      return;
    }
    // Every request stands alone, so there is no stream to open or session to end.
    if (req.method !== 'POST') {
      res.set('Allow', 'POST').status(405).json({
        jsonrpc: '2.0', error: { code: -32000, message: 'Method not allowed' }, id: null,
      });
      return;
    }
    const server = serverFor(new Gym(db, connection.gymId, now), connection,
      (tool, e) => logger.error('A tool failed', { tool, problem: e.stack }));
    const transport = new StreamableHTTPServerTransport({
      sessionIdGenerator: undefined, enableJsonResponse: true,
    });
    res.on('close', () => { transport.close(); server.close(); });
    await server.connect(transport);
    await transport.handleRequest(req, res, req.body);
  }

  async function token(req, res) {
    const b = req.body ?? {};
    const text = (v) => (typeof v === 'string' ? v : '');
    let tokens;
    if (b.grant_type === 'authorization_code') {
      tokens = await connections.redeem({
        code: text(b.code), clientId: text(b.client_id),
        redirectUri: text(b.redirect_uri), verifier: text(b.code_verifier),
      });
    } else if (b.grant_type === 'refresh_token') {
      tokens = await connections.refresh(
        { token: text(b.refresh_token), clientId: text(b.client_id) }, stillAllowed,
      );
    } else {
      res.status(400).json({ error: 'unsupported_grant_type' });
      return;
    }
    if (!tokens) {
      res.status(400).json({ error: 'invalid_grant', error_description: 'That has expired. Connect again.' });
      return;
    }
    res.json({
      access_token: tokens.access, token_type: 'Bearer', expires_in: tokens.seconds,
      refresh_token: tokens.refresh, scope: SCOPE,
    });
  }

  async function approve(req, res) {
    const asked = readRequest(req.body?.request, site);
    if (asked.problem) {
      res.status(400).json(asked);
      return;
    }
    const gymId = await instructor(req, res);
    if (!gymId) return;
    try {
      await new Gym(db, gymId, now).checkOpen();
    } catch (e) {
      if (!(e instanceof Problem)) throw e;
      res.status(403).json({ problem: e.message });
      return;
    }
    const code = await connections.approve(gymId, {
      ...asked, agent: agentAt(asked.redirectUri), canWrite: req.body.canWrite === true,
    });
    logger.info('An instructor connected an agent', { gymId, agent: asked.agent });
    res.json({ to: returnTo(asked, { code }, site) });
  }

  const ROUTES = {
    'GET /.well-known/oauth-protected-resource': (_, res) => res.json(resourceMetadata(site)),
    'GET /.well-known/oauth-protected-resource/mcp': (_, res) => res.json(resourceMetadata(site)),
    'GET /.well-known/oauth-authorization-server': (_, res) => res.json(serverMetadata(site)),
    'POST /oauth/register': (req, res) => {
      const client = register(req.body);
      res.status(client.error ? 400 : 201).json(client);
    },
    'POST /oauth/token': token,
    'POST /oauth/request': (req, res) => {
      const asked = readRequest(req.body?.request, site);
      if (asked.problem) res.status(400).json(asked);
      else res.json({ agent: asked.agent, host: asked.host, no: returnTo(asked, { error: 'access_denied' }, site) });
    },
    'POST /oauth/approve': approve,
    'GET /oauth/connections': async (req, res) => {
      const gymId = await instructor(req, res);
      if (gymId) res.json({ address: `${site}/mcp`, connections: await connections.list(gymId) });
    },
    'POST /oauth/disconnect': async (req, res) => {
      const gymId = await instructor(req, res);
      if (!gymId) return;
      const removed = await connections.remove(gymId, req.body?.id);
      res.status(removed ? 200 : 404).json(removed ? {} : { problem: 'That connection is already gone.' });
    },
  };

  return async (req, res) => {
    // The website's cache must never keep an answer.
    res.set({ 'Cache-Control': 'no-store', 'X-Content-Type-Options': 'nosniff' });
    try {
      if (req.path === '/mcp') await mcp(req, res);
      else if (Object.hasOwn(ROUTES, `${req.method} ${req.path}`)) await ROUTES[`${req.method} ${req.path}`](req, res);
      else res.status(404).json({ error: 'not_found' });
    } catch (e) {
      logger.error('The agent connection failed', { path: req.path, problem: e.stack });
      if (!res.headersSent) res.status(500).json({ error: 'server_error', problem: "That didn't work. Try again." });
    }
  };
}
