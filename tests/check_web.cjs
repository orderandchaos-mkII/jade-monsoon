// Serve build/site on 127.0.0.1:8090 first. Playwright uses a disposable profile.
const assert = require('node:assert/strict');
const { chromium } = require('playwright');
const site = 'http://127.0.0.1:8090/';

async function checkWebStudent(browser, pack) {
  // Run the same WebAssembly binary as the site, with the test scene in an
  // isolated page. Subsequent boot tests use the unmodified release pack.
  const page = await browser.newPage();
  try {
    await page.route('**/play/index.pck*', route => route.fulfill({ path: pack, contentType: 'application/octet-stream' }));
    await page.goto(site + 'play/index.html');
    await page.waitForFunction(() => window.jadeStudentParity, null, { timeout: 60000 });
    const result = JSON.parse(await page.evaluate(() => window.jadeStudentParity));
    assert.ok(!result.error, result.error);
    assert.ok(result.decisions > 0 && result.actions >= result.decisions * 2);
    console.log(`[PASS] Web student matched ${result.decisions} moves and values, ${result.actions} scores (max error ${result.max_error})`);
  } finally {
    await page.close();
  }
}

async function checkBootFailures(browser) {
  const page = await browser.newPage();
  page.setDefaultTimeout(10000);
  // The real engine loader rejects compilation outside the startGame promise.
  // Keep both test responses tiny and isolate this expected error from the live run.
  await page.route('**/play/index.wasm', route => route.fulfill({ contentType: 'application/wasm', body: 'broken' }));
  await page.route('**/play/index.pck*', route => route.fulfill({ body: 'unused' }));
  await page.goto(site);
  await page.locator('#boot-wasm-btn').click();
  await page.locator('#wasm-status-lbl', { hasText: 'BOOT INTERRUPTED' }).waitFor();
  const frame = page.frameLocator('#wasm-viewport iframe');
  assert.match(await frame.locator('#status-err').innerText(), /WebAssembly|wasm/i);
  assert.ok(await frame.getByRole('button', { name: 'RELOAD GAME' }).isVisible());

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
  // This shell has no engine listeners. Replay a tap, a hold and a cancelled
  // gesture in one frame to verify input timing independent of rendering.
  const durations = await page.locator('#canvas').evaluate(canvas => {
    const send = (kind, ms) => {
      const event = new Event(kind);
      Object.defineProperty(event, 'timeStamp', { value: ms });
      Object.defineProperty(event, 'touches', { value: kind === 'touchstart' ? [{}] : [] });
      canvas.dispatchEvent(event);
      return window.jadeTouchDuration;
    };
    send('touchstart', 120);
    const tap = send('touchend', 135);
    send('touchstart', 200);
    const hold = send('touchend', 800);
    send('touchstart', 900);
    send('touchcancel', 920);
    return [tap, hold, send('touchend', 930)];
  });
  assert.deepEqual(durations, [15, 600, -1]);
  await page.close();
}

async function checkRuntimeRecovery(page) {
  const frame = page.frameLocator('#wasm-viewport iframe');
  const status = page.locator('#wasm-status-lbl');
  const canvas = frame.locator('#canvas');
  // Only engine failures should cover an active game.
  await canvas.evaluate(() => window.dispatchEvent(new ErrorEvent('error', { error: new Error('unrelated') })));
  assert.equal(await frame.locator('#status.hidden').count(), 1);
  await canvas.evaluate(() => window.dispatchEvent(new ErrorEvent('error', {
    error: new WebAssembly.RuntimeError('test trap')
  })));
  await status.filter({ hasText: 'GAME INTERRUPTED' }).waitFor();
  assert.equal(await frame.locator('#status-err').innerText(), 'test trap');
  assert.equal(await page.locator('#wasm-status-dot.green').count(), 0);
  await frame.getByRole('button', { name: 'RELOAD GAME' }).click();
  await status.filter({ hasText: /^LIVE/ }).waitFor();
  assert.equal(await frame.locator('#status.hidden').count(), 1);
  assert.equal(await page.locator('#wasm-status-dot.green').count(), 1);
}

async function checkFullscreen(page) {
  const button = page.locator('#wasm-fs-btn');
  const frame = page.locator('#wasm-viewport iframe');
  // After rotation the sticky header can cover the toolbar while the page
  // scrolls. Bring the button to the middle before sending a real click.
  const showToolbar = () => button.evaluate(el => el.scrollIntoView({ block: 'center', behavior: 'instant' }));
  for (const viewport of [{ width: 390, height: 844 }, { width: 844, height: 390 }]) {
    await page.setViewportSize(viewport);
    await showToolbar();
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
  await showToolbar();
  await button.click();
  await page.locator('#wasm-fs-hint').waitFor();
  assert.ok(await button.isVisible() && await button.isEnabled());
}

async function checkShowcase(page) {
  const project = require('node:fs').readFileSync(require.resolve('../project.godot'), 'utf8');
  const version = project.match(/^config\/version="([^"]+)"$/m)[1];
  assert.ok((await page.locator('#wasm-cover .idx-pill').innerText()).includes('V' + version));
  assert.equal(await page.locator('#hero-video source').getAttribute('src'), 'media/jade_monsoon_promo.mp4?v=' + version);
  const cards = require('../data/cards.json').cards;
  assert.equal(await page.locator('.hero-specs .spec-v').last().textContent(), String(cards.length));
  const legend = page.locator('.rarity-scale li');
  assert.equal(await legend.count(), 4);
  for (const [i, rarity] of ['common', 'uncommon', 'rare', 'epic'].entries()) {
    const count = cards.filter(c => c.card_type !== 'hq' && c.rarity === rarity).length;
    assert.equal(await legend.nth(i).textContent(), rarity + ' ' + count);
    assert.equal(await legend.nth(i).locator('i').count(), i + 1);
  }
  const { factions } = require('../data/factions.json');
  const guides = require('../tools/playbook.json').filter(deck => deck.guide);
  assert.equal(guides.length, factions.length);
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
    const grade = panel.locator('.holo-grade');
    assert.equal(await grade.textContent(), card.rarity);
    assert.equal(await grade.locator('i').count(), ['common', 'uncommon', 'rare', 'epic'].indexOf(card.rarity) + 1);
    assert.ok(await grade.isVisible());
    assert.deepEqual(await panel.locator('.stat-pill strong').allTextContents(), [card.attack, card.defense, card.hp].map(String));
    const text = await panel.textContent();
    for (const hq of cards.filter(c => c.card_type === 'hq' && c.faction === faction.id)) assert.ok(text.includes(hq.name));
    const deck = guides.find(d => d.primary_faction === faction.id);
    assert.equal(await panel.locator('.fac-deck h4').textContent(), deck.name);
    const drops = deck.cards.filter(q => cards.find(c => c.id === q.id).subtype === 'supply_drop')
      .reduce((n, q) => n + q.count, 0);
    const supply = await panel.locator('.fac-deck span').textContent();
    assert.ok(supply.includes(drops + ' supply drop'));
    assert.match(supply, /\d+\.\d% to open with one or more/);
    const code = await panel.locator('.fac-deck input').inputValue();
    assert.match(code, /^JM1:/);
    assert.deepEqual(JSON.parse(Buffer.from(code.slice(4), 'base64').toString()), {
      n: deck.name, p: faction.id, f: deck.factions, h: deck.hq_id, b: 200, c: deck.cards,
    });
  }
  await page.keyboard.press('Home');
  assert.equal(await tabs.first().getAttribute('aria-selected'), 'true');
  const featured = page.getByRole('tabpanel');
  const copy = featured.getByRole('button', { name: 'Copy deck code' });
  await page.evaluate(() => Object.defineProperty(navigator, 'clipboard', {
    configurable: true, value: { writeText: async code => { window.copiedDeck = code; } },
  }));
  await copy.click();
  assert.equal(await page.evaluate(() => window.copiedDeck), await featured.locator('.fac-deck input').inputValue());
  assert.match(await featured.locator('.fac-deck [role="status"]').textContent(), /Copied/);
  const starters = require('../data/starter_decks.json').starter_decks.filter(d => d.starter_granted);
  const swaps = page.locator('#starter-swaps');
  await swaps.locator('summary').click();
  const drafts = swaps.locator('.fac-deck');
  assert.equal(await drafts.count(), starters.length + 1);
  const tested = [];
  for (const row of await drafts.all()) {
    await row.getByRole('button', { name: 'Copy deck code' }).click();
    const code = await page.evaluate(() => window.copiedDeck);
    assert.equal(code, await row.locator('input').inputValue());
    const draft = JSON.parse(Buffer.from(code.slice(4), 'base64').toString());
    const original = starters.find(d => d.hq_id === draft.h);
    assert.ok(original);
    assert.deepEqual([draft.p, draft.f, draft.h, draft.b], [original.primary_faction, original.factions, original.hq_id, 200]);
    const delta = new Map(original.cards.map(c => [c.id, -c.count]));
    for (const card of draft.c) delta.set(card.id, (delta.get(card.id) || 0) + card.count);
    const changed = [...delta].filter(([, n]) => n);
    const copies = changed.reduce((total, [, n]) => total + Math.max(0, n), 0);
    assert.equal(changed.reduce((total, [, n]) => total + Math.min(0, n), 0), -copies);
    const description = await row.textContent();
    assert.ok(description.includes(`Up to ${2 * copies} Common shards`));
    tested.push([original.id, copies]);
    if (copies === 1) {
      assert.equal(delta.get('sol_tactic_salvo'), -1);
      assert.equal(delta.get('sol_event_supply'), 1);
    }
    for (const [id, n] of changed) {
      const card = cards.find(c => c.id === id);
      assert.ok(description.includes(card.name));
      if (n > 0) assert.deepEqual([card.rarity, card.subtype], ['common', 'supply_drop']);
    }
    const odds = [...description.matchAll(/(\d+\.\d)%/g)].map(m => Number(m[1]));
    assert.ok(odds.length === 2 && odds[1] > odds[0]);
    if (copies === 1) assert.deepEqual(odds, [18.8, 34.5]);
  }
  assert.deepEqual(tested.sort(), [...starters.map(d => [d.id, 2]), ['starter_solari_noir_dual', 1]].sort());
  await swaps.locator('summary').click();
  await page.evaluate(() => Object.defineProperty(navigator, 'clipboard', {
    configurable: true, value: { writeText: async () => { throw new Error('Clipboard blocked'); } },
  }));
  await copy.click();
  const field = page.getByRole('textbox', { name: /Deck code for/ });
  assert.ok(await field.evaluate(el => el.selectionStart === 0 && el.selectionEnd === el.value.length));
  await page.evaluate(() => { delete navigator.clipboard; });
  const next = page.locator('#stack-next-btn');
  const items = page.locator('#stack-items');
  const combat = page.locator('#combat-demo');
  assert.match(await items.textContent(), /MOVE A SQUAD/);
  await next.click();
  assert.match(await items.textContent(), /\[P\] PASS.*YOU CAN STILL ACT/s);
  await next.click();
  assert.match(await items.textContent(), /\[A\] ALL.*\[P\] END OPERATIONS.*TAKE INITIATIVE/s);
  await next.click();
  assert.match(await items.textContent(), /\[N\] IF NO ORDERS/);
  assert.match(await page.locator('#stack-log').textContent(), /\[P\] END ATTACKS/);
  await next.click();
  assert.equal(await combat.getAttribute('aria-pressed'), 'true');
  await next.click();
  assert.match(await items.textContent(), /ZERO-DAY OVERRIDE.*2\/2\/3/s);
  await next.click();
  assert.equal(await items.locator('.stack-item').count(), 3);
  await next.click();
  assert.match(await items.locator('.countered').textContent(), /ZERO-DAY OVERRIDE/);
  await next.click();
  assert.match(await items.textContent(), /HALLUCINOGENIC MIST/);
  await next.click();
  assert.equal(await page.locator('#orders-demo').getAttribute('aria-pressed'), 'true');
  await combat.click();
  assert.equal(await items.locator('.stack-item').count(), 1);
  await page.locator('#stack-reset-btn').click();
  assert.match(await items.textContent(), /MOVE A SQUAD/);
}

async function run() {
  const browser = await chromium.launch({ args: ['--enable-unsafe-swiftshader', '--use-angle=swiftshader'] });
  try {
    if (process.env.JADE_PARITY_PACK) await checkWebStudent(browser, process.env.JADE_PARITY_PACK);
    await checkBootFailures(browser);
    const page = await browser.newPage({ viewport: { width: 390, height: 844 } });
    page.setDefaultTimeout(60000);
    await page.addInitScript(() => {
      window.addEventListener('jade-menu-ready', () => { window.menuRendered = true; }, { once: true });
    });
    const errors = [];
    page.on('pageerror', error => errors.push(error.message));
    page.on('console', message => {
      if (message.type() === 'error' || /SCRIPT ERROR:|^ERROR:/.test(message.text())) {
        errors.push(message.text());
      }
    });
    await page.goto(site);
    await checkShowcase(page);
    const gameURL = new URL(await page.locator('#open-game').getAttribute('href'), page.url());
    const revision = gameURL.searchParams.get('v');
    assert.match(revision, /^[0-9a-f]{16}$/);
    const packs = [];
    page.on('request', request => {
      const target = new URL(request.url());
      if (target.pathname.endsWith('/index.pck')) packs.push(target.searchParams.get('v'));
    });
    assert.equal(await page.evaluate(() => document.documentElement.scrollWidth), 390);
    await page.locator('#boot-wasm-btn').click();
    const status = page.locator('#wasm-status-lbl', { hasText: /^(LIVE|BOOT INTERRUPTED)/ });
    assert.match(await status.textContent(), /^LIVE/);
    const canvas = page.frameLocator('#wasm-viewport iframe').locator('#canvas');
    assert.equal(await canvas.evaluate(() => window.menuRendered), true);
    assert.equal(await page.locator('#wasm-viewport iframe').getAttribute('src'), gameURL.href);
    assert.deepEqual(packs, [revision]);
    await checkFullscreen(page);
    await checkRuntimeRecovery(page);
    await page.goto(site + 'play/index.html');
    await page.waitForSelector('#status.hidden, #status-err:visible', { state: 'attached' });
    assert.equal(await page.locator('#status-err').textContent(), '');
    assert.equal(await page.evaluate(() => window.menuRendered), true);
    await page.locator('#dismiss').click();
    assert.equal(await page.locator('#orientation').isVisible(), false);
    await page.setViewportSize({ width: 1280, height: 720 });
    await page.waitForFunction(() => document.querySelector('canvas').width >= 1280);
    await page.locator('#canvas').dispatchEvent('webglcontextlost');
    assert.equal(await page.locator('#status-text').innerText(), 'GAME INTERRUPTED');
    assert.match(await page.locator('#status-err').innerText(), /WebGL/);
    assert.ok(await page.getByRole('button', { name: 'RELOAD GAME' }).isVisible());
    assert.deepEqual(errors, []);
    console.log('[PASS] Embedded and standalone game, fullscreen, boot failures, WASM recovery and WebGL loss');
  } finally {
    await browser.close();
  }
}

run().catch(error => {
  console.error(error);
  process.exitCode = 1;
});
