import { fail } from './util.js';

async function gemini(cfg, model, { prompt, json, temperature = 0.5 }, fetchFn) {
  const r = await fetchFn(`https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(model)}:generateContent`, {
    method: 'POST', headers: { 'Content-Type': 'application/json', 'x-goog-api-key': cfg.geminiKey }, signal: AbortSignal.timeout(cfg.aiTimeoutMs),
    body: JSON.stringify({ contents: [{ role: 'user', parts: [{ text: prompt }] }],
      // Generous ceiling: thinking tokens count against it on current models.
      generationConfig: { temperature, maxOutputTokens: 8192, ...(json ? { responseMimeType: 'application/json', responseSchema: json } : {}) } }),
  });
  if (!r.ok) throw new Error(`gemini ${model} HTTP ${r.status}`);
  const c = (await r.json())?.candidates?.[0];
  return (c?.content?.parts || []).filter((p) => !p.thought).map((p) => p.text || '').join('');
}

async function openaiCompatible(cfg, { prompt, json, temperature = 0.5 }, fetchFn) {
  const r = await fetchFn(`${cfg.openaiBaseUrl}/chat/completions`, {
    method: 'POST', headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${cfg.openaiKey}` }, signal: AbortSignal.timeout(cfg.aiTimeoutMs),
    body: JSON.stringify({ model: cfg.openaiModel, temperature, messages: [{ role: 'user', content: prompt }], ...(json ? { response_format: { type: 'json_object' } } : {}) }),
  });
  if (!r.ok) throw new Error(`openai-compatible HTTP ${r.status}`);
  return (await r.json())?.choices?.[0]?.message?.content || '';
}

// Tries each configured provider/model in order until one returns text.
export async function generate(cfg, input, fetchFn = fetch) {
  const attempts = [
    ...(cfg.geminiKey ? cfg.geminiModels.map((m) => () => gemini(cfg, m, input, fetchFn)) : []),
    ...(cfg.openaiKey && cfg.openaiBaseUrl && cfg.openaiModel ? [() => openaiCompatible(cfg, input, fetchFn)] : []),
  ];
  if (!attempts.length) throw fail(503, 'ai_not_configured');
  const deadline = Date.now() + 80000;
  for (const attempt of attempts) {
    if (Date.now() > deadline) break;
    try { const out = await attempt(); if (out.trim()) return out; } catch (e) { console.warn('ai provider failed:', e.name === 'TimeoutError' ? 'timeout' : e.message); }
  }
  throw fail(502, 'ai_upstream_failed');
}
