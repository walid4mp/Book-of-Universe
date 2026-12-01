// التحقق من جلسة Supabase ثم قراءة الأدوار من قاعدة البيانات (لا نثق بما يرسله العميل)
export async function authenticate(req, cfg, fetchFn = fetch) {
  const h = req.headers['authorization'] || '';
  const token = h.startsWith('Bearer ') ? h.slice(7) : '';
  if (!token) return null;
  const r = await fetchFn(`${cfg.supabaseUrl}/auth/v1/user`, {
    headers: { apikey: cfg.serviceKey, Authorization: `Bearer ${token}` },
  });
  if (!r.ok) return null;
  const user = await r.json();
  if (!user?.id) return null;
  const rr = await fetchFn(
    `${cfg.supabaseUrl}/rest/v1/user_roles?select=role&user_id=eq.${encodeURIComponent(user.id)}`,
    { headers: { apikey: cfg.serviceKey, Authorization: `Bearer ${cfg.serviceKey}` } });
  const rows = rr.ok ? await rr.json() : [];
  const pr = await fetchFn(
    `${cfg.supabaseUrl}/rest/v1/profiles?select=status&id=eq.${encodeURIComponent(user.id)}`,
    { headers: { apikey: cfg.serviceKey, Authorization: `Bearer ${cfg.serviceKey}` } });
  const prof = pr.ok ? (await pr.json())[0] : null;
  if (!prof || prof.status !== 'active') return null;
  return { id: user.id, roles: rows.map((x) => x.role) };
}
