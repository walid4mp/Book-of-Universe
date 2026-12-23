import test from 'node:test';
import assert from 'node:assert/strict';
import { generateKeyPairSync } from 'node:crypto';
import { mkdtempSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { tmpdir } from 'node:os';
import store from '../../flutter_app/store/publish.js';

const { privateKey } = generateKeyPairSync('rsa', { modulusLength: 2048, privateKeyEncoding: { type: 'pkcs8', format: 'pem' }, publicKeyEncoding: { type: 'spki', format: 'pem' } });
const account = { client_email: 'ci@example.com', private_key: privateKey, token_uri: 'https://oauth.test/token' };
const aab = join(mkdtempSync(join(tmpdir(), 'aab-')), 'app.aab'); writeFileSync(aab, 'bundle');
const play = (failOn, forget) => {
  const calls = []; let saved;
  const fetchFn = async (url, o) => {
    const u = new URL(url), step = `${o.method} ${u.pathname.replace(/.*\/edits/, '')}`;
    if (u.host === 'oauth.test') return { ok: true, status: 200, json: async () => ({ access_token: 't' }) };
    calls.push({ step, body: o.body, upload: u.pathname.startsWith('/upload/') });
    if (failOn && step.includes(failOn)) return { ok: false, status: 403, json: async () => ({ error: { message: 'no access' } }) };
    if (step === 'PUT /e1/tracks/alpha') saved = JSON.parse(o.body);
    const reads = { 'GET /e1/tracks': { tracks: saved && !forget ? [saved] : [] }, 'GET /e1/bundles': { bundles: [{ versionCode: 120 }] }, 'GET /e1/listings': {}, 'POST /e1/bundles': { versionCode: 120 } };
    return { ok: true, status: 200, json: async () => reads[step] || { id: 'e1' } };
  };
  return { calls, fetchFn };
};
const run = (p, target = 'play-closed-draft') => store.publish({ aab, target, account, notes: [], fetchFn: p.fetchFn, log: () => {} });

test('store texts and pictures fit the limits of Google Play', () => { for (const l of store.LANGS) store.listing(new URL('../../flutter_app/store', import.meta.url).pathname, l); });
test('Play: the bundle, three listings and a draft closed-test release are saved together', async () => {
  const p = play(); assert.equal(await run(p), 120);
  assert.equal(p.calls.filter((c) => /PUT .*listings/.test(c.step)).length, 3);
  assert.equal(p.calls.filter((c) => c.upload).length, 1 + 3 * 9);
  const release = JSON.parse(p.calls.find((c) => c.step === 'PUT /e1/tracks/alpha').body).releases[0];
  assert.equal(release.status, 'draft'); assert.deepEqual(release.versionCodes, ['120']);
  const steps = p.calls.map((c) => c.step); assert.equal(steps.indexOf('POST /e1:commit'), steps.indexOf('POST /e1:validate') + 1);
  await assert.rejects(run(play(undefined, true)), /does not show version 120/);
});
test('Play: a refused step discards the edit and never commits', async () => {
  const p = play('tracks'); await assert.rejects(run(p), /HTTP 403 no access/);
  assert.equal(p.calls.at(-1).step, 'DELETE /e1'); assert.ok(!p.calls.some((c) => c.step.includes('commit')));
  await assert.rejects(run(play(), 'play-everyone'), /Unknown target/);
});
test('Play: the status check reads this app only and changes nothing', async () => {
  const p = play(), s = await store.status({ account, fetchFn: async (u, o) => { assert.ok(u.includes('oauth.test') || u.includes('/applications/com.kawn.library/')); return p.fetchFn(u, o); } });
  assert.deepEqual(s.bundles, [120]); assert.deepEqual(s.releases, []);
  assert.deepEqual(p.calls.map((c) => c.step).filter((x) => !x.startsWith('GET')), ['POST ', 'DELETE /e1']);
});
