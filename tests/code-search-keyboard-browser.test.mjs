import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, mkdirSync } from 'node:fs';
import { resolve, sep } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const root = fileURLToPath(new URL('..', import.meta.url));
const remote = process.env.SPLASHLENS_CODE_SEARCH_BASE;
const origin = remote ? new URL(remote).origin : 'https://splashlens-app.test';
if (remote) assert.ok(new URL(remote).protocol === 'https:' &&
  (new URL(remote).hostname === 'app.splashlens.com' || new URL(remote).hostname.endsWith('.poolens.pages.dev')),
  'Live checks are restricted to SplashLens app deployments');
async function open(t, touch, width, height) {
  const { chromium } = await import(pathToFileURL(process.env.SPLASHLENS_PLAYWRIGHT_PATH).href);
  const browser = await chromium.launch();
  t.after(() => browser.close());
  const context = await browser.newContext({ viewport: { width, height }, hasTouch: touch, isMobile: touch, serviceWorkers: 'block' });
  const page = await context.newPage();
  await page.addInitScript(() => {
    const viewport = new EventTarget();
    Object.assign(viewport, { height: 144, offsetTop: 0 });
    Object.defineProperty(window, 'visualViewport', { configurable: true, value: viewport });
    window.__codeViewport = viewport;
  });
  await page.route('**/*', route => {
    const url = new URL(route.request().url());
    if (url.origin !== origin || url.pathname.startsWith('/api/')) return route.abort();
    if (remote) return route.continue();
    const name = url.pathname === '/' ? 'index.html' : url.pathname.slice(1), file = resolve(root, name);
    if (!file.startsWith(resolve(root) + sep) || !/^(index\.html|manifest\.json|favicon\.svg|js\/|icons\/)/.test(name)) return route.abort();
    try { return route.fulfill({ contentType: /\.m?js$/.test(file) ? 'text/javascript' : /\.html$/.test(file) ? 'text/html' : 'application/json', body: readFileSync(file) }); }
    catch { return route.abort(); }
  });
  await page.goto(origin + '/?store=ios&utm_source=qa');
  await page.waitForFunction(() => typeof installCodeSearchEditingViewport === 'function');
  await page.evaluate(() => { revealSplashLensApp(); hideRolePicker(); showTab('errors'); });
  return page;
}

for (const width of [750, 874]) test(`touch code entry stays clear through keyboard rotation at ${width}px`, { skip: !process.env.SPLASHLENS_PLAYWRIGHT_PATH }, async t => {
  const page = await open(t, true, width, 402);
  const field = page.locator('#error-search');
  await page.evaluate(() => {
    const mask = document.createElement('div');
    mask.id = 'qa-keyboard'; mask.setAttribute('aria-hidden', 'true');
    mask.style.cssText = 'position:fixed;inset:144px 0 0;z-index:25000;background:#333';
    document.body.appendChild(mask);
  });
  await field.fill('E05');
  async function readable(top, bottom) {
    await page.waitForFunction(({ top, bottom }) => {
      const field = document.getElementById('error-search'), r = field.getBoundingClientRect();
      return document.activeElement === field && field.value === 'E05' &&
        document.documentElement.classList.contains('code-search-editing') && r.top >= top && r.bottom <= bottom;
    }, { top, bottom });
    assert.equal(await field.inputValue(), 'E05');
    assert.equal(await page.locator('#app-shell > header').isVisible(), false);
  }
  await readable(0, 144);
  await page.getByRole('button', { name: 'Clear code search', exact: true }).click();
  assert.equal(await field.inputValue(), '');
  assert.equal(await field.evaluate(el => document.activeElement === el), true);
  await field.fill('E05');
  await page.setViewportSize({ width: 402, height: 874 });
  await page.evaluate(() => {
    __codeViewport.offsetTop = 64; __codeViewport.height = 422;
    document.getElementById('qa-keyboard').style.top = '486px';
    __codeViewport.dispatchEvent(new Event('resize'));
  });
  await readable(64, 486);
  await page.setViewportSize({ width, height: 402 });
  await page.evaluate(() => {
    __codeViewport.offsetTop = 0; __codeViewport.height = 144;
    document.getElementById('qa-keyboard').style.top = '144px';
    __codeViewport.dispatchEvent(new Event('resize'));
  });
  await readable(0, 144);
  if (process.env.SPLASHLENS_QA_SCREENSHOTS) {
    mkdirSync(process.env.SPLASHLENS_QA_SCREENSHOTS, { recursive: true });
    await page.screenshot({ path: resolve(process.env.SPLASHLENS_QA_SCREENSHOTS, `code-keyboard-${width}.png`) });
  }
  await page.evaluate(() => document.getElementById('qa-keyboard').remove());
  await page.keyboard.press('Tab');
  await page.waitForFunction(() => !document.documentElement.classList.contains('code-search-editing'));
  assert.equal(await field.inputValue(), 'E05');
  assert.equal(await page.locator('#app-shell > header').isVisible(), true);
  await field.focus();
  await readable(0, 144);
  await page.evaluate(() => showTab('counter'));
  await page.waitForFunction(() => !document.documentElement.classList.contains('code-search-editing'));
  assert.equal(await field.inputValue(), 'E05');
  assert.equal(await page.locator('#app-shell > header').isVisible(), true);
});

test('desktop code focus keeps its normal header and search state', { skip: !process.env.SPLASHLENS_PLAYWRIGHT_PATH }, async t => {
  const page = await open(t, false, 1365, 900);
  await page.locator('#error-search').fill('E05');
  assert.equal(await page.locator('html').evaluate(el => el.classList.contains('code-search-editing')), false);
  assert.equal(await page.locator('#app-shell > header').isVisible(), true);
  assert.equal(await page.locator('#error-search').inputValue(), 'E05');
});
