// Serve build/site on 127.0.0.1:8090 first. Playwright uses a disposable profile.
const assert = require('node:assert/strict');
const { chromium } = require('playwright');
const site = 'http://127.0.0.1:8090/';

async function checkBootFailures(browser) {
  const page = await browser.newPage();
  page.setDefaultTimeout(10000);
  // The real engine loader rejects compilation outside the startGame promise.
  // Keep both test responses tiny and isolate this expected error from the live run.
  await page.route('**/play/index.wasm', route => route.fulfill({ contentType: 'application/wasm', body: 'broken' }));
  await page.route('**/play/index.pck', route => route.fulfill({ body: 'unused' }));
  await page.goto(site);
  await page.locator('#boot-wasm-btn').click();
  await page.locator('#wasm-status-lbl', { hasText: 'BOOT INTERRUPTED' }).waitFor();
  const frame = page.frameLocator('#wasm-viewport iframe');
  assert.match(await frame.locator('#status-err').innerText(), /WebAssembly|wasm/i);

  // Run the real engine with the truncated resource pack. It exits with code
  // zero and can resolve startGame() before the exit handler runs.
  await page.unroute('**/play/index.wasm');
  page.setDefaultTimeout(60000);
  await page.goto(site);
  await page.evaluate(() => {
    window.bootMessages = [];
    window.addEventListener('message', event => {
      if (event.origin === location.origin && /^jade-/.test(event.data)) window.bootMessages.push(event.data);
    });
  });
  await page.locator('#boot-wasm-btn').click();
  await page.locator('#wasm-status-lbl', { hasText: 'BOOT INTERRUPTED' }).waitFor();
  assert.match(await frame.locator('#status-err').innerText(), /game data/);
  assert.deepEqual(await page.evaluate(() => window.bootMessages), ['jade-boot-failed']);

  await page.addInitScript(() => { window.WebAssembly = undefined; });
  await page.goto(site + 'play/index.html');
  assert.equal(await page.locator('#status-text').innerText(), 'BOOT INTERRUPTED');
  assert.match(await page.locator('#status-err').innerText(), /WebAssembly is not available/);
  await page.close();
}

async function checkFullscreen(page) {
  const button = page.locator('#wasm-fs-btn');
  const frame = page.locator('#wasm-viewport iframe');
  for (const viewport of [{ width: 390, height: 844 }, { width: 844, height: 390 }]) {
    await page.setViewportSize(viewport);
    await button.click();
    await page.locator('.wasm-shell:fullscreen #wasm-fs-btn', { hasText: 'EXIT FULLSCREEN' }).waitFor();
    const bounds = await frame.boundingBox();
    const toggle = await button.boundingBox();
    assert.ok(toggle.y >= 0 && toggle.y + toggle.height <= bounds.y);
    assert.ok(toggle.x >= 0 && toggle.x + toggle.width <= viewport.width);
    assert.equal(bounds.width, viewport.width);
    assert.ok(bounds.height >= viewport.height * 0.8);
    await button.click();
    // Chromium clears fullscreenElement before the change event has restored
    // the toolbar. Wait for the visible button before resizing the window.
    await page.locator('#wasm-fs-btn:enabled', { hasText: /^⛶ FULLSCREEN$/ }).waitFor();
    assert.equal(await page.evaluate(() => !!document.fullscreenElement), false);
  }
  await page.setViewportSize({ width: 390, height: 844 });
  await page.locator('.wasm-shell').evaluate(shell => {
    shell.requestFullscreen = () => Promise.reject(new Error('Fullscreen denied'));
  });
  await button.click();
  await page.locator('#wasm-fs-hint').waitFor();
  assert.ok(await button.isVisible() && await button.isEnabled());
}

async function checkShowcase(page) {
  const cards = require('../data/cards.json').cards;
  const { factions } = require('../data/factions.json');
  const tabs = page.getByRole('tab');
  assert.equal(await tabs.count(), factions.length);
  await tabs.first().focus();
  for (const [i, faction] of factions.entries()) {
    if (i) await page.keyboard.press('ArrowRight');
    assert.equal(await tabs.nth(i).getAttribute('aria-selected'), 'true');
    const panel = page.getByRole('tabpanel');
    const src = await panel.locator('.holo-fg').getAttribute('src');
    const card = cards.find(c => src.endsWith('/' + c.id + '_fg.webp') && c.faction === faction.id);
    assert.ok(card);
    assert.deepEqual(await panel.locator('.stat-pill strong').allTextContents(), [card.attack, card.defense, card.hp].map(String));
    const text = await panel.textContent();
    for (const hq of cards.filter(c => c.card_type === 'hq' && c.faction === faction.id)) assert.ok(text.includes(hq.name));
  }
  await page.keyboard.press('Home');
  assert.equal(await tabs.first().getAttribute('aria-selected'), 'true');
  await page.locator('#stack-next-btn').click();
  assert.match(await page.locator('#stack-items').textContent(), /2\/2\/3/);
  await page.locator('#stack-reset-btn').click();
  assert.equal(await page.locator('.stack-item').count(), 1);
}

async function run() {
  const browser = await chromium.launch({ args: ['--enable-unsafe-swiftshader', '--use-angle=swiftshader'] });
  try {
    await checkBootFailures(browser);
    const page = await browser.newPage({ viewport: { width: 390, height: 844 } });
    page.setDefaultTimeout(60000);
    const errors = [];
    page.on('pageerror', error => errors.push(error.message));
    page.on('console', message => {
      if (message.type() === 'error' || /SCRIPT ERROR:|^ERROR:/.test(message.text())) {
        errors.push(message.text());
      }
    });
    await page.goto(site);
    await checkShowcase(page);
    assert.equal(await page.evaluate(() => document.documentElement.scrollWidth), 390);
    await page.locator('#boot-wasm-btn').click();
    const status = page.locator('#wasm-status-lbl', { hasText: /^(LIVE|BOOT INTERRUPTED)/ });
    assert.match(await status.textContent(), /^LIVE/);
    await checkFullscreen(page);
    await page.goto(site + 'play/index.html');
    await page.waitForSelector('#status.hidden, #status-err:visible', { state: 'attached' });
    assert.equal(await page.locator('#status-err').textContent(), '');
    await page.locator('#dismiss').click();
    assert.equal(await page.locator('#orientation').isVisible(), false);
    await page.setViewportSize({ width: 1280, height: 720 });
    await page.waitForFunction(() => document.querySelector('canvas').width >= 1280);
    assert.deepEqual(errors, []);
    console.log('[PASS] Embedded and standalone game, fullscreen, unavailable WebAssembly and corrupt WASM/PCK');
  } finally {
    await browser.close();
  }
}

run().catch(error => {
  console.error(error);
  process.exitCode = 1;
});
