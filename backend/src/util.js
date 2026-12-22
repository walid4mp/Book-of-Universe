import { timingSafeEqual, createHash } from 'node:crypto';

export const fail = (status, message, extra) => Object.assign(new Error(message), { status, extra });

export const safeEq = (a, b) => {
  if (!a || !b) return false;
  const h = (v) => createHash('sha256').update(String(v)).digest();
  return timingSafeEqual(h(a), h(b));
};

// Fixed-window limiter with bounded memory.
export function createLimiter(max, windowMs = 60000, maxKeys = 20000) {
  const hits = new Map();
  return (key) => {
    const now = Date.now(); let e = hits.get(key);
    if (!e || now - e.start >= windowMs) {
      if (hits.size >= maxKeys) for (const [k, v] of hits) if (now - v.start >= windowMs || hits.size >= maxKeys) hits.delete(k);
      e = { start: now, n: 0 }; hits.set(key, e);
    }
    e.n += 1; return e.n > max;
  };
}

export function readJson(req, maxBytes = 200000) {
  return new Promise((ok, bad) => {
    const chunks = []; let size = 0; let over = false;
    req.on('data', (c) => { size += c.length; if (size > maxBytes) over = true; else chunks.push(c); if (size > maxBytes * 10) req.destroy(); });
    req.on('error', bad);
    req.on('end', () => {
      if (over) return bad(fail(413, 'too_large'));
      try {
        const v = chunks.length ? JSON.parse(Buffer.concat(chunks).toString('utf8')) : {};
        if (!v || typeof v !== 'object' || Array.isArray(v)) return bad(fail(400, 'bad_json'));
        ok(v);
      } catch { bad(fail(400, 'bad_json')); }
    });
  });
}

export const isUuid = (v) => typeof v === 'string' && /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(v);
export const escapeHtml = (s) => String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]);
