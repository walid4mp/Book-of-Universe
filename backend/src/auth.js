// التحقق من جلسة Supabase ثم قراءة الأدوار من قاعدة البيانات (لا نثق بما يرسله العميل)
export async function authenticate(req, cfg, fetchFn = fetch) {
  const h = req.headers['authorization'] || '';
  const token = h.startsWith('Bearer ') ? h.slice(7) : '';
  if (!token) return null;
  const r = await fetchFn(`${cfg.supabaseUrl}/auth/v1/user`, {
    headers: { apikey: cfg.serviceKey, Authorization: `Bearer ${token}` }, signal: AbortSignal.timeout(15000),
  });
  if (!r.ok) return null;
  const user = await r.json();
  if (!user?.id) return null;
  const headers = { apikey: cfg.serviceKey, Authorization: `Bearer ${cfg.serviceKey}` };
  const [rr, pr] = await Promise.all([
    fetchFn(`${cfg.supabaseUrl}/rest/v1/user_roles?select=role&user_id=eq.${encodeURIComponent(user.id)}`, { headers }),
    fetchFn(`${cfg.supabaseUrl}/rest/v1/profiles?select=status&id=eq.${encodeURIComponent(user.id)}`, { headers }),
  ]);
  const rows = rr.ok ? await rr.json() : [];
  const prof = pr.ok ? (await pr.json())[0] : null;
  if (!prof || prof.status !== 'active') return null;
  return { id: user.id, token, roles: rows.map((x) => x.role) };
}
