import { createSign } from 'node:crypto';

const b64u = (v) => Buffer.from(v).toString('base64url');
const cache = new Map();

// OAuth token for a Google service account, cached per account + scope.
export async function googleAccessToken(sa, scope, fetchFn) {
  const key = `${sa.client_email}|${scope}`; const hit = cache.get(key);
  if (hit && Date.now() < hit.exp - 60000) return hit.token;
  const aud = 'https://oauth2.googleapis.com/token'; const now = Math.floor(Date.now() / 1000);
  const unsigned = `${b64u(JSON.stringify({ alg: 'RS256', typ: 'JWT' }))}.${b64u(JSON.stringify({ iss: sa.client_email, scope, aud, iat: now, exp: now + 3600 }))}`;
  const assertion = `${unsigned}.${createSign('RSA-SHA256').update(unsigned).sign(sa.private_key, 'base64url')}`;
  const r = await fetchFn(aud, {
    method: 'POST', headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({ grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion }), signal: AbortSignal.timeout(15000),
  });
  if (!r.ok) throw Object.assign(new Error('google_auth_failed'), { status: 503 });
  const j = await r.json();
  cache.set(key, { token: j.access_token, exp: Date.now() + (j.expires_in || 3600) * 1000 });
  return j.access_token;
}
