const { chromium } = require(process.env.PLAYWRIGHT_DIR || 'playwright'); // npm i -D playwright, or set PLAYWRIGHT_DIR to a Playwright install
const fs = require('fs');
(async () => {
  const mp4 = process.argv[2];
  const browser = await chromium.launch({ channel: 'chrome' });
  const page = await browser.newPage();
  const buf = fs.readFileSync(mp4);
  await page.route('http://localhost:9912/**', (r) => {
    if (new URL(r.request().url()).pathname !== '/v.mp4') return r.fulfill({ body: '<!doctype html><body></body>', contentType: 'text/html' });
    const range = r.request().headers()['range'];
    if (!range) return r.fulfill({ body: buf, contentType: 'video/mp4', headers: { 'Accept-Ranges': 'bytes' } });
    const [a, b] = range.replace('bytes=', '').split('-');
    const start = Number(a), end = b ? Number(b) : buf.length - 1;
    return r.fulfill({ status: 206, body: buf.subarray(start, end + 1), contentType: 'video/mp4',
      headers: { 'Accept-Ranges': 'bytes', 'Content-Range': `bytes ${start}-${end}/${buf.length}` } });
  });
  await page.goto('http://localhost:9912/');
  const info = await page.evaluate(async () => {
    const v = document.createElement('video'); v.muted = true; v.src = '/v.mp4'; document.body.appendChild(v);
    await new Promise((res, rej) => { v.onloadedmetadata = res; v.onerror = () => rej(new Error('decode error ' + (v.error && v.error.code))); });
    const duration = v.duration;
    v.currentTime = 10;
    await new Promise((res) => { v.onseeked = res; });
    await v.play(); await new Promise((r) => setTimeout(r, 600)); v.pause();
    return { duration, w: v.videoWidth, h: v.videoHeight, t: v.currentTime, frames: v.getVideoPlaybackQuality().totalVideoFrames };
  });
  console.log(JSON.stringify(info));
  await browser.close();
})().catch((e) => { console.error('ERR', e.message); process.exit(1); });
