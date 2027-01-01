/** 本番画面の操作確認。 node scripts/uicheck.ts main|mobile|nogpu|save|movie */
import { readFileSync, mkdirSync } from 'node:fs';
import { launch } from './browser.ts';
import { chromium } from 'playwright-core';
import { createServer } from 'vite';
setTimeout(() => { console.error('70秒を超えたため中断'); process.exit(1); }, 70000).unref();
mkdirSync('shots', { recursive: true });
const mode = process.argv[2] ?? 'main';
const ok = (n: string, v: boolean, extra = '') => console.log(`${v ? 'OK' : 'NG'} ${n} ${extra}`);
if (mode === 'nogpu') {
  const s = await createServer({ logLevel: 'error', server: { port: 0, host: '127.0.0.1', hmr: false } }); await s.listen();
  const b = await chromium.launch({ channel: 'chrome' }); const p = await b.newPage({ viewport: { width: 900, height: 600 } });
  await p.addInitScript(() => Object.defineProperty(Navigator.prototype, 'gpu', { get: () => undefined }));
  await p.goto(`http://127.0.0.1:${(s.httpServer!.address() as { port: number }).port}/index.html`); await p.waitForTimeout(1200);
  const t = await p.locator('.gate').innerText(); ok('非対応案内', t.includes('WebGPU が必要です') && t.includes('Chrome'));
  await p.screenshot({ path: 'shots/uc_nogpu.jpg', type: 'jpeg' }); await b.close(); await s.close(); process.exit(0);
}
const mob = mode === 'mobile';
const { page, close, logs } = await launch({ width: mob ? 390 : 1440, height: mob ? 844 : 860, path: 'index.html' });
const A = <T>(f: (a: any) => T) => page.evaluate(f as any, undefined) as Promise<T>;
const st = (p: string) => page.evaluate((k) => k.split('.').reduce((a: any, x) => a[x], (globalThis as any).__app.store.state), p);
if (mob) {
  await page.waitForTimeout(2500); await page.screenshot({ path: 'shots/uc_m0.jpg', type: 'jpeg', quality: 88 });
  await page.getByRole('tab', { name: 'Footwear' }).click(); await page.waitForTimeout(600); await page.screenshot({ path: 'shots/uc_m1.jpg', type: 'jpeg', quality: 88 });
  const over = await page.evaluate(() => document.documentElement.scrollWidth > innerWidth); ok('横はみ出しなし', !over);
} else if (mode === 'movie') {
  // 自動撮影を最後まで流し、録画が保存されるか確かめる
  const d = page.waitForEvent('download', { timeout: 62000 }); await page.getByRole('button', { name: '自動撮影を始める' }).click();
  const f = await d; await f.saveAs('shots/uc_movie'); const b = readFileSync('shots/uc_movie'); ok('動画の保存', b.length > 1e5, `${f.suggestedFilename()} ${(b.length / 1e6).toFixed(1)}MB`);
} else if (mode === 'save') {
  for (const [n, label] of [['4K', '4k'], ['保存', 'screen']] as const) {
    const t0 = Date.now(); const d = page.waitForEvent('download', { timeout: 50000 });
    await page.locator('.bar').getByRole('button', { name: n, exact: true }).click();
    const f = await d; const path = `shots/uc_${label}.png`; await f.saveAs(path); const b = readFileSync(path);
    ok(`${n} 保存`, b.length > 1e5, `${b.readUInt32BE(16)}x${b.readUInt32BE(20)} ${(b.length / 1e6).toFixed(1)}MB ${((Date.now() - t0) / 1000).toFixed(1)}秒 ${f.suggestedFilename()}`);
  }
} else {
  const undo = page.getByRole('button', { name: '元に戻す' }), redo = page.getByRole('button', { name: 'やり直す' });
  await page.evaluate(() => (globalThis as any).__app.store.set('skin.melanin', 0.9));
  await undo.click(); const a = await st('skin.melanin'); await redo.click(); ok('Undo/Redo', a !== 0.9 && (await st('skin.melanin')) === 0.9, String(a));
  // JSON の書き出しと読み込み
  await page.getByRole('button', { name: 'プリセット', exact: true }).click();
  const d = page.waitForEvent('download'); await page.getByRole('button', { name: /JSONに書/ }).click(); const f = await d; await f.saveAs('shots/uc.json');
  await page.screenshot({ path: 'shots/uc_menu.jpg', type: 'jpeg', quality: 88 });
  const input = page.locator('input[type=file]'); await page.evaluate(() => (globalThis as any).__app.store.reset());
  if (await input.count()) await input.first().setInputFiles('shots/uc.json');
  else { const c = page.waitForEvent('filechooser'); await page.getByRole('button', { name: /JSON(を|から)読/ }).click(); await (await c).setFiles('shots/uc.json'); }
  await page.waitForTimeout(500); ok('JSON 読込', (await st('skin.melanin')) === 0.9);
  await page.keyboard.press('Escape'); await page.mouse.click(600, 200);
  // 全初期化
  await page.getByRole('button', { name: '全て初期化' }).click(); await page.waitForTimeout(300); ok('全て初期化', (await st('skin.melanin')) !== 0.9, String(await st('skin.melanin')));
  // 不適合の靴
  await page.evaluate(() => { const s = (globalThis as any).__app.store; s.set(['shoe.0.type', 'shoe.1.type'], 'pumps'); s.set(['shoe.0.size', 'shoe.1.size'], 0.9); });
  await page.getByRole('tab', { name: 'Footwear' }).click(); await page.waitForTimeout(3500);
  ok('不適合の警告', (await page.locator('.hud').innerText()).includes('踵が収まりません')); await page.screenshot({ path: 'shots/uc_misfit.jpg', type: 'jpeg', quality: 88 });
  // 比較
  await page.evaluate(() => { const s = (globalThis as any).__app.store; s.reset(); }); await page.waitForTimeout(4500);
  await page.getByRole('button', { name: '前後を比較' }).click(); await page.waitForTimeout(600);
  await page.evaluate(() => (globalThis as any).__app.store.set('skin.melanin', 0.95)); await page.waitForTimeout(2500);
  ok('比較の表示', (await page.locator('#compare').count()) === 1); await page.screenshot({ path: 'shots/uc_cmp.jpg', type: 'jpeg', quality: 88 });
  await page.getByRole('button', { name: /比較/ }).first().click();
  // つまむ
  const before = await A(() => 0); void before;
  const box = { x: 560, y: 560 }; await page.keyboard.down('Shift'); await page.mouse.move(box.x, box.y); await page.mouse.down(); await page.waitForFunction(() => document.querySelector('#view')!.classList.contains('pinch'), undefined, { timeout: 5000 }).catch(() => {});
  const g0 = await page.evaluate(() => document.querySelector('#view')!.classList.contains('pinch')); await page.mouse.move(box.x + 60, box.y - 160, { steps: 8 }); await page.waitForTimeout(900);
  const force = await page.evaluate(() => JSON.stringify((globalThis as any).__app.engine.physics.grab)); await page.screenshot({ path: 'shots/uc_grab.jpg', type: 'jpeg', quality: 88 });
  await page.mouse.up(); await page.keyboard.up('Shift'); await page.waitForTimeout(200);
  ok('つまむ', g0, force); ok('つまみ解除', (await page.evaluate(() => (globalThis as any).__app.engine.physics.grab)) === null);
  // UI 非表示
  await page.keyboard.press('h'); ok('UI 非表示', await page.evaluate(() => document.querySelector('#ui')!.classList.contains('hidden'))); await page.keyboard.press('h');
  // 自動撮影
  await page.getByRole('tab', { name: 'Photo' }).click(); await page.getByRole('button', { name: '自動撮影を始める' }).click(); await page.waitForTimeout(1500);
  ok('自動撮影', await page.evaluate(() => document.querySelector('#ui')!.classList.contains('hidden'))); await page.screenshot({ path: 'shots/uc_cine.jpg', type: 'jpeg', quality: 88 });
  await page.mouse.click(700, 400); await page.waitForTimeout(400); ok('自動撮影の中止', !(await page.evaluate(() => document.querySelector('#ui')!.classList.contains('hidden'))));
}
logs.forEach((l) => console.log(l));
await close(); process.exit(0);
