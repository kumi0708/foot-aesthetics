/** ビルド結果を GitHub Pages と同じサブパスで配信し、描画できるか確かめる */
import { createServer } from 'node:http';
import { readFileSync, existsSync } from 'node:fs';
import { chromium } from 'playwright-core';
setTimeout(() => process.exit(1), 60000).unref();
const T: Record<string, string> = { html: 'text/html', js: 'text/javascript', css: 'text/css' };
const s = createServer((q, r) => { const u = new URL(q.url!, 'http://x').pathname; const f = u.startsWith('/foot-aesthetics/') ? 'dist/' + (u.slice(17) || 'index.html') : ''; if (!f || f.includes('..') || !existsSync(f)) { r.writeHead(404).end(); return; } r.writeHead(200, { 'content-type': T[f.split('.').pop()!] ?? 'application/octet-stream' }).end(readFileSync(f)); });
await new Promise<void>((ok) => s.listen(0, '127.0.0.1', ok));
const b = await chromium.launch({ channel: 'chrome', args: ['--enable-unsafe-webgpu', '--use-angle=metal'] }); const p = await b.newPage({ viewport: { width: 1440, height: 860 } });
const bad: string[] = []; p.on('console', (m) => { if (m.type() === 'error') bad.push(m.text()); }); p.on('pageerror', (e) => bad.push(e.message)); p.on('request', (q) => { if (!q.url().startsWith('http://127.0.0.1') && !/^(data|blob):/.test(q.url())) bad.push(`外部通信 ${q.url()}`); });
await p.goto(`http://127.0.0.1:${(s.address() as { port: number }).port}/foot-aesthetics/`); await p.waitForFunction(() => (globalThis as any).__app?.ready, undefined, { timeout: 40000 }); await p.waitForTimeout(7000);
await p.screenshot({ path: 'shots/dist.jpg', type: 'jpeg', quality: 88 }); console.log(bad.length ? bad.join('\n') : 'OK エラーと外部通信なし', await p.locator('.hud').innerText()); await b.close(); s.close(); process.exit(bad.length ? 1 : 0);
