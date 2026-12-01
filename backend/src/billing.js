import { createSign } from 'node:crypto';

const b64url = (value) => Buffer.from(value).toString('base64url');

async function googleAccessToken(serviceAccount, fetchFn) {
  const now = Math.floor(Date.now() / 1000);
  const header = b64url(JSON.stringify({ alg: 'RS256', typ: 'JWT' }));
  const claim = b64url(JSON.stringify({ iss: serviceAccount.client_email, scope: 'https://www.googleapis.com/auth/androidpublisher', aud: serviceAccount.token_uri || 'https://oauth2.googleapis.com/token', iat: now, exp: now + 3600 }));
  const unsigned = `${header}.${claim}`;
  const signer = createSign('RSA-SHA256'); signer.update(unsigned);
  const assertion = `${unsigned}.${signer.sign(serviceAccount.private_key, 'base64url')}`;
  const response = await fetchFn(serviceAccount.token_uri || 'https://oauth2.googleapis.com/token', {
    method: 'POST', headers: { 'content-type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({ grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion }),
  });
  if (!response.ok) throw new Error('google_auth_failed');
  return (await response.json()).access_token;
}

export async function verifyGoogleSubscription(cfg, productId, purchaseToken, fetchFn = fetch) {
  if (!cfg.googlePlayServiceAccount || !cfg.androidPackageName) throw Object.assign(new Error('billing_not_configured'), { status: 503 });
  let serviceAccount;
  try { serviceAccount = JSON.parse(cfg.googlePlayServiceAccount); } catch { throw Object.assign(new Error('billing_not_configured'), { status: 503 }); }
  const accessToken = await googleAccessToken(serviceAccount, fetchFn);
  const url = `https://androidpublisher.googleapis.com/androidpublisher/v3/applications/${encodeURIComponent(cfg.androidPackageName)}/purchases/subscriptionsv2/tokens/${encodeURIComponent(purchaseToken)}`;
  const response = await fetchFn(url, { headers: { authorization: `Bearer ${accessToken}` } });
  if (!response.ok) throw Object.assign(new Error('purchase_not_verified'), { status: 400 });
  const data = await response.json();
  const line = (data.lineItems || []).find((item) => item.productId === productId);
  if (!line) throw Object.assign(new Error('product_mismatch'), { status: 400 });
  const expiry = line.expiryTime ? Date.parse(line.expiryTime) : null;
  const active = ['SUBSCRIPTION_STATE_ACTIVE','SUBSCRIPTION_STATE_IN_GRACE_PERIOD'].includes(data.subscriptionState) && expiry && expiry > Date.now();
  if (!active) throw Object.assign(new Error('subscription_not_active'), { status: 400 });
  if (data.acknowledgementState === 'ACKNOWLEDGEMENT_STATE_PENDING') {
    const ackUrl = `https://androidpublisher.googleapis.com/androidpublisher/v3/applications/${encodeURIComponent(cfg.androidPackageName)}/purchases/subscriptions/${encodeURIComponent(productId)}/tokens/${encodeURIComponent(purchaseToken)}:acknowledge`;
    const ack = await fetchFn(ackUrl, { method: 'POST', headers: { authorization: `Bearer ${accessToken}`, 'content-type': 'application/json' }, body: '{}' });
    if (!ack.ok) throw Object.assign(new Error('purchase_acknowledgement_failed'), { status: 503 });
  }
  return { status: data.subscriptionState === 'SUBSCRIPTION_STATE_IN_GRACE_PERIOD' ? 'grace_period' : 'active', expiresAt: new Date(expiry).toISOString(), autoRenewing: Boolean(line.autoRenewingPlan?.autoRenewEnabled), startedAt: data.startTime || new Date().toISOString() };
}
