import { createSign } from 'node:crypto';

const b64u = (b) => Buffer.from(b).toString('base64url');
let cached = { token: '', exp: 0 };

async function accessToken(sa, fetchFn) {
  if (cached.token && Date.now() < cached.exp - 60000) return cached.token;
  const now = Math.floor(Date.now() / 1000);
  const head = b64u(JSON.stringify({ alg: 'RS256', typ: 'JWT' }));
  const claim = b64u(JSON.stringify({
    iss: sa.client_email, scope: 'https://www.googleapis.com/auth/firebase.messaging',
    aud: 'https://oauth2.googleapis.com/token', iat: now, exp: now + 3600 }));
  const sig = createSign('RSA-SHA256').update(`${head}.${claim}`).sign(sa.private_key, 'base64url');
  const r = await fetchFn('https://oauth2.googleapis.com/token', {
    method: 'POST', headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({ grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion: `${head}.${claim}.${sig}` }),
  });
  if (!r.ok) throw new Error('fcm_auth_failed');
  const j = await r.json();
  cached = { token: j.access_token, exp: Date.now() + j.expires_in * 1000 };
  return cached.token;
}

// target: { token } أو { topic }
export async function sendPush(cfg, target, { title, body, data = {} }, fetchFn = fetch) {
  if (!cfg.firebaseJson) throw Object.assign(new Error('fcm_not_configured'), { status: 503 });
  const sa = JSON.parse(cfg.firebaseJson);
  const at = await accessToken(sa, fetchFn);
  const str = Object.fromEntries(Object.entries(data).map(([k, v]) => [k, String(v)]));
  const message = { ...target, notification: { title, body }, data: str,
    android: { priority: 'HIGH' }, apns: { headers: { 'apns-priority': '10' } } };
  const r = await fetchFn(`https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`, {
    method: 'POST', headers: { Authorization: `Bearer ${at}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({ message }),
  });
  if (!r.ok) {
    const err = await r.text();
    const stale = /UNREGISTERED|INVALID_ARGUMENT/.test(err);
    throw Object.assign(new Error('fcm_send_failed'), { status: 502, staleToken: stale });
  }
  return true;
}
