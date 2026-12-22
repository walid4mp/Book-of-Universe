import { googleAccessToken } from './google.js';
import { fail } from './util.js';

const API = 'https://androidpublisher.googleapis.com/androidpublisher/v3/applications';
const STATES = {
  SUBSCRIPTION_STATE_ACTIVE: 'active', SUBSCRIPTION_STATE_IN_GRACE_PERIOD: 'grace_period',
  SUBSCRIPTION_STATE_CANCELED: 'canceled', // auto-renew off; still entitled until expiry
  SUBSCRIPTION_STATE_EXPIRED: 'expired', SUBSCRIPTION_STATE_PENDING: 'pending',
  SUBSCRIPTION_STATE_ON_HOLD: 'expired', SUBSCRIPTION_STATE_PAUSED: 'expired',
  SUBSCRIPTION_STATE_PENDING_PURCHASE_CANCELED: 'expired',
};

async function playClient(cfg, fetchFn) {
  if (!cfg.googlePlayServiceAccount) throw fail(503, 'billing_not_configured');
  let sa; try { sa = JSON.parse(cfg.googlePlayServiceAccount); } catch { throw fail(503, 'billing_not_configured'); }
  const token = await googleAccessToken(sa, 'https://www.googleapis.com/auth/androidpublisher', fetchFn);
  const base = `${API}/${encodeURIComponent(cfg.androidPackageName)}/purchases`;
  return (path, body) => fetchFn(`${base}/${path}`, { method: body ? 'POST' : 'GET',
    headers: { authorization: `Bearer ${token}`, 'content-type': 'application/json' }, body: body ? JSON.stringify(body) : undefined, signal: AbortSignal.timeout(20000) });
}

// Reads the authoritative state from Google Play. Never trusts anything the app claims.
export async function fetchPlaySubscription(cfg, purchaseToken, fetchFn = fetch) {
  const play = await playClient(cfg, fetchFn);
  const r = await play(`subscriptionsv2/tokens/${encodeURIComponent(purchaseToken)}`);
  if (r.status === 404 || r.status === 410 || r.status === 400) throw fail(400, 'purchase_not_verified');
  if (!r.ok) throw fail(503, 'billing_provider_unavailable');
  const d = await r.json(); const line = d.lineItems?.[0];
  if (!line) throw fail(400, 'purchase_not_verified');
  const expiry = line.expiryTime ? Date.parse(line.expiryTime) : 0;
  let status = STATES[d.subscriptionState] || 'expired';
  if (['active', 'grace_period', 'canceled'].includes(status) && expiry <= Date.now()) status = 'expired';
  const price = line.autoRenewingPlan?.recurringPrice;
  return {
    productId: line.productId, status, entitled: ['active', 'grace_period', 'canceled'].includes(status),
    expiresAt: expiry ? new Date(expiry).toISOString() : null, startedAt: d.startTime || new Date().toISOString(),
    autoRenewing: Boolean(line.autoRenewingPlan?.autoRenewEnabled), linkedToken: d.linkedPurchaseToken || null,
    accountId: d.externalAccountIdentifiers?.obfuscatedExternalAccountId || null,
    needsAck: d.acknowledgementState === 'ACKNOWLEDGEMENT_STATE_PENDING', isTest: Boolean(d.testPurchase),
    orderId: line.latestSuccessfulOrderId || d.latestOrderId || null, currency: price?.currencyCode || '',
    amountMicros: price ? Number(price.units || 0) * 1e6 + Math.round((price.nanos || 0) / 1000) : 0,
  };
}

// Verifies a token, stores the resulting entitlement and records the invoice. userId is null for store webhooks.
export async function syncPlayPurchase(cfg, db, { userId, productId, purchaseToken }, fetchFn) {
  const existing = (await db.admin.select('user_subscriptions', `select=id,user_id&purchase_token=eq.${encodeURIComponent(purchaseToken)}&limit=1`, 'billing_lookup_failed'))[0];
  if (existing && userId && existing.user_id !== userId) throw fail(409, 'purchase_already_linked');
  const owner = existing?.user_id || userId;
  const p = await fetchPlaySubscription(cfg, purchaseToken, fetchFn);
  if (productId && p.productId !== productId) throw fail(400, 'product_mismatch');
  if (p.accountId && owner && p.accountId !== owner) throw fail(409, 'purchase_already_linked');
  if (!owner) { // renewal/upgrade webhook that arrived before the app reported the purchase
    if (!p.accountId) return { ...p, saved: false };
  }
  const uid = owner || p.accountId;
  const plan = (await db.admin.select('subscription_plans', `select=id&google_play_product_id=eq.${encodeURIComponent(p.productId)}`, 'plans_unavailable'))[0];
  if (!plan) throw fail(400, 'unknown_product');
  if (!existing && !p.entitled) throw fail(p.status === 'pending' ? 409 : 400, p.status === 'pending' ? 'purchase_pending' : 'subscription_not_active');
  const now = new Date().toISOString();
  const saved = await db.admin.call('/rest/v1/user_subscriptions?on_conflict=purchase_token', { method: 'POST', prefer: 'resolution=merge-duplicates,return=representation', error: 'subscription_save_failed',
    body: { user_id: uid, plan_id: plan.id, provider: 'google_play', product_id: p.productId, purchase_token: purchaseToken, status: p.status,
      started_at: p.startedAt, expires_at: p.expiresAt, auto_renewing: p.autoRenewing, last_verified_at: now, updated_at: now } });
  if (p.linkedToken) { // plan change: the replaced purchase stops granting access
    await db.admin.call(`/rest/v1/user_subscriptions?purchase_token=eq.${encodeURIComponent(p.linkedToken)}`, { method: 'PATCH', prefer: 'return=minimal', body: { status: 'expired', auto_renewing: false, updated_at: now } });
  }
  if (p.orderId && p.entitled) {
    await db.admin.call('/rest/v1/subscription_payments?on_conflict=order_id', { method: 'POST', prefer: 'resolution=ignore-duplicates,return=minimal',
      body: { user_id: uid, subscription_id: saved?.[0]?.id, order_id: p.orderId, product_id: p.productId, amount_micros: p.amountMicros, currency: p.currency, is_test: p.isTest } });
  }
  // Acknowledge only after the entitlement is stored, otherwise a crash would charge without granting.
  if (p.needsAck && p.entitled) {
    const play = await playClient(cfg, fetchFn);
    const ack = await play(`subscriptions/${encodeURIComponent(p.productId)}/tokens/${encodeURIComponent(purchaseToken)}:acknowledge`, {});
    if (!ack.ok) throw fail(503, 'purchase_acknowledgement_failed');
  }
  return { ...p, planId: plan.id, saved: true };
}

export async function entitlement(cfg, db, userId, fetchFn) {
  const load = () => db.admin.select('user_subscriptions', `select=id,plan_id,status,expires_at,auto_renewing,provider,purchase_token,last_verified_at,plan:subscription_plans(id,name_ar,name_fr,name_en,ai_monthly_limit,removes_ads)&user_id=eq.${userId}&order=expires_at.desc.nullsfirst&limit=10`, 'billing_unavailable');
  const isValid = (s) => (['active', 'grace_period', 'canceled'].includes(s.status) && s.expires_at && Date.parse(s.expires_at) > Date.now())
    || (s.status === 'active' && s.provider === 'admin_grant' && !s.expires_at);
  let rows = await load(); let current = rows.find(isValid);
  // Renewals happen at Google: re-check a store subscription whose stored period just ended.
  const stale = !current && rows.find((s) => s.provider === 'google_play' && s.purchase_token && s.auto_renewing && s.expires_at
    && Date.parse(s.expires_at) > Date.now() - 60 * 864e5 && Date.now() - Date.parse(s.last_verified_at || 0) > 3600e3);
  if (stale && cfg.googlePlayServiceAccount) {
    try { await syncPlayPurchase(cfg, db, { userId, purchaseToken: stale.purchase_token }, fetchFn); rows = await load(); current = rows.find(isValid); } catch { /* keep stored state */ }
  }
  if (!current) return { isPremium: false, removesAds: false, plan: null, subscription: null };
  const { plan, purchase_token: _t, last_verified_at: _l, ...subscription } = current;
  return { isPremium: true, removesAds: Boolean(plan?.removes_ads), plan, subscription };
}
