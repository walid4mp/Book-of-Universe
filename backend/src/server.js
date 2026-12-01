import http from 'node:http';
import { timingSafeEqual } from 'node:crypto';
import { loadConfig } from './config.js';
import { authenticate } from './auth.js';
import { runAi, TASKS, MAX_CHARS } from './ai.js';
import { sendPush } from './fcm.js';
import { runAssistant } from './knowledge.js';
import { verifyGoogleSubscription } from './billing.js';

const sbHeaders = (cfg) => ({ apikey: cfg.serviceKey, Authorization: `Bearer ${cfg.serviceKey}`, 'Content-Type': 'application/json' });
const safeEq = (a, b) => { const x = Buffer.from(a), y = Buffer.from(b); return x.length === y.length && timingSafeEqual(x, y); };

export function createApp(cfg, fetchFn = fetch) {
  const hits = new Map(); // تحديد معدل بسيط: 20 طلب AI في الدقيقة لكل مستخدم
  const limited = (id) => {
    const now = Date.now(); const arr = (hits.get(id) || []).filter((t) => now - t < 60000);
    arr.push(now); hits.set(id, arr); return arr.length > 20;
  };
  const consumeQuota = async (userId) => {
    const r = await fetchFn(`${cfg.supabaseUrl}/rest/v1/rpc/consume_ai_quota`, { method: 'POST', headers: sbHeaders(cfg), body: JSON.stringify({ p_user_id: userId }) });
    if (!r.ok) throw Object.assign(new Error('quota_service_unavailable'), { status: 503 });
    const rows = await r.json(); return Array.isArray(rows) ? rows[0] : rows;
  };
  const send = (res, code, obj) => {
    res.writeHead(code, { 'Content-Type': 'application/json; charset=utf-8', 'Access-Control-Allow-Origin': cfg.allowedOrigin,
      'Access-Control-Allow-Headers': 'authorization,content-type' });
    res.end(JSON.stringify(obj));
  };
  const readJson = (req) => new Promise((ok, bad) => {
    let s = ''; req.on('data', (c) => { s += c; if (s.length > 200000) { bad(Object.assign(new Error('too_large'), { status: 413 })); req.destroy(); } });
    req.on('end', () => { try { ok(s ? JSON.parse(s) : {}); } catch { bad(Object.assign(new Error('bad_json'), { status: 400 })); } });
  });

  return http.createServer(async (req, res) => {
    try {
      if (req.method === 'OPTIONS') return send(res, 204, {});
      const path = new URL(req.url, 'http://x').pathname;

      if (req.method === 'GET' && path === '/health') return send(res, 200, { ok: true });

      // Public monetization catalog: only active plan definitions and ad policy are returned.
      if (req.method === 'GET' && path === '/monetization/config') {
        const [plansRes, settingsRes] = await Promise.all([
          fetchFn(`${cfg.supabaseUrl}/rest/v1/subscription_plans?select=id,name_ar,description_ar,price_label,billing_period,google_play_product_id,features,ai_monthly_limit,removes_ads,is_active&is_active=eq.true&order=sort_order.asc`, { headers: sbHeaders(cfg) }),
          fetchFn(`${cfg.supabaseUrl}/rest/v1/monetization_settings?select=ads_enabled,banner_ads_enabled,interstitial_ads_enabled,interstitial_frequency,rewarded_ads_enabled,free_ai_daily_limit&id=eq.true`, { headers: sbHeaders(cfg) }),
        ]);
        if (!plansRes.ok || !settingsRes.ok) return send(res, 503, { error: 'monetization_unavailable' });
        return send(res, 200, { plans: await plansRes.json(), settings: (await settingsRes.json())[0] || {} });
      }

      // Authenticated entitlement snapshot; subscription status is read from server-side records.
      if (req.method === 'GET' && path === '/billing/me') {
        const user = await authenticate(req, cfg, fetchFn);
        if (!user) return send(res, 401, { error: 'unauthorized' });
        const subRes = await fetchFn(`${cfg.supabaseUrl}/rest/v1/user_subscriptions?select=plan_id,status,expires_at,auto_renewing,provider&user_id=eq.${encodeURIComponent(user.id)}&status=in.(active,grace_period)&order=expires_at.desc&limit=1`, { headers: sbHeaders(cfg) });
        if (!subRes.ok) return send(res, 503, { error: 'billing_unavailable' });
        const subscription = (await subRes.json())[0] || null;
        const planRes = subscription ? await fetchFn(`${cfg.supabaseUrl}/rest/v1/subscription_plans?select=id,name_ar,ai_monthly_limit,removes_ads&id=eq.${encodeURIComponent(subscription.plan_id)}`, { headers: sbHeaders(cfg) }) : null;
        const plan = planRes?.ok ? (await planRes.json())[0] || null : null;
        const valid = Boolean(subscription && (!subscription.expires_at || Date.parse(subscription.expires_at) > Date.now()));
        return send(res, 200, { isPremium: valid && Boolean(plan), removesAds: valid && Boolean(plan?.removes_ads), plan: valid ? plan : null, subscription: valid ? subscription : null });
      }

      // Verify a Google Play purchase on the server before granting premium access.
      if (req.method === 'POST' && path === '/billing/google-play/verify') {
        const user = await authenticate(req, cfg, fetchFn);
        if (!user) return send(res, 401, { error: 'unauthorized' });
        const { productId, purchaseToken } = await readJson(req);
        if (typeof productId !== 'string' || typeof purchaseToken !== 'string' || purchaseToken.length < 20 || purchaseToken.length > 5000) return send(res, 400, { error: 'invalid_purchase' });
        const planRes = await fetchFn(`${cfg.supabaseUrl}/rest/v1/subscription_plans?select=id,google_play_product_id&google_play_product_id=eq.${encodeURIComponent(productId)}&is_active=eq.true`, { headers: sbHeaders(cfg) });
        if (!planRes.ok) return send(res, 503, { error: 'plans_unavailable' });
        const plan = (await planRes.json())[0];
        if (!plan) return send(res, 400, { error: 'unknown_product' });
        const existingRes = await fetchFn(`${cfg.supabaseUrl}/rest/v1/user_subscriptions?select=user_id&purchase_token=eq.${encodeURIComponent(purchaseToken)}&limit=1`, { headers: sbHeaders(cfg) });
        if (!existingRes.ok) return send(res, 503, { error: 'billing_lookup_failed' });
        const existing = (await existingRes.json())[0];
        if (existing && existing.user_id !== user.id) return send(res, 409, { error: 'purchase_already_linked' });
        const verified = await verifyGoogleSubscription(cfg, productId, purchaseToken, fetchFn);
        const saved = await fetchFn(`${cfg.supabaseUrl}/rest/v1/user_subscriptions?on_conflict=purchase_token`, {
          method: 'POST', headers: { ...sbHeaders(cfg), Prefer: 'resolution=merge-duplicates,return=minimal' },
          body: JSON.stringify({ user_id: user.id, plan_id: plan.id, provider: 'google_play', product_id: productId, purchase_token: purchaseToken, status: verified.status, started_at: verified.startedAt, expires_at: verified.expiresAt, auto_renewing: verified.autoRenewing, last_verified_at: new Date().toISOString(), updated_at: new Date().toISOString() }),
        });
        if (!saved.ok) return send(res, 503, { error: 'subscription_save_failed' });
        return send(res, 200, { verified: true, planId: plan.id, expiresAt: verified.expiresAt });
      }

      if (req.method === 'GET' && path === '/admin/monetization/settings') {
        const user = await authenticate(req, cfg, fetchFn);
        if (!user) return send(res, 401, { error: 'unauthorized' });
        if (!user.roles.includes('admin')) return send(res, 403, { error: 'forbidden' });
        const r = await fetchFn(`${cfg.supabaseUrl}/rest/v1/monetization_settings?select=*&id=eq.true`, { headers: sbHeaders(cfg) });
        if (!r.ok) return send(res, 503, { error: 'settings_unavailable' });
        return send(res, 200, { settings: (await r.json())[0] || {} });
      }

      if (req.method === 'PATCH' && path === '/admin/monetization/settings') {
        const user = await authenticate(req, cfg, fetchFn);
        if (!user) return send(res, 401, { error: 'unauthorized' });
        if (!user.roles.includes('admin')) return send(res, 403, { error: 'forbidden' });
        const body = await readJson(req);
        const allowed = ['ads_enabled','banner_ads_enabled','interstitial_ads_enabled','interstitial_frequency','rewarded_ads_enabled','free_ai_daily_limit'];
        const patch = Object.fromEntries(Object.entries(body).filter(([key]) => allowed.includes(key)));
        if (!Object.keys(patch).length || Object.keys(patch).length !== Object.keys(body).length) return send(res, 400, { error: 'invalid_settings' });
        if (patch.interstitial_frequency !== undefined && (!Number.isInteger(patch.interstitial_frequency) || patch.interstitial_frequency < 3 || patch.interstitial_frequency > 100)) return send(res, 400, { error: 'invalid_frequency' });
        if (patch.free_ai_daily_limit !== undefined && (!Number.isInteger(patch.free_ai_daily_limit) || patch.free_ai_daily_limit < 0 || patch.free_ai_daily_limit > 1000)) return send(res, 400, { error: 'invalid_ai_limit' });
        const updated = await fetchFn(`${cfg.supabaseUrl}/rest/v1/monetization_settings?id=eq.true`, { method: 'PATCH', headers: { ...sbHeaders(cfg), Prefer: 'return=representation' }, body: JSON.stringify({ ...patch, updated_at: new Date().toISOString() }) });
        if (!updated.ok) return send(res, 503, { error: 'settings_update_failed' });
        return send(res, 200, { updated: true, settings: (await updated.json())[0] || patch });
      }

      // WHSTO AI: محادثة دعم ومعرفة تطبيقية متاحة لكل حساب نشط.
      // هذا المسار لا ينفذ إجراءات حساسة؛ يقدم إرشادات فقط.
      if (req.method === 'POST' && path === '/ai/assistant') {
        const user = await authenticate(req, cfg, fetchFn);
        if (!user) return send(res, 401, { error: 'unauthorized' });
        if (limited(user.id)) return send(res, 429, { error: 'rate_limited' });
        const { message, history = [] } = await readJson(req);
        if (typeof message !== 'string' || !message.trim()) return send(res, 400, { error: 'message_required' });
        if (message.length > 8000) return send(res, 413, { error: 'message_too_long', max: 8000 });
        if (!Array.isArray(history) || history.length > 8 || history.some((m) => !m || !['user','assistant'].includes(m.role) || typeof m.content !== 'string' || m.content.length > 2500)) {
          return send(res, 400, { error: 'invalid_history' });
        }
        const quota = await consumeQuota(user.id);
        if (!quota?.allowed) return send(res, 429, { error: 'ai_quota_exceeded', used: quota?.used, quota: quota?.quota, period: quota?.period });
        const role = user.roles.includes('admin') ? 'admin' : user.roles.includes('committee') ? 'committee' : user.roles.includes('writer') ? 'writer' : 'reader';
        const result = await runAssistant(cfg, { message: message.trim(), history, role }, fetchFn);
        return send(res, 200, { result, assistant: 'WHSTO AI', note: 'إرشادات فقط؛ لا ينفذ تغييرات حساسة على الحساب أو التطبيق.' });
      }

      // الذكاء الاصطناعي: للكاتب والجنة والمدير فقط
      if (req.method === 'POST' && path.startsWith('/ai/')) {
        const task = path.slice(4);
        if (!TASKS[task]) return send(res, 404, { error: 'unknown_task' });
        const user = await authenticate(req, cfg, fetchFn);
        if (!user) return send(res, 401, { error: 'unauthorized' });
        const writerTasks = ['proofread','style','summarize','characters','contradictions','plot','ideas','repetition','continue','outline','title','synopsis'];
        const reviewerTasks = ['proofread','style','summarize','characters','contradictions','plot','ideas','repetition','outline','synopsis'];
        const readerTasks = ['summarize','explain','translate','study_questions','reading_guide'];
        const allowed = user.roles.some((role) => role === 'admin' || (role === 'writer' && writerTasks.includes(task)) || (role === 'committee' && reviewerTasks.includes(task)) || (role === 'reader' && readerTasks.includes(task)));
        if (!allowed) return send(res, 403, { error: 'forbidden' });
        if (limited(user.id)) return send(res, 429, { error: 'rate_limited' });
        const { text, language } = await readJson(req);
        if (typeof text !== 'string' || !text.trim()) return send(res, 400, { error: 'text_required' });
        if (text.length > MAX_CHARS) return send(res, 413, { error: 'text_too_long', max: MAX_CHARS });
        const quota = await consumeQuota(user.id);
        if (!quota?.allowed) return send(res, 429, { error: 'ai_quota_exceeded', used: quota?.used, quota: quota?.quota, period: quota?.period });
        const result = await runAi(cfg, task, text, language, fetchFn);
        return send(res, 200, { task, result, note: 'اقتراحات فقط؛ لا يُطبَّق أي تغيير دون موافقة الكاتب' });
      }

      // Supabase Database Webhook على جدول notifications (INSERT) -> دفع FCM
      if (req.method === 'POST' && path === '/webhooks/notification') {
        if (!safeEq(req.headers['x-webhook-secret'] || '', cfg.webhookSecret)) return send(res, 401, { error: 'unauthorized' });
        const { record } = await readJson(req);
        if (!record?.title) return send(res, 400, { error: 'bad_record' });
        const payload = { title: record.title, body: record.body || '', data: { type: record.type, ...(record.data || {}) } };
        if (!record.user_id) {
          await sendPush(cfg, { topic: 'all' }, payload, fetchFn);
          return send(res, 200, { sent: 'topic' });
        }
        const pr = await fetchFn(`${cfg.supabaseUrl}/rest/v1/profiles?select=fcm_token&id=eq.${encodeURIComponent(record.user_id)}`, { headers: sbHeaders(cfg) });
        const token = pr.ok ? (await pr.json())[0]?.fcm_token : null;
        if (!token) return send(res, 200, { sent: false, reason: 'no_token' });
        try { await sendPush(cfg, { token }, payload, fetchFn); }
        catch (e) {
          if (e.staleToken) { // تنظيف الرمز المنتهي
            await fetchFn(`${cfg.supabaseUrl}/rest/v1/profiles?id=eq.${encodeURIComponent(record.user_id)}`, { method: 'PATCH', headers: sbHeaders(cfg), body: JSON.stringify({ fcm_token: null }) });
            return send(res, 200, { sent: false, reason: 'stale_token_removed' });
          }
          throw e;
        }
        return send(res, 200, { sent: true });
      }

      return send(res, 404, { error: 'not_found' });
    } catch (e) {
      return send(res, e.status || 500, { error: e.status ? e.message : 'internal_error' });
    }
  });
}

if (import.meta.url === `file://${process.argv[1]}`) {
  const cfg = loadConfig();
  if (cfg.missing.length) { console.error('Missing env vars:', cfg.missing.join(', ')); process.exit(1); }
  createApp(cfg).listen(cfg.port, () => console.log('listening on', cfg.port));
}
