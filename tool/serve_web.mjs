// Serves build/web and proxies /opl/* to openpowerlifting.org
// (which sends no CORS headers). Usage: node tool/serve_web.mjs [port]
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
  let file = path.join(root, decodeURIComponent(url.pathname));
  if (!file.startsWith(root)) { res.writeHead(403); res.end(); return; }
  if (!fs.existsSync(file) || fs.statSync(file).isDirectory()) file = path.join(root, 'index.html');
  res.writeHead(200, { 'Content-Type': types[path.extname(file)] || 'application/octet-stream', 'Cache-Control': 'no-cache' });
  fs.createReadStream(file).pipe(res);
}).listen(port, () => console.log(`LiftWatch web on http://localhost:${port}`));
