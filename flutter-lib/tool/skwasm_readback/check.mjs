// Runs the read-back loop of main.dart in a headless Chrome and fails when a frame reached the
// screen at a read-back's size, or a read-back came out at another size than its image's.
//
//   node tool/skwasm_readback/check.mjs <build dir> [seconds=8] [reads=3]
//
// HEADLESS_SHELL names the browser: chrome-headless-shell or Chrome for Testing, never a system
// Chrome. The page is served cross-origin isolated (COOP/COEP), as the Evolve web server does, so
// Skwasm runs multi-threaded.
import { spawn } from 'node:child_process';
import { mkdtempSync, readFileSync, rmSync, statSync } from 'node:fs';
import { createServer } from 'node:http';
import { tmpdir } from 'node:os';
import { extname, join, normalize } from 'node:path';

const [root, seconds = '8', reads = '3'] = process.argv.slice(2);
const shell = process.env.HEADLESS_SHELL;
if (!root || !shell) {
  console.error('usage: HEADLESS_SHELL=<chrome-headless-shell> node check.mjs <build dir> [seconds] [reads]');
  process.exit(2);
}

const types = { '.html': 'text/html', '.js': 'text/javascript', '.mjs': 'text/javascript', '.wasm': 'application/wasm',
  '.json': 'application/json', '.otf': 'font/otf', '.ttf': 'font/ttf', '.png': 'image/png' };
const server = createServer((req, res) => {
  let path = normalize(decodeURIComponent(new URL(req.url, 'http://x').pathname)).replace(/^(\.\.[/\\])+/, '');
  let file = join(root, path);
  try { if (statSync(file).isDirectory()) file = join(file, 'index.html'); } catch {}
  try {
    const body = readFileSync(file);
    res.writeHead(200, { 'Content-Type': types[extname(file)] ?? 'application/octet-stream',
      'Cross-Origin-Opener-Policy': 'same-origin', 'Cross-Origin-Embedder-Policy': 'require-corp' });
    res.end(body);
  } catch {
    res.writeHead(404).end();
  }
});
await new Promise((r) => server.listen(0, '127.0.0.1', r));
const url = `http://127.0.0.1:${server.address().port}/?reads=${reads}`;

const debugPort = 9300 + Math.floor(Math.random() * 500);
const profile = mkdtempSync(join(tmpdir(), 'skwasm-readback-'));
const chrome = spawn(shell, [`--remote-debugging-port=${debugPort}`, `--user-data-dir=${profile}`,
  '--window-size=800,600', '--enable-unsafe-swiftshader', '--no-first-run', 'about:blank'], { stdio: 'ignore' });
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const done = (code) => { chrome.kill(); server.close(); rmSync(profile, { recursive: true, force: true }); process.exit(code); };

let target;
for (let i = 0; i < 50 && !target; i++) {
  await sleep(200);
  try { target = (await (await fetch(`http://127.0.0.1:${debugPort}/json`)).json()).find((t) => t.type === 'page'); } catch {}
}
if (!target) { console.error('the browser did not start'); done(2); }
const ws = new WebSocket(target.webSocketDebuggerUrl);
await new Promise((r) => ws.addEventListener('open', r));
let id = 0;
const pending = new Map();
ws.addEventListener('message', (e) => {
  const m = JSON.parse(e.data);
  if (m.id && pending.has(m.id)) { pending.get(m.id)(m); pending.delete(m.id); }
});
const send = (method, params = {}) => new Promise((r) => { const i = ++id; pending.set(i, r); ws.send(JSON.stringify({ id: i, method, params })); });
const evaluate = async (expression) => (await send('Runtime.evaluate', { expression, returnByValue: true })).result.result.value;

// Every frame Skwasm shows goes through transferFromImageBitmap on a view canvas; one narrower than
// half the view was rasterised at a read-back's size and leaves the view blank.
const counter = `
  window.skwasmReadBack = { frames: 0, wrongFrames: 0, reads: 0, wrongReads: 0,
    report(rightSize) { this.reads++; if (!rightSize) this.wrongReads++; } };
  const transfer = ImageBitmapRenderingContext.prototype.transferFromImageBitmap;
  ImageBitmapRenderingContext.prototype.transferFromImageBitmap = function (bitmap) {
    if (bitmap && this.canvas instanceof HTMLCanvasElement) {
      const c = window.skwasmReadBack;
      c.frames++;
      if (bitmap.width < window.innerWidth * window.devicePixelRatio / 2) c.wrongFrames++;
    }
    return transfer.call(this, bitmap);
  };`;
await send('Page.enable');
await send('Page.addScriptToEvaluateOnNewDocument', { source: counter });
await send('Page.navigate', { url });
for (let i = 0; i < 100 && !(await evaluate('window.skwasmReadBack.frames > 5')); i++) await sleep(200);
await evaluate('Object.assign(window.skwasmReadBack, {frames: 0, wrongFrames: 0, reads: 0, wrongReads: 0})');
await sleep(Number(seconds) * 1000);
const result = await evaluate('JSON.stringify({isolated: self.crossOriginIsolated, ...window.skwasmReadBack})');
const r = JSON.parse(result);
console.log(JSON.stringify({ url, seconds: Number(seconds), ...r }));
ws.close();
if (!r.isolated || r.frames < 30 || (Number(reads) > 0 && r.reads === 0)) {
  console.error('not measured: the page was not isolated, or drew too few frames or read-backs');
  done(2);
}
done(r.wrongFrames === 0 && r.wrongReads === 0 ? 0 : 1);
