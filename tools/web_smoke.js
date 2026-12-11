// Smoke test for the web export (task R.1). Serves nothing itself: start a
// static server first, then run it with Node and Playwright's Chromium.
//
//   python3 -m http.server --directory build/web 8060 &
//   node tools/web_smoke.js http://127.0.0.1:8060/ [screenshot-dir]
//
// It waits for the engine to boot, starts mission 1 from the keyboard (the menu
// focuses its Start button), closes the briefing, walks forward, and fails on
// any console error or page error. Screenshots go to screenshot-dir.
const { chromium } = require('playwright');
const path = require('path');

const url = process.argv[2] || 'http://127.0.0.1:8060/';
const out = process.argv[3] || '.';

(async () => {
  // SwiftShader gives WebGL 2 on machines without a GPU (CI, containers).
  const browser = await chromium.launch({
    args: ['--use-angle=swiftshader', '--enable-unsafe-swiftshader', '--ignore-gpu-blocklist'],
  });
  const page = await browser.newPage({ viewport: { width: 1280, height: 720 } });
  const errors = [];
  page.on('console', (m) => { if (m.type() === 'error') errors.push(m.text()); });
  page.on('pageerror', (e) => errors.push('page error: ' + e.message));

  const started = Date.now();
  await page.goto(url);
  // Godot's HTML shell hides #status once the engine has started.
  await page.waitForSelector('#status', { state: 'hidden', timeout: 120000 });
  console.log(`booted in ${Date.now() - started} ms`);
  await page.waitForTimeout(3000);
  await page.screenshot({ path: path.join(out, 'web-menu.png') });

  await page.keyboard.press('Enter');          // Start mission 1
  await page.waitForTimeout(4000);
  await page.screenshot({ path: path.join(out, 'web-briefing.png') });
  await page.keyboard.press('Enter');          // close the briefing
  await page.waitForTimeout(1500);
  await page.keyboard.down('KeyW');
  await page.waitForTimeout(1000);
  await page.keyboard.up('KeyW');
  await page.waitForTimeout(1000);
  await page.screenshot({ path: path.join(out, 'web-room.png') });
  await browser.close();

  if (errors.length > 0) {
    console.error('console errors:\n' + errors.join('\n'));
    process.exit(1);
  }
  console.log('ok: no console errors');
})().catch((e) => { console.error(e); process.exit(1); });
