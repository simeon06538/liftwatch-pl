// Records ~17 s of LiftWatch (web build) as WebM at 750x1624.
const { chromium } = require(process.env.PLAYWRIGHT_DIR || 'playwright'); // npm i -D playwright, or set PLAYWRIGHT_DIR to a Playwright install
const fs = require('fs');
(async () => {
  const outDir = process.argv[2];
  const browser = await chromium.launch();
  const context = await browser.newContext({
    viewport: { width: 750, height: 1624 }, deviceScaleFactor: 1,
    recordVideo: { dir: outDir, size: { width: 750, height: 1624 } },
  });
  const page = await context.newPage();
  const t0 = Date.now();
  await page.goto('http://localhost:8790/?demo=1&speed=1.6&zoom=2', { waitUntil: 'load' });
  await page.waitForSelector('flutter-view, flt-glass-pane', { timeout: 30000 });
  await page.waitForTimeout(3500);
  // Turn on Flutter semantics so buttons can be found by name.
  await page.waitForTimeout(300);
  const ready = (Date.now() - t0) / 1000;
  async function tap(name, fx, fy) {
    const loc = page.getByRole('button', { name, exact: false }).first();
    let box = null;
    try { box = await loc.boundingBox({ timeout: 1000 }); } catch (_) {}
    const x = box ? box.x + box.width / 2 : fx, y = box ? box.y + box.height / 2 : fy;
    await page.mouse.click(x, y);
    return { name, x, y, found: !!box };
  }
  const log = [];
  await page.waitForTimeout(6500);                 // Live tab: attempts + lights
  await page.mouse.click(412, 1544); await page.waitForTimeout(250); await page.mouse.click(412, 1544); log.push('watch');        // Watch tab (nav bar)
  await page.waitForTimeout(4000);
  await page.mouse.click(480, 82); log.push('lock');
  await page.waitForTimeout(3600);
  await page.mouse.click(650, 46); log.push('android');
  await page.waitForTimeout(3200);
  const end = (Date.now() - t0) / 1000;
  const video = page.video();
  await context.close();
  const file = await video.path();
  await browser.close();
  fs.writeFileSync(outDir + '/meta.json', JSON.stringify({ file, ready, end, log }, null, 1));
  console.log(JSON.stringify({ file, ready, end, log }));
})();
