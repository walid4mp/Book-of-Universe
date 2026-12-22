const list = (v) => (v || '').split(',').map((s) => s.trim()).filter(Boolean);

export function loadConfig(env = process.env) {
  // GEMINI_API_KEY is optional when another AI provider is configured.
  const required = ['SUPABASE_URL', 'SUPABASE_SERVICE_ROLE_KEY', ...(env.OPENAI_COMPAT_API_KEY ? [] : ['GEMINI_API_KEY']), 'WEBHOOK_SECRET'];
  const missing = required.filter((k) => !env[k]);
  return {
    missing,
    port: Number(env.PORT || 3000),
    supabaseUrl: (env.SUPABASE_URL || '').replace(/\/$/, ''),
    serviceKey: env.SUPABASE_SERVICE_ROLE_KEY,
    geminiKey: env.GEMINI_API_KEY || '',
    // Tried in order. gemini-2.0-flash (the previous default) was shut down by Google.
    geminiModels: [...new Set([...list(env.GEMINI_MODEL).filter((m) => m !== 'gemini-2.0-flash'), 'gemini-3.8-flash', 'gemini-flash-latest', 'gemini-flash-lite-latest'])],
    openaiKey: env.OPENAI_COMPAT_API_KEY || '',
    openaiBaseUrl: (env.OPENAI_COMPAT_BASE_URL || '').replace(/\/$/, ''),
    openaiModel: env.OPENAI_COMPAT_MODEL || '',
    aiTimeoutMs: Number(env.AI_TIMEOUT_MS || 45000),
    aiHedgeMs: Number(env.AI_HEDGE_MS || 12000),
    webhookSecret: env.WEBHOOK_SECRET,
    playWebhookSecret: env.PLAY_WEBHOOK_SECRET || '',
    firebaseJson: env.FIREBASE_SERVICE_ACCOUNT_JSON || '',
    googlePlayServiceAccount: env.GOOGLE_PLAY_SERVICE_ACCOUNT_JSON || '',
    androidPackageName: env.ANDROID_PACKAGE_NAME || 'com.kawn.library',
    androidCertSha256: list(env.ANDROID_CERT_SHA256),
    supportEmail: env.SUPPORT_EMAIL || '',
    allowedOrigin: env.ALLOWED_ORIGIN || '*',
    ipLimitPerMinute: Number(env.IP_LIMIT_PER_MINUTE || 120),
  };
}
