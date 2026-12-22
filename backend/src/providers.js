import { fail } from './util.js';

// Deep thinking made readers wait 30-90 s. Models before Gemini 3 reject this setting, hence the retry without it.
const THINKS = /^gemini-([3-9]|\d\d|.*latest)/;

async function gemini(cfg, model, { prompt, json, temperature = 0.5 }, fetchFn, signal, low = THINKS.test(model)) {
  const r = await fetchFn(`https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(model)}:generateContent`, {
    method: 'POST', headers: { 'Content-Type': 'application/json', 'x-goog-api-key': cfg.geminiKey }, signal,
    body: JSON.stringify({ contents: [{ role: 'user', parts: [{ text: prompt }] }],
      // Generous ceiling: thinking tokens count against it on current models.
      generationConfig: { temperature, maxOutputTokens: 8192, ...(low ? { thinkingConfig: { thinkingLevel: 'LOW' } } : {}), ...(json ? { responseMimeType: 'application/json', responseSchema: json } : {}) } }),
  });
  if (r.status === 400 && low) return gemini(cfg, model, { prompt, json, temperature }, fetchFn, signal, false);
  if (!r.ok) throw new Error(`gemini ${model} HTTP ${r.status}`);
  const c = (await r.json())?.candidates?.[0];
  return (c?.content?.parts || []).filter((p) => !p.thought).map((p) => p.text || '').join('');
}

async function openaiCompatible(cfg, { prompt, json, temperature = 0.5 }, fetchFn, signal) {
  const r = await fetchFn(`${cfg.openaiBaseUrl}/chat/completions`, {
    method: 'POST', headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${cfg.openaiKey}` }, signal,
    body: JSON.stringify({ model: cfg.openaiModel, temperature, messages: [{ role: 'user', content: prompt }], ...(json ? { response_format: { type: 'json_object' } } : {}) }),
  });
  if (!r.ok) throw new Error(`openai-compatible HTTP ${r.status}`);
  return (await r.json())?.choices?.[0]?.message?.content || '';
}

// The first provider/model to return text wins. The next one starts when the current one fails, or is still silent
// after aiHedgeMs, so one overloaded model does not hold the reader up. The app itself gives up after 75 s.
export async function generate(cfg, input, fetchFn = fetch) {
  const attempts = [
    ...(cfg.geminiKey ? cfg.geminiModels.map((m) => (sig) => gemini(cfg, m, input, fetchFn, sig)) : []),
    ...(cfg.openaiKey && cfg.openaiBaseUrl && cfg.openaiModel ? [(sig) => openaiCompatible(cfg, input, fetchFn, sig)] : []),
  ];
  if (!attempts.length) throw fail(503, 'ai_not_configured');
  const stop = new AbortController(); const deadline = AbortSignal.timeout(65000);
  return new Promise((resolve, reject) => {
    let next = 0, running = 0, done = false, timer;
    const start = async () => {
      clearTimeout(timer);
      if (done || next >= attempts.length || deadline.aborted) return;
      const attempt = attempts[next++]; running++;
      if (next < attempts.length) timer = setTimeout(start, cfg.aiHedgeMs);
      try {
        const out = await attempt(AbortSignal.any([stop.signal, deadline, AbortSignal.timeout(cfg.aiTimeoutMs)]));
        if (!done && out.trim()) { done = true; clearTimeout(timer); resolve(out); stop.abort(); }
      } catch (e) { if (!done) console.warn('ai provider failed:', e.name === 'TimeoutError' ? 'timeout' : e.message); }
      running--;
      if (done) return;
      await start();
      if (!running && !done) { done = true; reject(fail(502, 'ai_upstream_failed')); }
    };
    start();
  });
}
