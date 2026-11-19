// Serves build/web and proxies /opl/* to openpowerlifting.org (which sends
// no CORS headers), plus /fetch?url= for roster links (GET only, answered
// only for requests from this machine). Usage: node tool/serve_web.mjs [port]
import http from 'node:http';
import https from 'node:https';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..', 'build', 'web');
const port = Number(process.argv[2] || process.env.PORT || 8790);
const types = {
  '.html': 'text/html; charset=utf-8', '.js': 'text/javascript', '.mjs': 'text/javascript',
  '.json': 'application/json', '.wasm': 'application/wasm', '.png': 'image/png',
  '.otf': 'font/otf', '.ttf': 'font/ttf', '.css': 'text/css', '.ico': 'image/x-icon',
  '.frag': 'application/octet-stream', '.csv': 'text/csv', '.bin': 'application/octet-stream',
};

http.createServer((req, res) => {
  const url = new URL(req.url, `http://localhost:${port}`);
  if (url.pathname.startsWith('/opl/')) {
    const target = `https://www.openpowerlifting.org/${url.pathname.slice(5)}${url.search}`;
    https.get(target, { headers: { 'User-Agent': 'LiftWatch-dev-proxy' } }, (up) => {
      res.writeHead(up.statusCode || 502, { 'Content-Type': up.headers['content-type'] || 'text/plain' });
      up.pipe(res);
    }).on('error', (e) => { res.writeHead(502); res.end(String(e)); });
    return;
  }
  if (url.pathname === '/fetch') {
    const local = ['127.0.0.1', '::1', '::ffff:127.0.0.1'].includes(req.socket.remoteAddress);
    let target;
    try { target = new URL(url.searchParams.get('url') || ''); } catch { target = null; }
    if (!local || req.method !== 'GET' || !target || !['http:', 'https:'].includes(target.protocol)) {
      res.writeHead(400); res.end('bad request'); return;
    }
    fetchText(target, 3, res);
    return;
  }
  let file = path.join(root, decodeURIComponent(url.pathname));
  if (!file.startsWith(root)) { res.writeHead(403); res.end(); return; }
  if (!fs.existsSync(file) || fs.statSync(file).isDirectory()) file = path.join(root, 'index.html');
  res.writeHead(200, { 'Content-Type': types[path.extname(file)] || 'application/octet-stream', 'Cache-Control': 'no-cache' });
  fs.createReadStream(file).pipe(res);
}).listen(port, () => console.log(`LiftWatch web on http://localhost:${port}`));

// Follows up to [hops] redirects; caps the body at 3 MB.
function fetchText(target, hops, res) {
  const lib = target.protocol === 'http:' ? http : https;
  lib.get(target, { headers: { 'User-Agent': 'LiftWatch roster import (dev proxy)' } }, (up) => {
    if (up.statusCode >= 300 && up.statusCode < 400 && up.headers.location && hops > 0) {
      up.resume();
      fetchText(new URL(up.headers.location, target), hops - 1, res);
      return;
    }
    res.writeHead(up.statusCode || 502, { 'Content-Type': up.headers['content-type'] || 'text/plain' });
    let size = 0;
    up.on('data', (chunk) => {
      size += chunk.length;
      if (size > 3e6) { up.destroy(); res.end(); return; }
      res.write(chunk);
    });
    up.on('end', () => res.end());
  }).on('error', (e) => { res.writeHead(502); res.end(String(e)); });
}
