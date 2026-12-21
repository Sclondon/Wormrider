// Frame rate of the web build in the real Chrome (playwright-core, ANGLE D3D11 on the GPU, headless), at a size.
// Serves the folder itself (no caching), keeps the game off the live arena (the server's name is pointed nowhere, so
// it plays the offline room: 8 AI worms, as tests/perf.gd), waits for the desert, lets shaders warm up, then times
// every requestAnimationFrame for a while. The frame-rate cap is off, so numbers over 60 show the headroom.
//   node tools/web_perf.js <build folder> <out.txt> <width>x<height> [dpr=1] [seconds=30] [query]
// e.g. node tools/web_perf.js build shots/phone.txt 390x844 3 30          (an iPhone: 1170x2532 pixels, its user agent, touch)
//      node tools/web_perf.js build shots/desk.txt 1280x720 1 30 perf=1   (query is passed to the page)
// Writes the console lines and a summary to out.txt, a picture beside it (.png). Closes Chrome and the server.
const { chromium } = require('C:/Projects/scareathon/trailer/node_modules/playwright-core');
const http = require('http');
const fs = require('fs');
const path = require('path');

const [dir, out, size = '390x844', dpr = '1', seconds = '30', query = ''] = process.argv.slice(2);
const [width, height] = size.split('x').map(Number);
const types = { '.html': 'text/html', '.js': 'application/javascript', '.wasm': 'application/wasm', '.pck': 'application/octet-stream', '.png': 'image/png' };
const server = http.createServer((req, res) => {
  const file = path.join(dir, decodeURIComponent(req.url.split('?')[0]));
  fs.readFile(file, (err, data) => {
    if (err) { res.writeHead(404); res.end(); return; }
    res.writeHead(200, { 'Content-Type': types[path.extname(file)] || 'application/octet-stream', 'Cache-Control': 'no-store',
      'Cross-Origin-Opener-Policy': 'same-origin', 'Cross-Origin-Embedder-Policy': 'require-corp' });
    res.end(data);
  });
});

(async () => {
  await new Promise((r) => server.listen(0, '127.0.0.1', r));
  const port = server.address().port;
  const browser = await chromium.launch({
    executablePath: 'C:/Program Files/Google/Chrome/Application/chrome.exe',
    headless: true,
    args: ['--use-angle=d3d11', '--enable-gpu', '--ignore-gpu-blocklist', '--mute-audio', '--disable-gpu-vsync',
      '--disable-frame-rate-limit', '--host-resolver-rules=MAP scareathon-v3-production.up.railway.app 127.0.0.1:9'],
  });
  const ctx = await browser.newContext({ viewport: { width, height }, deviceScaleFactor: Number(dpr), hasTouch: Number(dpr) > 1, isMobile: Number(dpr) > 1, ...(Number(dpr) > 1 ? { userAgent: 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_1 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.1 Mobile/15E148 Safari/604.1' } : {}) });
  const page = await ctx.newPage();
  const t0 = Date.now();
  const lines = [];
  let built = false;
  const stamp = () => ((Date.now() - t0) / 1000).toFixed(1);
  page.on('console', (m) => { lines.push(`${stamp()} ${m.type()} ${m.text()}`); if (/DESERT built/.test(m.text())) built = true; });
  page.on('pageerror', (e) => lines.push(`${stamp()} PAGEERROR ${e}`));
  const done = (code) => { fs.writeFileSync(out, lines.join('\n') + '\n'); browser.close().then(() => { server.close(); process.exit(code); }); };
  setTimeout(() => { lines.push('TIMEOUT'); done(1); }, (Number(seconds) + 150) * 1000);
  await page.goto(`http://127.0.0.1:${port}/index.html${query ? '?' + query : ''}`);
  const gl = await page.evaluate(() => {
    const c = document.createElement('canvas').getContext('webgl2');
    const e = c.getExtension('WEBGL_debug_renderer_info');
    return c.getParameter(e.UNMASKED_RENDERER_WEBGL);
  });
  lines.push(`RENDERER ${gl}`);
  while (!built && (Date.now() - t0) < 120000) await new Promise((r) => setTimeout(r, 500));
  lines.push(`${stamp()} built=${built}; warming 15 s`);
  await new Promise((r) => setTimeout(r, 15000));
  const canvas = await page.evaluate(() => { const c = document.querySelector('canvas'); return `${c.width}x${c.height} dpr=${devicePixelRatio}`; });
  const ms = await page.evaluate((s) => new Promise((resolve) => {
    const times = []; let last = performance.now(); const end = last + s * 1000;
    (function f(now) { times.push(now - last); last = now; if (now < end) requestAnimationFrame(f); else resolve(times); })(last);
  }), Number(seconds));
  ms.shift();
  const sorted = [...ms].sort((a, b) => a - b);
  const mean = ms.reduce((a, b) => a + b, 0) / ms.length;
  const pick = (q) => sorted[Math.min(sorted.length - 1, Math.floor(sorted.length * q))];
  lines.push(`WEBPERF size=${size} dpr=${dpr} canvas=${canvas} query=${query} frames=${ms.length} mean=${mean.toFixed(2)}ms (${(1000 / mean).toFixed(1)} fps) median=${pick(0.5).toFixed(2)} p95=${pick(0.95).toFixed(2)} worst1%=${pick(0.99).toFixed(2)} worst=${sorted[sorted.length - 1].toFixed(2)}`);
  await page.screenshot({ path: out.replace(/\.txt$/, '.png') }).catch(() => {});
  console.log(lines[lines.length - 1]);
  done(0);
})().catch((e) => { lines.push(`ERROR ${e}`); console.log(`ERROR ${e}`); fs.writeFileSync(out, lines.join('\n') + '\n'); server.close(); process.exit(1); });
