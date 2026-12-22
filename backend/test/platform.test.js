import test from 'node:test';
import assert from 'node:assert/strict';
import { generateKeyPairSync } from 'node:crypto';
import { generate } from '../src/providers.js';
import { createApp } from '../src/server.js';
import { loadConfig } from '../src/config.js';

const { privateKey } = generateKeyPairSync('rsa', { modulusLength: 2048, privateKeyEncoding: { type: 'pkcs8', format: 'pem' }, publicKeyEncoding: { type: 'spki', format: 'pem' } });
const sa = JSON.stringify({ client_email: 'svc@test', private_key: privateKey, project_id: 'proj' });
const UID = '00000000-0000-4000-8000-00000000000d'; const BOOK = '10000000-0000-4000-8000-000000000001'; const CH = '20000000-0000-4000-8000-000000000001';
const base = { SUPABASE_URL: 'https://sb.test', SUPABASE_SERVICE_ROLE_KEY: 'svc', GEMINI_API_KEY: 'g', WEBHOOK_SECRET: 'sec', GOOGLE_PLAY_SERVICE_ACCOUNT_JSON: sa, FIREBASE_SERVICE_ACCOUNT_JSON: sa, PLAY_WEBHOOK_SECRET: 'play' };
const cfg = (extra = {}) => loadConfig({ ...base, ...extra });

// Routes are matched in order; every outgoing call is recorded.
function world(overrides = [], { roles = ['reader'] } = {}) {
  const calls = [];
  const reply = (v) => (v instanceof Response ? v.clone() : new Response(JSON.stringify(v), { status: 200 }));
  const defaults = [
    [/auth\/v1\/user$/, { id: UID }], [/user_roles\?select=role&/, roles.map((role) => ({ role }))], [/profiles\?select=status/, [{ status: 'active' }]],
    [/rpc\/consume_ai_quota/, [{ allowed: true, used: 1, quota: 10, period: 'day' }]], [/rpc\/refund_ai_quota/, null],
    [/rpc\/can_read_book/, true], [/rest\/v1\/books\?/, [{ id: BOOK, title: 'T', author_name: 'A', format: 'pdf', file_path: 'u/f.pdf', allow_download: false }]],
    [/oauth2/, { access_token: 'at', expires_in: 3600 }],
  ];
  const fetchFn = async (url, opts = {}) => {
    const u = String(url); calls.push({ url: u, method: opts.method || 'GET', body: opts.body, auth: opts.headers?.Authorization });
    for (const [re, v] of [...overrides, ...defaults]) if (re.test(u)) return reply(typeof v === 'function' ? v(u, opts) : v);
    return new Response('{}', { status: 500 });
  };
  return { fetchFn, calls };
}
async function call(w, method, path, { body, headers = {}, auth = true, config = cfg() } = {}) {
  const app = createApp(config, w.fetchFn); await new Promise((r) => app.listen(0, r));
  try {
    const res = await fetch(`http://127.0.0.1:${app.address().port}${path}`, { method, headers: { 'content-type': 'application/json', ...(auth ? { authorization: 'Bearer good' } : {}), ...headers }, body: body ? JSON.stringify(body) : undefined });
    const text = await res.text(); let json; try { json = JSON.parse(text); } catch { /* html */ }
    return { status: res.status, json, text };
  } finally { app.close(); app.closeAllConnections(); }
}
const gem = (text) => ({ candidates: [{ content: { parts: [{ text }] } }] });
const err = (status) => new Response('{}', { status });

test('the retired default model is never used', () => {
  assert.ok(!cfg({ GEMINI_MODEL: 'gemini-2.0-flash' }).geminiModels.includes('gemini-2.0-flash'));
  assert.equal(cfg({ GEMINI_MODEL: 'custom' }).geminiModels[0], 'custom');
});
test('AI falls back to the next model, then to the second provider', async () => {
  const w = world([[/models\/first:/, err(404)], [/generativelanguage/, err(503)], [/compat\.test/, { choices: [{ message: { content: 'from backup' } }] }]]);
  const r = await call(w, 'POST', '/ai/explain', { body: { text: 'x' }, config: cfg({ GEMINI_MODEL: 'first', OPENAI_COMPAT_API_KEY: 'k', OPENAI_COMPAT_BASE_URL: 'https://compat.test/v1', OPENAI_COMPAT_MODEL: 'm' }) });
  assert.equal(r.status, 200); assert.equal(r.json.result, 'from backup');
});
test('a failed AI call refunds the quota', async () => {
  const w = world([[/generativelanguage/, err(500)]]);
  const r = await call(w, 'POST', '/ai/explain', { body: { text: 'x' } });
  assert.equal(r.status, 502); assert.equal(w.calls.filter((c) => c.url.includes('refund_ai_quota')).length, 1);
});
test('book chat reads the chapter with the caller token, not the service key', async () => {
  const w = world([[/rest\/v1\/books\?/, [{ id: BOOK, title: 'T', format: 'text' }]], [/rest\/v1\/chapters/, [{ title: 'C1', content: 'chapter text' }]], [/generativelanguage/, gem('answer')]]);
  const r = await call(w, 'POST', '/ai/book', { body: { bookId: BOOK, chapterId: CH, action: 'ask', question: 'who?' } });
  assert.equal(r.status, 200);
  for (const c of w.calls.filter((x) => /rest\/v1\/(books|chapters)|can_read_book/.test(x.url))) assert.equal(c.auth, 'Bearer good');
  assert.match(w.calls.find((c) => c.url.includes('generativelanguage')).body, /chapter text/);
});
test('premium book without entitlement => 402 and no AI charge', async () => {
  const w = world([[/can_read_book/, false]]);
  const r = await call(w, 'POST', '/ai/book', { body: { bookId: BOOK, passage: 'p', question: 'q' } });
  assert.equal(r.status, 402); assert.ok(!w.calls.some((c) => c.url.includes('consume_ai_quota')));
});
test('quiz keeps only well-formed questions', async () => {
  const good = { question: 'q', options: ['a', 'b', 'c', 'd'], answer: 2, explanation: 'e' };
  let r = await call(world([[/generativelanguage/, gem('```json\n' + JSON.stringify({ questions: [good, { ...good, answer: 9 }, { ...good, options: ['a'] }] }) + '\n```')]]), 'POST', '/ai/quiz', { body: { bookId: BOOK, passage: 'p' } });
  assert.equal(r.status, 200); assert.deepEqual(r.json.questions, [good]);
  r = await call(world([[/generativelanguage/, gem('not json')]]), 'POST', '/ai/quiz', { body: { bookId: BOOK, passage: 'p' } });
  assert.equal(r.status, 502);
});
test('recommendations can only contain catalogue books', async () => {
  const w = world([[/rpc\/(recommended|search)_books/, [{ id: BOOK, title: 'Real' }]], [/generativelanguage/, gem('{"message":"m","picks":[{"n":1,"reason":"r"},{"n":1,"reason":"dup"},{"n":44,"reason":"invented"}]}')]]);
  const r = await call(w, 'POST', '/ai/recommend', { body: { message: 'history' } });
  assert.equal(r.json.picks.length, 1); assert.equal(r.json.picks[0].book.title, 'Real');
});
test('PDF access: signed URL to read, download only when rights allow', async () => {
  const w = world([[/object\/sign/, { signedURL: '/object/sign/book-files/u/f.pdf?token=t' }]]);
  const r = await call(w, 'GET', `/books/${BOOK}/file`); assert.equal(r.status, 200); assert.match(r.json.url, /^https:\/\/sb\.test\/storage\/v1\/object\/sign/);
  assert.equal((await call(w, 'GET', `/books/${BOOK}/file?download=1`)).json.error, 'download_not_allowed');
  assert.equal((await call(world([[/can_read_book/, false]]), 'GET', `/books/${BOOK}/file`)).status, 402);
  assert.equal((await call(world([[/auth\/v1\/user/, err(401)]]), 'GET', `/books/${BOOK}/file`)).status, 401);
});

const play = (o = {}) => ({ subscriptionState: 'SUBSCRIPTION_STATE_ACTIVE', acknowledgementState: 'ACKNOWLEDGEMENT_STATE_PENDING', latestOrderId: 'GPA.1', startTime: '2026-01-01T00:00:00Z',
  lineItems: [{ productId: 'kawn_plus_monthly', expiryTime: new Date(Date.now() + 864e5).toISOString(), autoRenewingPlan: { autoRenewEnabled: true, recurringPrice: { currencyCode: 'USD', units: '4', nanos: 990000000 } } }], ...o });
const billing = (p, more = []) => world([...more, [/subscriptionsv2/, p], [/:acknowledge/, {}], [/subscription_plans\?select=id&/, [{ id: 'plus_monthly' }]], [/user_subscriptions\?select=id,user_id/, []], [/user_subscriptions\?on_conflict/, [{ id: 's1' }]], [/subscription_payments/, null], [/user_subscriptions\?purchase_token/, null]]);
const verify = (w) => call(w, 'POST', '/billing/google-play/verify', { body: { productId: 'kawn_plus_monthly', purchaseToken: 't'.repeat(30) } });
test('purchase: verified with Google, stored, invoiced, then acknowledged', async () => {
  const w = billing(play()); const r = await verify(w);
  assert.equal(r.status, 200); const order = w.calls.map((c) => c.url);
  assert.ok(order.findIndex((u) => u.includes('on_conflict=purchase_token')) < order.findIndex((u) => u.includes(':acknowledge')));
  const inv = JSON.parse(w.calls.find((c) => c.url.includes('subscription_payments')).body);
  assert.equal(inv.amount_micros, 4990000); assert.equal(inv.currency, 'USD');
});
test('purchase: rejected cases never store an entitlement', async () => {
  const cases = [
    [billing(err(404)), 400, 'purchase_not_verified'], [billing(play({ subscriptionState: 'SUBSCRIPTION_STATE_EXPIRED' })), 400, 'subscription_not_active'],
    [billing(play({ subscriptionState: 'SUBSCRIPTION_STATE_PENDING' })), 409, 'purchase_pending'],
    [billing(play({ lineItems: [{ productId: 'other', expiryTime: '2099-01-01T00:00:00Z' }] })), 400, 'product_mismatch'],
    [billing(play({ externalAccountIdentifiers: { obfuscatedExternalAccountId: 'someone-else' } })), 409, 'purchase_already_linked'],
    [billing(play(), [[/user_subscriptions\?select=id,user_id/, [{ id: 's', user_id: 'other' }]]]), 409, 'purchase_already_linked'],
  ];
  for (const [w, status, error] of cases) { const r = await verify(w); assert.deepEqual([r.status, r.json.error], [status, error]); assert.ok(!w.calls.some((c) => c.url.includes('on_conflict=purchase_token')), error); }
  const r = await call(world(), 'POST', '/billing/google-play/verify', { config: cfg({ GOOGLE_PLAY_SERVICE_ACCOUNT_JSON: '' }), body: { productId: 'x', purchaseToken: 't'.repeat(30) } });
  assert.equal(r.status, 503);
});
test('entitlement: cancelled stays active until expiry; expired is not premium', async () => {
  const row = (o) => [[/user_subscriptions\?select=id,plan_id/, [{ id: 's', plan_id: 'p', provider: 'google_play', purchase_token: 'secret', status: 'canceled', expires_at: new Date(Date.now() + 1e6).toISOString(), plan: { id: 'p', removes_ads: true }, ...o }]]];
  let r = await call(world(row({})), 'GET', '/billing/me'); assert.equal(r.json.isPremium, true); assert.ok(!r.text.includes('secret'));
  r = await call(world(row({ expires_at: '2020-01-01T00:00:00Z' })), 'GET', '/billing/me'); assert.equal(r.json.isPremium, false);
});
test('entitlement: a renewed store subscription is refreshed from Google', async () => {
  let synced = false;
  const row = () => [{ id: 's', plan_id: 'p', provider: 'google_play', purchase_token: 'tok', auto_renewing: true, status: 'active', expires_at: new Date(Date.now() + (synced ? 1 : -1) * 6e5).toISOString(), last_verified_at: '2020-01-01T00:00:00Z', plan: { id: 'p' } }];
  const w = billing(play(), [[/user_subscriptions\?select=id,plan_id/, row], [/user_subscriptions\?on_conflict/, () => { synced = true; return [{ id: 's' }]; }]]);
  assert.equal((await call(w, 'GET', '/billing/me')).json.isPremium, true);
});
test('Play webhook: secret required; voided purchases revoke access', async () => {
  const msg = { message: { data: Buffer.from(JSON.stringify({ packageName: 'com.kawn.library', voidedPurchaseNotification: { purchaseToken: 'tok' } })).toString('base64') } };
  assert.equal((await call(world(), 'POST', '/webhooks/google-play?token=bad', { body: msg })).status, 401);
  assert.equal((await call(world(), 'POST', '/webhooks/google-play?token=', { body: msg, config: cfg({ PLAY_WEBHOOK_SECRET: '' }) })).status, 401);
  const w = billing(play()); assert.equal((await call(w, 'POST', '/webhooks/google-play?token=play', { body: msg })).json.revoked, true);
  assert.match(w.calls.find((c) => c.method === 'PATCH').body, /revoked/);
});

const N = '30000000-0000-4000-8000-000000000001'; const hook = { headers: { 'x-webhook-secret': 'sec' }, body: { record: { id: N, title: 'spoofed' } } };
const note = { id: N, user_id: UID, type: 'new_book', title: 'كتاب', body: 'مؤلف', data: { book_id: BOOK } };
test('push: localised, sent to every device, dead tokens removed', async () => {
  const w = world([[/notifications\?id=.*pushed_at=is\.null/, [note]], [/device_tokens\?select/, [{ token: 'live' }, { token: 'dead' }]], [/profiles\?select=language/, [{ language: 'fr' }]],
    [/fcm\.googleapis/, (u, o) => (o.body.includes('dead') ? new Response('{"error":{"details":[{"errorCode":"UNREGISTERED"}]}}', { status: 404 }) : {})], [/device_tokens\?token/, null]]);
  const r = await call(w, 'POST', '/webhooks/notification', hook); assert.equal(r.json.sent, 1);
  assert.match(w.calls.find((c) => c.url.includes('fcm.googleapis')).body, /Nouveau livre/);
  assert.ok(w.calls.some((c) => c.method === 'DELETE' && c.url.includes('token=eq.dead')));
});
test('push: a repeated webhook does not send twice', async () => {
  const w = world([[/notifications\?id=/, []]]); const r = await call(w, 'POST', '/webhooks/notification', hook);
  assert.equal(r.json.sent, false); assert.ok(!w.calls.some((c) => c.url.includes('fcm.googleapis')));
});
test('push: a provider outage releases the claim for retry', async () => {
  const w = world([[/pushed_at=is\.null/, [note]], [/notifications\?id=/, null], [/device_tokens\?select/, [{ token: 'live' }]], [/profiles\?select=language/, []], [/fcm\.googleapis/, err(503)]]);
  assert.equal((await call(w, 'POST', '/webhooks/notification', hook)).status, 502);
  assert.match(w.calls.filter((c) => c.method === 'PATCH').at(-1).body, /"pushed_at":null/);
});

test('account deletion needs confirmation, clears files, protects the last admin', async () => {
  assert.equal((await call(world(), 'DELETE', '/account', { body: {} })).status, 400);
  let listed = 0; const w = world([[/object\/list\/avatars/, () => (listed++ ? [] : [{ name: 'a.png' }])], [/object\/list/, []], [/storage\/v1\/object\/avatars/, []], [/auth\/v1\/admin\/users/, {}]]);
  assert.equal((await call(w, 'DELETE', '/account', { body: { confirm: 'DELETE' } })).json.deleted, true);
  assert.ok(w.calls.some((c) => c.method === 'DELETE' && c.body?.includes(`${UID}/a.png`)));
  assert.equal((await call(world([[/role=eq\.admin/, [{ user_id: UID }]]], { roles: ['admin'] }), 'DELETE', '/account', { body: { confirm: 'DELETE' } })).json.error, 'last_admin');
});
test('admin settings are type-checked', async () => {
  const w = () => world([[/monetization_settings/, [{ ads_enabled: false }]]], { roles: ['admin'] });
  for (const body of [{ ads_enabled: 'yes' }, { free_ai_daily_limit: 1.5 }, { unknown: 1 }, {}, { constructor: 1 }]) assert.equal((await call(w(), 'PATCH', '/admin/monetization/settings', { body })).status, 400, JSON.stringify(body));
  assert.equal((await call(w(), 'PATCH', '/admin/monetization/settings', { body: { ads_enabled: false } })).status, 200);
});
test('pages: escaped share page, legal pages in three languages', async () => {
  const w = world([[/rest\/v1\/books\?/, [{ id: BOOK, title: '<script>x</script>', author_name: 'A', language: 'en' }]]]);
  const r = await call(w, 'GET', `/b/${BOOK}`, { auth: false }); assert.equal(r.status, 200); assert.ok(!r.text.includes('<script>'));
  assert.equal((await call(w, 'GET', '/b/not-a-uuid', { auth: false })).status, 404);
  for (const p of ['privacy', 'terms', 'delete-account']) for (const l of ['ar', 'fr', 'en']) assert.match((await call(w, 'GET', `/${p}?lang=${l}`, { auth: false })).text, new RegExp(`lang="${l}"`));
});
test('limits: oversized body => 413, malformed => 400, per-IP limit => 429', async () => {
  assert.equal((await call(world(), 'POST', '/ai/explain', { body: { text: 'a'.repeat(250000) } })).status, 413);
  const app = createApp(cfg({ IP_LIMIT_PER_MINUTE: '3' }), world().fetchFn); await new Promise((r) => app.listen(0, r)); const u = `http://127.0.0.1:${app.address().port}`;
  assert.equal((await fetch(`${u}/ai/explain`, { method: 'POST', headers: { authorization: 'Bearer good' }, body: '{bad' })).status, 400);
  const codes = []; for (let i = 0; i < 4; i += 1) codes.push((await fetch(`${u}/x`)).status);
  assert.equal(codes.at(-1), 429); assert.equal((await fetch(`${u}/health`)).status, 200); app.close(); app.closeAllConnections();
});
const reply = (text, status = 200) => ({ ok: status === 200, status, json: async () => ({ candidates: [{ content: { parts: [{ text }] } }] }) });
const hang = (signal) => new Promise((_, no) => signal.addEventListener('abort', () => no(signal.reason)));
test('AI: a silent model does not hold the reader up, and is cancelled once another answers', async () => {
  let cancelled = false; const t = Date.now();
  const out = await generate(cfg({ AI_HEDGE_MS: '30' }), { prompt: 'x' }, async (u, o) => {
    if (String(u).includes('gemini-3.8')) { o.signal.addEventListener('abort', () => { cancelled = true; }); return hang(o.signal); }
    return reply('answer');
  });
  assert.equal(out, 'answer'); assert.ok(cancelled); assert.ok(Date.now() - t < 2000);
});
test('AI: low thinking, dropped for a model that rejects it', async () => {
  const sent = [];
  const out = await generate(cfg(), { prompt: 'x' }, async (u, o) => { const g = JSON.parse(o.body).generationConfig; sent.push(g.thinkingConfig?.thinkingLevel); return g.thinkingConfig ? reply('', 400) : reply('ok'); });
  assert.equal(out, 'ok'); assert.deepEqual(sent, ['LOW', undefined]);
});
test('AI: every model failing or empty gives one clear error', async () => {
  let n = 0; await assert.rejects(generate(cfg(), { prompt: 'x' }, async () => (n++ % 2 ? reply('', 503) : reply(' '))), { message: 'ai_upstream_failed' }); assert.equal(n, cfg().geminiModels.length);
});
