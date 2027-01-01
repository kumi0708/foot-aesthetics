/** README 用の画像を本番画面の保存機能で作る。 node scripts/docs.ts looks|detail|ui */
import { writeFileSync, mkdirSync } from 'node:fs';
import { launch } from './browser.ts';
setTimeout(() => { console.error('100秒を超えたため中断'); process.exit(1); }, 100000).unref();
mkdirSync('docs/images', { recursive: true });
const { page, close, logs } = await launch({ width: 1440, height: 860, path: 'index.html' });
const save = async (name: string, w: number, h: number, n: number) => {
  const b64 = await page.evaluate(async ([w, h, n]) => {
    const A = (globalThis as any).__app; document.querySelector('#ui')!.classList.add('hidden');
    const b = await A.render(w, h, n, '撮影'); document.querySelector('#ui')!.classList.remove('hidden');
    // 文書用に軽い JPEG へ変換する
    const im = await createImageBitmap(b); const c = new OffscreenCanvas(im.width, im.height); c.getContext('2d')!.drawImage(im, 0, 0);
    const r = new Uint8Array(await (await c.convertToBlob({ type: 'image/jpeg', quality: 0.9 })).arrayBuffer()); let s = ''; for (let i = 0; i < r.length; i += 8192) s += String.fromCharCode(...r.subarray(i, i + 8192)); return btoa(s);
  }, [w, h, n] as const);
  writeFileSync(`docs/images/${name}.jpg`, Buffer.from(b64, 'base64')); console.log(name);
};
const set = (code: string) => page.evaluate((c) => new Function('S', 'A', c)((globalThis as any).__app.store, (globalThis as any).__app), code);
const mode = process.argv[2] ?? 'looks';
if (mode === 'looks') for (const [i, n] of ['natural', 'silk', 'motion', 'sculpture', 'luxury'].entries()) {
  if (process.argv[3] && process.argv[3] !== n) continue;
  await page.evaluate((i) => (document.querySelectorAll('.looks button')[i] as HTMLElement).click(), i);
  await page.waitForTimeout(n === 'motion' ? 3600 : 5200);   // Motion は片足を伸ばしきったところを撮る
  await set('S.set("motion.paused", true)'); await page.waitForTimeout(300); await save(n, 1600, 900, 56);
}
else if (mode === 'detail') {
  const V = async (v: number[]) => { await page.evaluate((v) => (globalThis as any).__app.view(v), v); await page.waitForTimeout(3800); };
  await V([-9, 13, 40, -5.6, 1.2, 20.5, 14]); await save('macro', 1600, 900, 64);
  await set('S.set(["textile.0.type","textile.1.type"],"tights");S.set(["textile.0.pattern","textile.1.pattern"],"fishnet");S.set(["textile.0.gloss","textile.1.gloss"],0.5)'); await V([-34, 17, 30, -5.5, 6.5, 11, 18]); await save('textile', 1600, 900, 56);
  await set('S.reset();S.set(["anklet.0.type","anklet.1.type"],"diamond");S.set(["anklet.0.charm","anklet.1.charm"],"gem");S.set(["anklet.0.thickness","anklet.1.thickness"],2.6)'); await V([-32, 16, 26, -5.8, 8.6, 6.5, 13]); await save('jewelry', 1600, 900, 64);
  await save('../../shots/4k', 3840, 2160, 24);
} else {
  await set('S.set(["shoe.0.type","shoe.1.type"],"heelSandal");S.set(["shoe.0.color","shoe.1.color"],"#c9a25c");S.set(["shoe.0.material","shoe.1.material"],"satin")');
  await page.getByRole('tab', { name: 'Footwear' }).click(); await page.waitForTimeout(12000);
  writeFileSync('docs/images/ui.jpg', await page.screenshot({ type: 'jpeg', quality: 88 }));
  await page.setViewportSize({ width: 390, height: 844 }); await page.waitForTimeout(5000); writeFileSync('docs/images/mobile.jpg', await page.screenshot({ type: 'jpeg', quality: 88 }));
}
logs.forEach((l) => console.log(l)); await close(); process.exit(0);
