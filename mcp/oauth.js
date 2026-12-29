// How an agent gets into a gym: the OAuth steps that Claude, ChatGPT and other
// MCP clients follow. The instructor says yes on `billing-site/connect.html`,
// logged in with their app login.
import { randomBytes } from 'node:crypto';

export const SCOPE = 'gym';

const CLAUDE = ['https://claude.ai/api/mcp/auth_callback', 'https://claude.com/api/mcp/auth_callback'];
const CHATGPT = /^https:\/\/chatgpt\.com\/(connector_platform_oauth_redirect|connector\/oauth\/[A-Za-z0-9_-]+)$/;

/**
 * The agent behind a return address, or null when it isn't allowed. A code only
 * ever goes to these, so a stranger's link can't send one to themselves.
 */
export function agentAt(address) {
  if (typeof address !== 'string') return null;
  if (CLAUDE.includes(address)) return 'Claude';
  if (CHATGPT.test(address)) return 'ChatGPT';
  let url;
  try {
    url = new URL(address);
  } catch {
    return null;
  }
  // Claude Code and other programs listen on the person's own computer.
  const own = ['localhost', '127.0.0.1', '[::1]'].includes(url.hostname);
  return own && url.protocol === 'http:' && !url.username && !url.password && !url.hash
    ? 'An app on this computer' : null;
}

export const resourceMetadata = (site) => ({
  resource: `${site}/mcp`,
  authorization_servers: [site],
  scopes_supported: [SCOPE],
  bearer_methods_supported: ['header'],
  resource_name: 'Gym Coach',
});

export const serverMetadata = (site) => ({
  issuer: site,
  authorization_endpoint: `${site}/connect`,
  token_endpoint: `${site}/oauth/token`,
  registration_endpoint: `${site}/oauth/register`,
  response_types_supported: ['code'],
  grant_types_supported: ['authorization_code', 'refresh_token'],
  code_challenge_methods_supported: ['S256'],
  token_endpoint_auth_methods_supported: ['none'],
  scopes_supported: [SCOPE],
  authorization_response_iss_parameter_supported: true,
});

/**
 * Hands out a client id. Nothing is saved, because the one thing that matters
 * about a client, its return address, is checked against `agentAt` every time.
 */
export function register(body) {
  const uris = body?.redirect_uris;
  if (!Array.isArray(uris) || uris.length === 0) {
    return { error: 'invalid_client_metadata', error_description: 'redirect_uris is needed' };
  }
  if (!uris.every(agentAt)) {
    return { error: 'invalid_redirect_uri', error_description: "Gym Coach doesn't know this agent's address" };
  }
  return {
    client_id: `client_${randomBytes(16).toString('hex')}`,
    client_id_issued_at: Math.floor(Date.now() / 1000),
    ...(typeof body.client_name === 'string' ? { client_name: body.client_name.slice(0, 100) } : {}),
    redirect_uris: uris,
    grant_types: ['authorization_code', 'refresh_token'],
    response_types: ['code'],
    token_endpoint_auth_method: 'none',
  };
}

/** Checks what an agent put in the address of the sign-in page. */
export function readRequest(q, site) {
  const agent = agentAt(q?.redirect_uri);
  if (!agent) return { problem: "This link doesn't lead back to an assistant that Gym Coach knows, so nothing was connected." };
  const text = (v, max) => typeof v === 'string' && v.length > 0 && v.length <= max;
  if (q.response_type !== 'code' || q.code_challenge_method !== 'S256'
    || !text(q.client_id, 200) || !/^[A-Za-z0-9_-]{43}$/.test(q.code_challenge ?? '')
    || (q.state != null && typeof q.state !== 'string')) {
    return { problem: 'The assistant sent an incomplete request. Start again from its settings.' };
  }
  const resource = String(q.resource ?? '').replace(/\/$/, '');
  if (resource && resource !== `${site}/mcp` && resource !== site) {
    return { problem: 'The assistant asked for a different address than Gym Coach.' };
  }
  return {
    agent,
    host: new URL(q.redirect_uri).hostname,
    clientId: q.client_id,
    redirectUri: q.redirect_uri,
    challenge: q.code_challenge,
    state: q.state,
  };
}

/** The agent's return address, with the answer in it. */
export function returnTo({ redirectUri, state }, answer, site) {
  const url = new URL(redirectUri);
  for (const [name, value] of Object.entries({ ...answer, iss: site, state })) {
    if (value != null) url.searchParams.set(name, value);
  }
  return url.href;
}
