// Smoke test for the web export (task R.1). Serves nothing itself: start a
// static server first, then run it with Node and Playwright's Chromium.
//
//   python3 -m http.server --directory build/web 8060 &
//   node tools/web_smoke.js http://127.0.0.1:8060/ [screenshot-dir]
//
// It waits for the engine to boot, checks the menu lists missions with a focused
// Start button, starts mission 1 from the keyboard, checks the briefing card
// shows, closes it, checks the room is drawn, walks forward, and fails on any
// failed check, console error or page error. Screenshots go to screenshot-dir.
//
// The game draws into a WebGL canvas, so the checks probe screenshot pixels at
// the 1280x720 layout: mission 1's row (the first one down the menu, so adding
// missions doesn't break this), the focused Start button's light border in it,
// and the briefing card's paper colour. A build with no missions shows "No
// missions found" and focuses Settings, so the first check fails on it.
const { chromium } = require('playwright');
const path = require('path');

const url = process.argv[2] || 'http://127.0.0.1:8060/';
const out = process.argv[3] || '.';

const MENU_ROW_X = 366;                  // in every mission row's left padding
const MENU_START_X = [790, 820];        // Start's left edge, with or without a scroll bar
const CARD_CENTRE = [640, 330];         // middle of the briefing card
const PAPER = [242, 237, 222];          // MissionCard.PAPER
const ROW = [31, 36, 43];               // a mission row's panel
const MENU_BG = [18, 20, 25];           // the menu's background

const failures = [];
function check(ok, what) {
  console.log(`${ok ? 'ok' : 'FAIL'}: ${what}`);
  if (!ok) failures.push(what);
}
function near(rgb, want, tolerance = 12) {
  return rgb.every((v, i) => Math.abs(v - want[i]) <= tolerance);
}

// Reads pixels from a PNG screenshot by drawing it into a 2D canvas in the page.
async function pixels(page, png, points) {
  return page.evaluate(async ({ data, points }) => {
    const img = new Image();
    img.src = 'data:image/png;base64,' + data;
    await img.decode();
    const c = document.createElement('canvas');
    c.width = img.width;
    c.height = img.height;
    const ctx = c.getContext('2d');
    ctx.drawImage(img, 0, 0);
    return points.map(([x, y]) => Array.from(ctx.getImageData(x, y, 1, 1).data.slice(0, 3)));
  }, { data: png.toString('base64'), points });
}

// The y range [top, bottom] of the first mission row down the menu, or null.
async function firstRow(page, png) {
  const ys = Array.from({ length: 720 }, (_, y) => y);
  const column = await pixels(page, png, ys.map((y) => [MENU_ROW_X, y]));
  const top = column.findIndex((c) => near(c, ROW, 3));
  if (top < 0) return null;
  const length = column.slice(top).findIndex((c) => !near(c, ROW, 3));
  return [top, length < 0 ? 719 : top + length - 1];
}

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
  const menu = await page.screenshot({ path: path.join(out, 'web-menu.png') });
  const row = await firstRow(page, menu);
  check(row !== null && row[1] - row[0] > 40, `menu: mission 1's row is listed (y ${row})`);
  if (row !== null) {
    const y = Math.round((row[0] + row[1]) / 2);
    const xs = [];
    for (let x = MENU_START_X[0]; x <= MENU_START_X[1]; x++) xs.push([x, y]);
    const edge = await pixels(page, menu, xs);
    check(edge.some((c) => c.every((v) => v > 170)), `menu: mission 1's Start button has focus (y ${y})`);
  }

  await page.keyboard.press('Enter');          // Start mission 1
  await page.waitForTimeout(4000);
  const briefing = await page.screenshot({ path: path.join(out, 'web-briefing.png') });
  const [card] = await pixels(page, briefing, [CARD_CENTRE]);
  check(near(card, PAPER), `briefing card is showing (centre ${card})`);

  await page.keyboard.press('Enter');          // close the briefing
  await page.waitForTimeout(1500);
  await page.keyboard.down('KeyW');
  await page.waitForTimeout(1000);
  await page.keyboard.up('KeyW');
  await page.waitForTimeout(1000);
  const room = await page.screenshot({ path: path.join(out, 'web-room.png') });
  const [centre] = await pixels(page, room, [CARD_CENTRE]);
  check(![PAPER, ROW, MENU_BG].some((c) => near(centre, c, 6)), `room is drawn after the briefing (centre ${centre})`);
  check(!room.equals(briefing), 'the frame changed after closing the briefing');
  check(errors.length === 0, 'no console errors' + (errors.length ? ':\n' + errors.join('\n') : ''));
  await browser.close();

  if (failures.length > 0) {
    process.exit(1);
  }
  console.log('web smoke test passed');
})().catch((e) => { console.error(e); process.exit(1); });
