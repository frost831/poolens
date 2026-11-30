import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import vm from 'node:vm';

const source = readFileSync(new URL('../js/app.js', import.meta.url), 'utf8');
function fn(name) {
  const match = source.match(new RegExp(`^(?:async )?function ${name}\\([^]*?^}`, 'm'));
  assert.ok(match, name);
  return match[0];
}
function fixture() {
  const sheets = [], requests = [], opened = [], events = [];
  let decide, encoded = 0;
  const captureAndAnalyze = () => {};
  const context = vm.createContext({
    captureAndAnalyze,
    openSplashLensSheet: config => { sheets.push(config); return new Promise(resolve => { decide = resolve; }); },
    document: { getElementById: () => null },
    window: { open: (...args) => opened.push(args) },
    trackSplashLensEvent: (...args) => events.push(args),
    getLanguageHeaders: () => ({}), getScanEntitlementToken: () => '',
    getPartSnapRecoveryContext: () => null, getSplashLensIdentityProfile: () => ({}),
    getFieldSaveAccount: () => ({}), localStorage: { getItem: () => '' },
    FREE_PROFILE_TOKEN_KEY: 'profile', ACCOUNT_TOKEN_KEY: 'account',
    getSplashLensRole: () => 'tech', getScanClientId: () => 'qa', getStoreShellMode: () => 'ios',
    withLanguageMetadata: value => value, getPartSnapEvidenceSummary: () => ({ complete: true }),
    fetchSplashLensWithTimeout: async (url, options) => {
      requests.push({ url, options });
      return { ok: false, status: 503, json: async () => ({ error: 'QA response after the transmission boundary' }) };
    },
    trackPartSnapResultFailure() {}, showCaptureWithManualEntry() {},
  });
  vm.runInContext(['requestAIScanSharingConsent', 'callAIScan'].map(fn).join('\n'), context);
  const canvas = { toDataURL: () => { encoded++; return 'data:image/jpeg;base64,AA=='; } };
  return { context, canvas, sheets, requests, opened, events, decide: value => decide(value), encoded: () => encoded };
}

for (const mode of ['parts_snap', 'error_code', 'test_strip']) {
  test(`${mode}: no image encoding or request before agreement; declining sends nothing`, async () => {
    const f = fixture(), status = {};
    const pending = f.context.callAIScan(f.canvas, mode, { innerHTML: 'existing result' }, status);
    assert.equal(f.sheets.length, 1);
    assert.equal(f.encoded(), 0);
    assert.equal(f.requests.length, 0);
    f.decide(null);
    await pending;
    assert.equal(f.encoded(), 0);
    assert.equal(f.requests.length, 0);
    assert.equal(f.events.length, 0);
    assert.match(status.textContent, /NOT SENT TO AI/);
  });

  test(`${mode}: affirmative choice permits exactly one existing scan request`, async () => {
    const f = fixture();
    const pending = f.context.callAIScan(f.canvas, mode, {}, {});
    f.decide({});
    await pending;
    assert.equal(f.encoded(), 1);
    assert.equal(f.requests.length, 1);
    assert.equal(f.requests[0].url, '/api/scan');
    const body = JSON.parse(f.requests[0].options.body);
    assert.equal(body.mode, mode);
    assert.equal(body.image, 'AA==');
  });
}

test('privacy reading does not grant permission, and later task changes invalidate an old agreement', async () => {
  const f = fixture();
  const pending = f.context.callAIScan(f.canvas, 'parts_snap', {}, {});
  const config = f.sheets[0];
  assert.match(config.body, /Cloudflare to Anthropic/);
  assert.match(config.body, /customer private information/);
  assert.equal(config.primaryLabel, 'Agree and analyze');
  config.onAction();
  assert.deepEqual(f.opened[0], ['https://app.splashlens.com/privacy.html', '_blank', 'noopener,noreferrer']);
  assert.equal(f.requests.length, 0);
  f.context.captureAndAnalyze.generation = 1;
  f.decide({});
  await pending;
  assert.equal(f.encoded(), 0);
  assert.equal(f.requests.length, 0);
});

test('every scan asks again; no previous agreement is silently reused', async () => {
  const f = fixture();
  let pending = f.context.callAIScan(f.canvas, 'parts_snap', {}, {});
  f.decide({}); await pending;
  pending = f.context.callAIScan(f.canvas, 'parts_snap', {}, {});
  assert.equal(f.sheets.length, 2);
  assert.equal(f.requests.length, 1);
  f.decide(null); await pending;
  assert.equal(f.requests.length, 1);
});

test('the named recipient agrees with the deployed scanner implementation and public policy', () => {
  const backend = readFileSync(new URL('../functions/api/scan.js', import.meta.url), 'utf8');
  const privacy = readFileSync(new URL('../privacy.html', import.meta.url), 'utf8');
  assert.match(backend, /const CLAUDE_API = 'https:\/\/api\.anthropic\.com\/v1\/messages'/);
  assert.match(privacy, /Anthropic/);
  assert.match(fn('requestAIScanSharingConsent'), /Cloudflare to Anthropic/);
});
