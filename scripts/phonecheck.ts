/** スマホ画面の操作確認。 node scripts/phonecheck.ts 幅 高さ 名前 */
import { createServer } from 'vite'; import { chromium } from 'playwright-core'; setTimeout(() => process.exit(1), 75000).unref();
const [, , w, h, pre] = process.argv; const s = await createServer({ root: process.cwd(), logLevel: 'error', cacheDir: 'node_modules/.vite-ph' + pre, server: { port: 0, host: '127.0.0.1', hmr: false } } as any); await s.listen();
const b = await chromium.launch({ channel: 'chrome', args: ['--enable-unsafe-webgpu', '--use-angle=metal'] }); const c = await b.newContext({ viewport: { width: +w!, height: +h! }, deviceScaleFactor: 2, isMobile: true, hasTouch: true }); const p = await c.newPage(); const logs: string[] = []; p.on('console', (m) => { if (m.type() === 'error') logs.push(m.text()); }); p.on('pageerror', (e) => logs.push(String(e)));
await p.goto(`http://127.0.0.1:${(s.httpServer!.address() as any).port}/index.html`); await p.waitForFunction(() => (globalThis as any).__app?.ready, undefined, { timeout: 45000 });
// 名前を docs にすると、README 用の3枚も書き出す
const DOC: Record<string, string> = { 0: 'mobile', 1: 'mobile-walk', 3: 'mobile-shoe' };
const shot = async (n: string) => { await p.screenshot({ path: `shots/ph_${pre}_${n}.png` }); if (pre === 'docs' && DOC[n]) await p.screenshot({ path: `docs/images/${DOC[n]}.jpg`, type: 'jpeg', quality: 86 }); }; const tap = (n: RegExp | string, role: any = 'button') => p.getByRole(role, { name: n }).first().tap();
await p.waitForTimeout(6000); await shot('0'); await tap('歩く'); await p.waitForTimeout(3600); await shot('1');
await tap(/Footwear/, 'tab'); await p.waitForTimeout(900); await shot('2'); await p.locator('.panel select').first().selectOption('stiletto'); await p.waitForTimeout(2600); await shot('3');
await tap(/Footwear/, 'tab'); await p.waitForTimeout(700); await tap('メニュー'); await p.waitForTimeout(400); await shot('4');
await tap('画面のみ'); await p.waitForTimeout(900); await shot('5'); await p.touchscreen.tap(+w! / 2, +h! / 2); await p.waitForTimeout(500); console.log('タップで復帰', !(await p.evaluate(() => document.querySelector('#ui')!.classList.contains('hidden'))));
console.log('はみ出し', await p.evaluate(() => document.documentElement.scrollWidth > innerWidth), '小さい操作部', await p.evaluate(() => [...document.querySelectorAll('#ui button, #ui select')].filter((e) => { const r = e.getBoundingClientRect(); return r.width > 0 && getComputedStyle(e).visibility !== 'hidden' && (r.height < 40 || r.width < 40); }).map((e) => e.textContent)));
console.log(logs.slice(0, 4).join('\n')); await b.close(); await s.close(); process.exit(0);
