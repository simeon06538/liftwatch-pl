// WebM -> H.264 (WebCodecs in Google Chrome) -> MP4 via mux.cjs. Also saves check frames.
const { chromium } = require(process.env.PLAYWRIGHT_DIR || 'playwright'); // npm i -D playwright, or set PLAYWRIGHT_DIR to a Playwright install
const fs = require('fs');
const path = require('path');
const { mux } = require('./mux.cjs');

(async () => {
  const [webm, out, startS, endS, framesDir] = process.argv.slice(2);
  const start = Number(startS);
  const end = Number(endS);
  const browser = await chromium.launch({ channel: 'chrome' });
  const page = await browser.newPage();
  await page.route('http://localhost:9911/**', (route) => {
    const u = new URL(route.request().url());
    if (u.pathname === '/in.webm') {
      return route.fulfill({ body: fs.readFileSync(webm), contentType: 'video/webm' });
    }
    return route.fulfill({ body: '<!doctype html><body style="margin:0;background:#000"></body>', contentType: 'text/html' });
  });
  await page.goto('http://localhost:9911/index.html');
  const res = await page.evaluate(async ({ start, end }) => {
    const W = 750;
    const H = 1624;
    const codecs = ['avc1.42e028', 'avc1.4d0028', 'avc1.640028', 'avc1.42e032', 'avc1.640032'];
    let config = null;
    for (const codec of codecs) {
      const c = { codec, width: W, height: H, bitrate: 6000000, framerate: 25, avc: { format: 'avc' } };
      try {
        if ((await VideoEncoder.isConfigSupported(c)).supported) { config = c; break; }
      } catch (_) {}
    }
    if (!config) return { error: 'no supported H.264 encoder config' };
    const chunks = [];
    const errors = [];
    let desc = null;
    const enc = new VideoEncoder({
      output: (chunk, meta) => {
        if (!desc && meta && meta.decoderConfig && meta.decoderConfig.description) {
          desc = new Uint8Array(meta.decoderConfig.description);
        }
        const b = new Uint8Array(chunk.byteLength);
        chunk.copyTo(b);
        let s = '';
        for (let i = 0; i < b.length; i += 0x8000) s += String.fromCharCode.apply(null, b.subarray(i, i + 0x8000));
        chunks.push({ ts: chunk.timestamp, key: chunk.type === 'key', b64: btoa(s) });
      },
      error: (e) => errors.push(String(e)),
    });
    enc.configure(config);
    const v = document.createElement('video');
    v.muted = true;
    v.playsInline = true;
    v.src = '/in.webm';
    document.body.appendChild(v);
    const canvas = document.createElement('canvas');
    canvas.width = W / 2;
    canvas.height = H / 2;
    const marks = [1.5, 5, 8.5, 12.5, 16].map((m) => start + m);
    const shots = [];
    let n = 0;
    let lastT = -1;
    await new Promise((resolve, reject) => {
      v.onerror = () => reject(new Error('video error'));
      const onFrame = (now, md) => {
        const t = md.mediaTime;
        if (t >= start && t <= end && t > lastT) {
          lastT = t;
          const f = new VideoFrame(v, { timestamp: Math.round((t - start) * 1e6) });
          enc.encode(f, { keyFrame: n % 50 === 0 });
          f.close();
          n++;
          while (marks.length && t >= marks[0]) {
            marks.shift();
            canvas.getContext('2d').drawImage(v, 0, 0, canvas.width, canvas.height);
            shots.push({ t: t - start, url: canvas.toDataURL('image/jpeg', 0.75) });
          }
        }
        if (t > end || v.ended) resolve();
        else v.requestVideoFrameCallback(onFrame);
      };
      v.onended = () => resolve();
      v.requestVideoFrameCallback(onFrame);
      v.play().catch(reject);
    });
    await enc.flush();
    let ds = '';
    if (desc) for (const x of desc) ds += String.fromCharCode(x);
    return { codec: config.codec, frames: n, chunks, desc: btoa(ds), errors, shots, videoW: v.videoWidth, videoH: v.videoHeight };
  }, { start, end });
  await browser.close();
  if (res.error) throw new Error(res.error);
  const samples = res.chunks.map((c) => ({ data: Buffer.from(c.b64, 'base64'), pts: c.ts, key: c.key }));
  const monotonic = samples.every((s, i) => i === 0 || s.pts > samples[i - 1].pts);
  const { buffer, durationMs, frames } = mux({ width: 750, height: 1624, avcC: Buffer.from(res.desc, 'base64'), samples });
  fs.writeFileSync(out, buffer);
  fs.mkdirSync(framesDir, { recursive: true });
  res.shots.forEach((s, i) => {
    fs.writeFileSync(path.join(framesDir, `frame${i}_${s.t.toFixed(1)}s.jpg`), Buffer.from(s.url.split(',')[1], 'base64'));
  });
  console.log(JSON.stringify({ codec: res.codec, frames, durationMs, bytes: buffer.length, monotonic, firstKey: samples[0] && samples[0].key, errors: res.errors, src: [res.videoW, res.videoH] }));
})().catch((e) => { console.error(e); process.exit(1); });
