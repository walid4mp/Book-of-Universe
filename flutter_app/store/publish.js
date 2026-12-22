// Sends the bundle and the store listing to Google Play in one edit: either everything is saved or nothing.
// node publish.js app.aab play-closed-draft|play-closed|play-production-draft   (PLAY_SERVICE_ACCOUNT_JSON in the environment)
'use strict';
const { createSign, createHash } = require('node:crypto');
const { readFileSync, readdirSync, existsSync } = require('node:fs');
const { join } = require('node:path');

const PACKAGE = 'com.kawn.library', LANGS = ['ar', 'fr-FR', 'en-US'];
const TARGETS = {
  'play-closed-draft': { track: 'alpha', status: 'draft' }, // shown in the Console, not sent to testers
  'play-closed': { track: 'alpha', status: 'completed' },
  'play-production-draft': { track: 'production', status: 'draft' },
};

/** Texts and pictures of one language, checked against Google Play's limits. */
function listing(dir, lang) {
  const text = (f) => readFileSync(join(dir, lang, f), 'utf8').trim();
  const out = { language: lang, title: text('title.txt'), shortDescription: text('short_description.txt'), fullDescription: text('full_description.txt') };
  for (const [k, max] of [['title', 30], ['shortDescription', 80], ['fullDescription', 4000]]) {
    const n = [...out[k]].length;
    if (!n || n > max) throw new Error(`${lang} ${k}: ${n} characters, allowed 1-${max}`);
  }
  const shots = join(dir, lang, 'images', 'phoneScreenshots');
  const files = readdirSync(shots).filter((f) => /\.(png|jpe?g)$/.test(f)).sort().map((f) => join(shots, f));
  if (files.length < 2 || files.length > 8) throw new Error(`${lang}: ${files.length} screenshots, allowed 2-8`);
  return { listing: out, images: { icon: [join(dir, 'play_store_512.png')], featureGraphic: [join(dir, lang, 'images', 'featureGraphic.png')], phoneScreenshots: files } };
}

async function publish({ aab, target, account, dir = __dirname, notes, api = 'https://androidpublisher.googleapis.com', fetchFn = fetch, log = console.log }) {
  const { track, status } = TARGETS[target] || {};
  if (!track) throw new Error(`Unknown target: ${target}`);
  if (!existsSync(aab)) throw new Error(`No bundle at ${aab}`);
  const langs = LANGS.map((l) => listing(dir, l)); // before anything is sent

  const b64 = (o) => Buffer.from(JSON.stringify(o)).toString('base64url'), now = Math.floor(Date.now() / 1000);
  const claim = `${b64({ alg: 'RS256', typ: 'JWT' })}.${b64({ iss: account.client_email, scope: 'https://www.googleapis.com/auth/androidpublisher', aud: account.token_uri, iat: now, exp: now + 3600 })}`;
  const assertion = `${claim}.${createSign('RSA-SHA256').update(claim).sign(account.private_key, 'base64url')}`;
  const t = await fetchFn(account.token_uri, { method: 'POST', body: new URLSearchParams({ grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion }) });
  if (!t.ok) throw new Error(`Google refused the service account (HTTP ${t.status})`);
  const { access_token } = await t.json();

  const call = async (method, path, body, type) => {
    const r = await fetchFn(`${api}${type ? '/upload' : ''}/androidpublisher/v3/applications/${PACKAGE}/edits${path}${type ? '?uploadType=media' : ''}`, {
      method, headers: { Authorization: `Bearer ${access_token}`, ...(body ? { 'Content-Type': type || 'application/json' } : {}) }, body: body && !type ? JSON.stringify(body) : body,
    });
    const data = await r.json().catch(() => ({}));
    if (!r.ok) throw new Error(`${method} ${path || '/'}: HTTP ${r.status} ${data.error?.message || ''}`);
    return data;
  };

  const { id } = await call('POST', '', {});
  try {
    const bundle = readFileSync(aab);
    const up = await call('POST', `/${id}/bundles`, bundle, 'application/octet-stream');
    if (up.sha256 && up.sha256 !== createHash('sha256').update(bundle).digest('hex')) throw new Error('The bundle was damaged on the way');
    log(`Bundle ${up.versionCode} uploaded`);
    for (const { listing: l, images } of langs) {
      await call('PUT', `/${id}/listings/${l.language}`, l);
      for (const [kind, files] of Object.entries(images)) {
        await call('DELETE', `/${id}/listings/${l.language}/${kind}`);
        for (const f of files) await call('POST', `/${id}/listings/${l.language}/${kind}`, readFileSync(f), f.endsWith('.png') ? 'image/png' : 'image/jpeg');
      }
      log(`Listing ${l.language} ready`);
    }
    await call('PUT', `/${id}/tracks/${track}`, { track, releases: [{ versionCodes: [String(up.versionCode)], status, releaseNotes: notes }] });
    await call('POST', `/${id}:validate`);
    await call('POST', `/${id}:commit`);
    log(`Saved in Google Play: track ${track}, status ${status}`);
    return up.versionCode;
  } catch (e) {
    await call('DELETE', `/${id}`).catch(() => {});
    throw e;
  }
}

module.exports = { publish, listing, LANGS };

if (require.main === module) {
  const json = process.env.PLAY_SERVICE_ACCOUNT_JSON;
  if (!json) { console.error('::error::The secret PLAY_SERVICE_ACCOUNT_JSON is missing, so nothing was sent to Google Play.'); process.exit(1); }
  const notes = LANGS.map((language) => ({ language, text: readFileSync(join(__dirname, language, 'release_notes.txt'), 'utf8').trim() }));
  publish({ aab: process.argv[2], target: process.argv[3], account: JSON.parse(json), notes }).catch((e) => { console.error(`::error::${e.message}`); process.exit(1); });
}
