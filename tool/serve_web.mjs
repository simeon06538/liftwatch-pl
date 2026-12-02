// Serves build/web and proxies /opl/* to openpowerlifting.org (which sends
// no CORS headers), plus /fetch?url= for roster links (GET only).
// Usage: node tool/serve_web.mjs [port]
//
// A developer tool, kept to this machine:
// - listens on 127.0.0.1 only (set HOST=0.0.0.0 to open it to your network,
//   e.g. to try the web build on a phone; the proxies stay local-only);
// - answers only requests addressed to localhost, so a web page cannot reach
//   it through DNS rebinding;
// - refuses proxy requests started by other websites;
// - serves files from build/web and nothing outside it.
import http from 'node:http';
import https from 'node:https';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..', 'build', 'web');
const port = Number(process.argv[2] || process.env.PORT || 8790);
const host = process.env.HOST || '127.0.0.1';
const types = {
  '.html': 'text/html; charset=utf-8', '.js': 'text/javascript', '.mjs': 'text/javascript',
  '.json': 'application/json', '.wasm': 'application/wasm', '.png': 'image/png',
  '.otf': 'font/otf', '.ttf': 'font/ttf', '.css': 'text/css', '.ico': 'image/x-icon',
  '.frag': 'application/octet-stream', '.csv': 'text/csv', '.bin': 'application/octet-stream',
};
const loopback = ['127.0.0.1', '::1', '::ffff:127.0.0.1'];
const localNames = ['localhost', '127.0.0.1', '[::1]'];

function deny(res, code, text) {
  res.writeHead(code, { 'Content-Type': 'text/plain' });
  res.end(text);
}

/** The request came from this machine, addressed to localhost, and not from another site's page. */
function trustedLocal(req) {
  const from = loopback.includes(req.socket.remoteAddress);
  const name = (req.headers.host || '').replace(/:\d+$/, '').toLowerCase();
  const site = req.headers['sec-fetch-site'];
  return from && localNames.includes(name) && (site === undefined || site === 'same-origin' || site === 'none');
}

http.createServer((req, res) => {
  // DNS rebinding: a page on evil.example resolved to 127.0.0.1 still sends
  // Host: evil.example. (Skipped when HOST opens the server to the network.)
  const name = (req.headers.host || '').replace(/:\d+$/, '').toLowerCase();
  const localOnly = host === '127.0.0.1' || host === 'localhost';
  if (localOnly && !localNames.includes(name)) return deny(res, 403, 'forbidden');
  let url;
  try {
    url = new URL(req.url, `http://localhost:${port}`);
  } catch {
    return deny(res, 400, 'bad request');
  }
  if (url.pathname.startsWith('/opl/')) {
    if (!trustedLocal(req) || req.method !== 'GET') return deny(res, 403, 'forbidden');
    const target = `https://www.openpowerlifting.org/${url.pathname.slice(5)}${url.search}`;
    https.get(target, { headers: { 'User-Agent': 'LiftWatch-dev-proxy' } }, (up) => {
      res.writeHead(up.statusCode || 502, { 'Content-Type': up.headers['content-type'] || 'text/plain' });
      up.pipe(res);
    }).on('error', () => deny(res, 502, 'upstream error'));
    return;
  }
  if (url.pathname === '/fetch') {
    let target;
    try { target = new URL(url.searchParams.get('url') || ''); } catch { target = null; }
    if (!trustedLocal(req) || req.method !== 'GET' || !target || !['http:', 'https:'].includes(target.protocol)) {
      return deny(res, 400, 'bad request');
    }
    fetchText(target, 3, res);
    return;
  }
  let rel;
  try {
    rel = decodeURIComponent(url.pathname);
  } catch {
    return deny(res, 400, 'bad request'); // malformed %-escape
  }
  let file = path.resolve(root, '.' + path.sep + rel);
  if (file !== root && !file.startsWith(root + path.sep)) return deny(res, 403, 'forbidden');
  if (!fs.existsSync(file) || fs.statSync(file).isDirectory()) file = path.join(root, 'index.html');
  const stream = fs.createReadStream(file);
  stream.on('error', () => deny(res, 404, 'not found (run flutter build web first)'));
  stream.on('open', () => {
    res.writeHead(200, { 'Content-Type': types[path.extname(file)] || 'application/octet-stream', 'Cache-Control': 'no-cache' });
    stream.pipe(res);
  });
}).listen(port, host, () => console.log(`LiftWatch web on http://localhost:${port}`));

// Follows up to [hops] redirects; caps the body at 3 MB.
function fetchText(target, hops, res) {
  const lib = target.protocol === 'http:' ? http : https;
  lib.get(target, { headers: { 'User-Agent': 'LiftWatch roster import (dev proxy)' } }, (up) => {
    if (up.statusCode >= 300 && up.statusCode < 400 && up.headers.location && hops > 0) {
      up.resume();
      let next;
      try { next = new URL(up.headers.location, target); } catch { return deny(res, 502, 'bad redirect'); }
      if (!['http:', 'https:'].includes(next.protocol)) return deny(res, 502, 'bad redirect');
      fetchText(next, hops - 1, res);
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
  }).on('error', () => { if (!res.headersSent) deny(res, 502, 'upstream error'); else res.end(); });
}
