import { fail } from './util.js';

// Thin PostgREST/Storage/Auth client. asUser() keeps the caller's token so RLS decides what is visible.
export function createDb(cfg, fetchFn) {
  const make = (token) => {
    const headers = (extra) => ({ apikey: cfg.serviceKey, Authorization: `Bearer ${token}`, 'Content-Type': 'application/json', ...extra });
    const call = async (path, { method = 'GET', body, prefer, error = 'database_unavailable' } = {}) => {
      const r = await fetchFn(`${cfg.supabaseUrl}${path}`, {
        method, headers: headers(prefer ? { Prefer: prefer } : {}), body: body === undefined ? undefined : JSON.stringify(body), signal: AbortSignal.timeout(20000),
      });
      if (!r.ok) throw fail(503, error);
      if (r.status === 204 || prefer === 'return=minimal') return null;
      return r.json().catch(() => null);
    };
    return {
      call,
      select: (table, query, error) => call(`/rest/v1/${table}?${query}`, { error }),
      rpc: (fn, args = {}, error) => call(`/rest/v1/rpc/${fn}`, { method: 'POST', body: args, error }),
    };
  };
  return { admin: make(cfg.serviceKey), asUser: (token) => make(token) };
}
