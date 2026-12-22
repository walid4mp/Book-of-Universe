import { googleAccessToken } from './google.js';

// target: { token } أو { topic }
export async function sendPush(cfg, target, { title, body, data = {} }, fetchFn = fetch) {
  if (!cfg.firebaseJson) throw Object.assign(new Error('fcm_not_configured'), { status: 503 });
  let sa;
  try { sa = JSON.parse(cfg.firebaseJson); } catch { throw Object.assign(new Error('fcm_not_configured'), { status: 503 }); }
  const at = await googleAccessToken(sa, 'https://www.googleapis.com/auth/firebase.messaging', fetchFn);
  const str = Object.fromEntries(Object.entries(data).filter(([, v]) => v != null).map(([k, v]) => [k, String(v)]));
  const message = { ...target, notification: { title, body }, data: str,
    android: { priority: 'HIGH', notification: { channel_id: 'kawn_default' } }, apns: { headers: { 'apns-priority': '10' } } };
  const r = await fetchFn(`https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`, {
    method: 'POST', headers: { Authorization: `Bearer ${at}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({ message }), signal: AbortSignal.timeout(15000),
  });
  if (!r.ok) {
    const err = await r.text();
    throw Object.assign(new Error('fcm_send_failed'), { status: 502, staleToken: /UNREGISTERED|registration token is not a valid/i.test(err) });
  }
  return true;
}

// Localised titles for the events the database generates (their stored title is the book name or plan).
const TEXT = {
  new_book: { ar: 'كتاب جديد', fr: 'Nouveau livre', en: 'New book' },
  recommendation: { ar: 'قد يعجبك', fr: 'Vous pourriez aimer', en: 'You might like' },
  review_approve: { ar: 'تمت الموافقة على عملك', fr: 'Votre œuvre est approuvée', en: 'Your work was approved' },
  review_reject: { ar: 'لم تتم الموافقة على عملك', fr: 'Votre œuvre a été refusée', en: 'Your work was not approved' },
  review_revision_required: { ar: 'مطلوب تعديل على عملك', fr: 'Révision demandée', en: 'Revision requested' },
  subscription_expiring: { ar: 'اشتراكك على وشك الانتهاء', fr: 'Votre abonnement expire bientôt', en: 'Your subscription is ending soon' },
  subscription_expired: { ar: 'انتهى اشتراكك', fr: 'Votre abonnement a expiré', en: 'Your subscription has ended' },
};
export function pushPayload(n, lang = 'ar') {
  const t = TEXT[n.type]; const data = { type: n.type, notification_id: n.id, ...(n.data || {}) };
  if (!t) return { title: n.title, body: n.body || '', data };
  return { title: t[lang] || t.ar, body: [n.title, n.body].filter(Boolean).join(' — ').slice(0, 300), data };
}

// Delivers one stored notification at most once: the row is claimed atomically before sending.
export async function deliverNotification(cfg, db, id, fetchFn) {
  if (!cfg.firebaseJson) throw Object.assign(new Error('fcm_not_configured'), { status: 503 });
  const claimed = await db.admin.call(`/rest/v1/notifications?id=eq.${id}&pushed_at=is.null`, {
    method: 'PATCH', prefer: 'return=representation', body: { pushed_at: new Date().toISOString() } });
  const n = claimed?.[0];
  if (!n) return { sent: false, reason: 'already_sent_or_missing' };
  const release = () => db.admin.call(`/rest/v1/notifications?id=eq.${id}`, { method: 'PATCH', prefer: 'return=minimal', body: { pushed_at: null } });
  if (!n.user_id) {
    try { await sendPush(cfg, { topic: n.type === 'offer' ? 'offers' : 'all' }, pushPayload(n), fetchFn); } catch (e) { await release(); throw e; }
    return { sent: 'topic' };
  }
  const [tokens, profile] = await Promise.all([
    db.admin.select('device_tokens', `select=token&user_id=eq.${n.user_id}`), db.admin.select('profiles', `select=language&id=eq.${n.user_id}`)]);
  if (!tokens.length) return { sent: false, reason: 'no_token' };
  const payload = pushPayload(n, profile[0]?.language); let sent = 0; let lastError;
  for (const { token } of tokens) {
    try { await sendPush(cfg, { token }, payload, fetchFn); sent += 1; } catch (e) {
      if (e.staleToken) await db.admin.call(`/rest/v1/device_tokens?token=eq.${encodeURIComponent(token)}`, { method: 'DELETE', prefer: 'return=minimal' });
      else lastError = e;
    }
  }
  if (!sent && lastError) { await release(); throw lastError; }
  return { sent };
}
