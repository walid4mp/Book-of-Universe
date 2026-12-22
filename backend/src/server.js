import http from 'node:http';
import { pathToFileURL } from 'node:url';
import { loadConfig } from './config.js';
import { authenticate } from './auth.js';
import { runAi, TASKS, MAX_CHARS, BOOK_ACTIONS, buildBookPrompt, runQuiz, runRecommend } from './ai.js';
import { generate } from './providers.js';
import { deliverNotification } from './fcm.js';
import { runAssistant } from './knowledge.js';
import { entitlement, syncPlayPurchase } from './billing.js';
import { createDb } from './supabase.js';
import { createLimiter, fail, isUuid, readJson, safeEq } from './util.js';
import { bookPage, legalPage, LEGAL } from './pages.js';

const WRITER = ['proofread', 'style', 'summarize', 'characters', 'contradictions', 'plot', 'ideas', 'repetition', 'continue', 'outline', 'title', 'synopsis'];
const REVIEWER = ['proofread', 'style', 'summarize', 'characters', 'contradictions', 'plot', 'ideas', 'repetition', 'outline', 'synopsis'];
const READER = ['summarize', 'explain', 'translate', 'study_questions', 'reading_guide'];
const BY_ROLE = { admin: Object.keys(TASKS), writer: WRITER, committee: REVIEWER, reader: READER };
const LANGS = ['ar', 'fr', 'en'];
const MAX_PASSAGE = 24000;

const SETTINGS = {
  ads_enabled: 'bool', banner_ads_enabled: 'bool', interstitial_ads_enabled: 'bool', rewarded_ads_enabled: 'bool',
  interstitial_frequency: [3, 100, 'invalid_frequency'], free_ai_daily_limit: [0, 1000, 'invalid_ai_limit'],
};

export function createApp(cfg, fetchFn = fetch) {
  const db = createDb(cfg, fetchFn);
  const aiLimited = createLimiter(20); const ipLimited = createLimiter(cfg.ipLimitPerMinute);

  const send = (res, code, obj, headers = {}) => {
    res.writeHead(code, { 'Content-Type': 'application/json; charset=utf-8', 'Access-Control-Allow-Origin': cfg.allowedOrigin,
      'Access-Control-Allow-Headers': 'authorization,content-type', 'Access-Control-Allow-Methods': 'GET,POST,PATCH,DELETE,OPTIONS',
      'X-Content-Type-Options': 'nosniff', 'Cache-Control': 'no-store', ...headers });
    res.end(code === 204 ? undefined : JSON.stringify(obj));
  };
  const html = (res, code, body) => {
    res.writeHead(code, { 'Content-Type': 'text/html; charset=utf-8', 'X-Content-Type-Options': 'nosniff', 'X-Frame-Options': 'DENY', 'Referrer-Policy': 'no-referrer',
      'Content-Security-Policy': "default-src 'none'; img-src https:; style-src 'unsafe-inline'", 'Cache-Control': 'public, max-age=300' });
    res.end(body);
  };
  const requireUser = async (req, role) => {
    const user = await authenticate(req, cfg, fetchFn);
    if (!user) throw fail(401, 'unauthorized');
    if (role && !user.roles.includes(role)) throw fail(403, 'forbidden');
    return user;
  };
  // Charges one request, runs the model, and gives the request back if the model fails.
  const withQuota = async (user, run) => {
    const rows = await db.admin.rpc('consume_ai_quota', { p_user_id: user.id }, 'quota_service_unavailable');
    const quota = Array.isArray(rows) ? rows[0] : rows;
    if (!quota?.allowed) throw fail(429, 'ai_quota_exceeded', { used: quota?.used, quota: quota?.quota, period: quota?.period });
    try { return { value: await run(), usage: { used: quota.used, quota: quota.quota, period: quota.period } }; } catch (e) {
      await db.admin.rpc('refund_ai_quota', { p_user_id: user.id }).catch(() => {}); throw e;
    }
  };
  const checkHistory = (history) => {
    if (!Array.isArray(history) || history.length > 8 || history.some((m) => !m || !['user', 'assistant'].includes(m.role) || typeof m.content !== 'string' || m.content.length > 6000)) throw fail(400, 'invalid_history');
    return history.map((m) => ({ role: m.role, content: m.content.slice(0, 2500) }));
  };
  // Loads a book with the caller's own token: row-level security is the access check.
  const readableBook = async (user, bookId) => {
    if (!isUuid(bookId)) throw fail(400, 'invalid_book');
    const as = db.asUser(user.token);
    const [rows, can] = await Promise.all([
      as.select('books', `select=id,title,author_name,description,language,format,file_path,allow_download,is_free&id=eq.${bookId}`),
      as.rpc('can_read_book', { p_book_id: bookId })]);
    if (!rows[0]) throw fail(404, 'book_not_found');
    if (can !== true) throw fail(402, 'premium_required');
    return rows[0];
  };
  const passageFor = async (user, book, { chapterId, passage }) => {
    if (book.format === 'text' && isUuid(chapterId)) {
      const c = (await db.asUser(user.token).select('chapters', `select=title,content&id=eq.${chapterId}&book_id=eq.${book.id}`))[0];
      if (!c) throw fail(404, 'chapter_not_found');
      // Keep the part the reader is looking at when the chapter is longer than the window.
      const at = typeof passage === 'string' && passage ? Math.max(c.content.indexOf(passage.slice(0, 80)), 0) : 0;
      const start = c.content.length <= MAX_PASSAGE ? 0 : Math.max(0, Math.min(at - MAX_PASSAGE / 2, c.content.length - MAX_PASSAGE));
      return `${c.title}\n${c.content.slice(start, start + MAX_PASSAGE)}`;
    }
    if (typeof passage !== 'string' || !passage.trim()) throw fail(400, 'passage_required');
    return passage.slice(0, MAX_PASSAGE);
  };

  const routes = {
    'GET /health': async (req, res) => send(res, 200, { ok: true }),
    'GET /': async (req, res) => send(res, 200, { service: 'kawn-library', ok: true }),

    'GET /monetization/config': async (req, res) => {
      const [plans, settings] = await Promise.all([
        db.admin.select('subscription_plans', 'select=id,name_ar,name_fr,name_en,description_ar,price_label,billing_period,google_play_product_id,features,ai_monthly_limit,removes_ads,is_active&is_active=eq.true&order=sort_order.asc', 'monetization_unavailable'),
        db.admin.select('monetization_settings', 'select=ads_enabled,banner_ads_enabled,interstitial_ads_enabled,interstitial_frequency,rewarded_ads_enabled,free_ai_daily_limit&id=eq.true', 'monetization_unavailable')]);
      send(res, 200, { plans, settings: settings[0] || {} });
    },
    'GET /billing/me': async (req, res) => { const u = await requireUser(req); send(res, 200, await entitlement(cfg, db, u.id, fetchFn)); },
    'POST /billing/google-play/verify': async (req, res) => {
      const u = await requireUser(req); const { productId, purchaseToken } = await readJson(req);
      if (typeof productId !== 'string' || typeof purchaseToken !== 'string' || purchaseToken.length < 20 || purchaseToken.length > 5000) throw fail(400, 'invalid_purchase');
      const p = await syncPlayPurchase(cfg, db, { userId: u.id, productId, purchaseToken }, fetchFn);
      if (!p.entitled) throw fail(400, 'subscription_not_active');
      send(res, 200, { verified: true, planId: p.planId, expiresAt: p.expiresAt });
    },
    // Google Play real-time developer notifications (Pub/Sub push).
    'POST /webhooks/google-play': async (req, res, url) => {
      if (!safeEq(url.searchParams.get('token'), cfg.playWebhookSecret)) throw fail(401, 'unauthorized');
      const body = await readJson(req); let data = {};
      try { data = JSON.parse(Buffer.from(body.message?.data || '', 'base64').toString('utf8')); } catch { throw fail(400, 'bad_message'); }
      const token = data.subscriptionNotification?.purchaseToken || data.voidedPurchaseNotification?.purchaseToken;
      if (!token || data.packageName !== cfg.androidPackageName) return send(res, 200, { ignored: true });
      if (data.voidedPurchaseNotification || data.subscriptionNotification?.notificationType === 12) {
        await db.admin.call(`/rest/v1/user_subscriptions?purchase_token=eq.${encodeURIComponent(token)}`, { method: 'PATCH', prefer: 'return=minimal', body: { status: 'revoked', auto_renewing: false, updated_at: new Date().toISOString() } });
        return send(res, 200, { revoked: true });
      }
      try { const p = await syncPlayPurchase(cfg, db, { purchaseToken: token }, fetchFn); send(res, 200, { status: p.status }); } catch (e) {
        if (e.status >= 500) throw e; // Pub/Sub retries
        send(res, 200, { ignored: e.message });
      }
    },

    'GET /admin/monetization/settings': async (req, res) => {
      await requireUser(req, 'admin');
      send(res, 200, { settings: (await db.admin.select('monetization_settings', 'select=*&id=eq.true', 'settings_unavailable'))[0] || {} });
    },
    'PATCH /admin/monetization/settings': async (req, res) => {
      const u = await requireUser(req, 'admin'); const body = await readJson(req); const keys = Object.keys(body);
      if (!keys.length || keys.some((k) => !Object.hasOwn(SETTINGS, k))) throw fail(400, 'invalid_settings');
      for (const k of keys) {
        const rule = SETTINGS[k];
        if (rule === 'bool' ? typeof body[k] !== 'boolean' : !Number.isInteger(body[k]) || body[k] < rule[0] || body[k] > rule[1]) throw fail(400, rule[2] || 'invalid_settings');
      }
      const rows = await db.admin.call('/rest/v1/monetization_settings?id=eq.true', { method: 'PATCH', prefer: 'return=representation', body: { ...body, updated_at: new Date().toISOString() }, error: 'settings_update_failed' });
      await db.admin.call('/rest/v1/admin_audit_log', { method: 'POST', prefer: 'return=minimal', body: { admin_id: u.id, action: 'update', target_type: 'monetization_settings', details: body } }).catch(() => {});
      send(res, 200, { updated: true, settings: rows?.[0] || body });
    },
    'GET /admin/health': async (req, res) => {
      await requireUser(req, 'admin');
      const [gemini, openai, push, play] = [Boolean(cfg.geminiKey), Boolean(cfg.openaiKey && cfg.openaiBaseUrl && cfg.openaiModel), Boolean(cfg.firebaseJson), Boolean(cfg.googlePlayServiceAccount)];
      send(res, 200, { ai: gemini || openai, aiFallback: openai || cfg.geminiModels.length > 1, push, billing: play, playWebhook: Boolean(cfg.playWebhookSecret) });
    },

    // WHSTO AI: محادثة دعم ومعرفة تطبيقية متاحة لكل حساب نشط؛ إرشادات فقط.
    'POST /ai/assistant': async (req, res) => {
      const u = await requireUser(req); if (aiLimited(u.id)) throw fail(429, 'rate_limited');
      const { message, history = [] } = await readJson(req);
      if (typeof message !== 'string' || !message.trim()) throw fail(400, 'message_required');
      if (message.length > 8000) throw fail(413, 'message_too_long', { max: 8000 });
      const past = checkHistory(history); const role = ['admin', 'committee', 'writer'].find((r) => u.roles.includes(r)) || 'reader';
      const { value, usage } = await withQuota(u, () => runAssistant(cfg, { message: message.trim(), history: past, role }, fetchFn));
      send(res, 200, { result: value, assistant: 'WHSTO AI', usage, note: 'إرشادات فقط؛ لا ينفذ تغييرات حساسة على الحساب أو التطبيق.' });
    },
    'POST /ai/book': async (req, res) => {
      const u = await requireUser(req); if (aiLimited(u.id)) throw fail(429, 'rate_limited');
      const { bookId, chapterId, passage, action = 'ask', question = '', history = [], language } = await readJson(req);
      if (!Object.hasOwn(BOOK_ACTIONS, action)) throw fail(400, 'invalid_action');
      if (typeof question !== 'string' || question.length > 2000) throw fail(400, 'invalid_question');
      if (action === 'ask' && !question.trim()) throw fail(400, 'message_required');
      const past = checkHistory(history); const book = await readableBook(u, bookId); const text = await passageFor(u, book, { chapterId, passage });
      const { value, usage } = await withQuota(u, () => generate(cfg, { prompt: buildBookPrompt({ book, passage: text, action, question: question.trim(), history: past, language }) }, fetchFn));
      send(res, 200, { result: value, usage });
    },
    'POST /ai/quiz': async (req, res) => {
      const u = await requireUser(req); if (aiLimited(u.id)) throw fail(429, 'rate_limited');
      const { bookId, chapterId, passage, count = 5, language } = await readJson(req);
      if (!Number.isInteger(count) || count < 3 || count > 10) throw fail(400, 'invalid_count');
      const book = await readableBook(u, bookId); const text = await passageFor(u, book, { chapterId, passage });
      const { value, usage } = await withQuota(u, () => runQuiz(cfg, { book, passage: text, count, language }, fetchFn));
      send(res, 200, { questions: value, usage });
    },
    'POST /ai/recommend': async (req, res) => {
      const u = await requireUser(req); if (aiLimited(u.id)) throw fail(429, 'rate_limited');
      const { message, language } = await readJson(req);
      if (typeof message !== 'string' || !message.trim()) throw fail(400, 'message_required');
      if (message.length > 1000) throw fail(413, 'message_too_long', { max: 1000 });
      const as = db.asUser(u.token);
      const lists = await Promise.all([as.rpc('recommended_books', { p_limit: 25 }), as.rpc('search_books', { p_sort: 'popular', p_limit: 50 }), as.rpc('search_books', { p_query: message.slice(0, 80), p_limit: 15 })]);
      const candidates = [...new Map(lists.flat().filter(Boolean).map((b) => [b.id, b])).values()].slice(0, 70);
      if (!candidates.length) throw fail(404, 'catalog_empty');
      const { value, usage } = await withQuota(u, () => runRecommend(cfg, { request: message.trim(), candidates, language }, fetchFn));
      send(res, 200, { ...value, usage });
    },

    'DELETE /account': async (req, res) => {
      const u = await requireUser(req); const { confirm } = await readJson(req);
      if (confirm !== 'DELETE') throw fail(400, 'confirmation_required');
      if (u.roles.includes('admin')) {
        const admins = await db.admin.select('user_roles', 'select=user_id&role=eq.admin&limit=2');
        if (admins.length < 2) throw fail(409, 'last_admin');
      }
      for (const bucket of ['avatars', 'covers', 'book-files']) await removeFolder(bucket, u.id);
      await db.admin.call(`/auth/v1/admin/users/${u.id}`, { method: 'DELETE', error: 'account_delete_failed' });
      send(res, 200, { deleted: true });
    },

    // Supabase Database Webhook على جدول notifications (INSERT) -> دفع FCM
    'POST /webhooks/notification': async (req, res) => {
      if (!safeEq(req.headers['x-webhook-secret'], cfg.webhookSecret)) throw fail(401, 'unauthorized');
      const { record } = await readJson(req);
      if (!isUuid(record?.id)) throw fail(400, 'bad_record');
      send(res, 200, await deliverNotification(cfg, db, record.id, fetchFn));
    },
    'POST /jobs/daily': async (req, res) => {
      if (!safeEq(req.headers['x-webhook-secret'], cfg.webhookSecret)) throw fail(401, 'unauthorized');
      send(res, 200, { created: await db.admin.rpc('enqueue_daily_notifications') });
    },
    'GET /.well-known/assetlinks.json': async (req, res) => send(res, 200, cfg.androidCertSha256.length ? [{ relation: ['delegate_permission/common.handle_all_urls'],
      target: { namespace: 'android_app', package_name: cfg.androidPackageName, sha256_cert_fingerprints: cfg.androidCertSha256 } }] : []),
  };

  const removeFolder = async (bucket, prefix) => {
    for (let i = 0; i < 20; i += 1) {
      const files = await db.admin.call(`/storage/v1/object/list/${bucket}`, { method: 'POST', body: { prefix, limit: 100 }, error: 'storage_unavailable' });
      if (!files?.length) return;
      await db.admin.call(`/storage/v1/object/${bucket}`, { method: 'DELETE', body: { prefixes: files.map((f) => `${prefix}/${f.name}`) }, error: 'storage_unavailable' });
    }
  };
  const bookFile = async (req, res, id, download) => {
    const u = await requireUser(req); const book = await readableBook(u, id);
    if (book.format !== 'pdf' || !book.file_path) throw fail(404, 'file_not_found');
    if (download && !book.allow_download) throw fail(403, 'download_not_allowed');
    const signed = await db.admin.call(`/storage/v1/object/sign/book-files/${book.file_path.split('/').map(encodeURIComponent).join('/')}`, { method: 'POST', body: { expiresIn: 600 }, error: 'storage_unavailable' });
    if (!signed?.signedURL) throw fail(503, 'storage_unavailable');
    send(res, 200, { url: `${cfg.supabaseUrl}/storage/v1${signed.signedURL}`, expiresIn: 600 });
  };
  const literary = async (req, res, task) => {
    if (!Object.hasOwn(TASKS, task)) throw fail(404, 'unknown_task');
    const u = await requireUser(req);
    if (!u.roles.some((r) => BY_ROLE[r]?.includes(task))) throw fail(403, 'forbidden');
    if (aiLimited(u.id)) throw fail(429, 'rate_limited');
    const { text, language } = await readJson(req);
    if (typeof text !== 'string' || !text.trim()) throw fail(400, 'text_required');
    if (text.length > MAX_CHARS) throw fail(413, 'text_too_long', { max: MAX_CHARS });
    const { value, usage } = await withQuota(u, () => runAi(cfg, task, text, language, fetchFn));
    send(res, 200, { task, result: value, usage, note: 'اقتراحات فقط؛ لا يُطبَّق أي تغيير دون موافقة الكاتب' });
  };

  const server = http.createServer(async (req, res) => {
    try {
      if (req.method === 'OPTIONS') return send(res, 204);
      const url = new URL(req.url, 'http://x'); const path = url.pathname;
      const ip = String(req.headers['x-forwarded-for'] || '').split(',')[0].trim() || req.socket.remoteAddress;
      if (path !== '/health' && !path.startsWith('/webhooks/') && ipLimited(ip)) throw fail(429, 'rate_limited');
      const key = `${req.method} ${path}`;
      // Without its keys the server still publishes the legal pages; everything else says so plainly.
      if (cfg.missing?.some((k) => k !== 'GEMINI_API_KEY') && path !== '/health' && !(req.method === 'GET' && LEGAL.includes(path.slice(1)))) throw fail(503, 'server_not_configured');
      if (Object.hasOwn(routes, key)) return await routes[key](req, res, url);
      let m;
      if (req.method === 'GET' && LEGAL.includes(path.slice(1))) return html(res, 200, legalPage(path.slice(1), url.searchParams.get('lang'), cfg));
      if (req.method === 'GET' && (m = path.match(/^\/b\/([^/]+)$/))) {
        const rows = isUuid(m[1]) ? await db.admin.select('books', `select=id,title,author_name,description,cover_url,language&status=eq.published&id=eq.${m[1]}`) : [];
        return html(res, rows[0] ? 200 : 404, bookPage(rows[0], cfg));
      }
      if (req.method === 'GET' && (m = path.match(/^\/books\/([^/]+)\/file$/))) return await bookFile(req, res, m[1], url.searchParams.get('download') === '1');
      if (req.method === 'POST' && (m = path.match(/^\/ai\/([a-z_]+)$/))) return await literary(req, res, m[1]);
      throw fail(404, 'not_found');
    } catch (e) {
      if (!e.status) console.error('unhandled', req.method, req.url?.split('?')[0], e.name, e.message);
      if (res.headersSent) return res.end();
      send(res, e.status || 500, { error: e.status ? e.message : 'internal_error', ...(e.extra || {}) });
    }
  });
  server.requestTimeout = 30000; server.headersTimeout = 15000;
  server.db = db;
  return server;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const cfg = loadConfig();
  if (cfg.missing.length) console.error('Missing env vars, some or all features are off:', cfg.missing.join(', '));
  const app = createApp(cfg);
  app.listen(cfg.port, () => console.log('listening on', cfg.port));
  // Dedupe keys in the database make this safe across restarts and multiple instances.
  const daily = () => app.db.admin.rpc('enqueue_daily_notifications').catch((e) => console.warn('daily job failed:', e.message));
  if (!cfg.missing.length) { setTimeout(daily, 30000).unref(); setInterval(daily, 6 * 3600e3).unref(); }
  process.on('SIGTERM', () => { app.close(() => process.exit(0)); setTimeout(() => process.exit(0), 10000).unref(); });
}
