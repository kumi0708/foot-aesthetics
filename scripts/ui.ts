/** 本番画面の確認。 node scripts/ui.ts 出力名 幅 高さ '[["studio番号",…]]' — 引数の JS を順に実行して撮る */
import { launch } from './browser.ts';
import { mkdirSync } from 'node:fs';
setTimeout(() => { console.error('60秒を超えたため中断'); process.exit(1); }, 60000).unref();
const [out = 'ui', w = '1440', h = '860', js = '[""]'] = process.argv.slice(2);
if (process.env.NOGPU) console.log("WebGPU なし");
const { page, close, logs } = await launch({ width: +w, height: +h, path: 'index.html', query: process.env.Q ?? '' });
mkdirSync('shots', { recursive: true });
let i = 0;
for (const s of JSON.parse(js) as string[]) {
  const r = await page.evaluate(async (code) => { const f = new Function('A', `return (async()=>{${code}})()`); return f((globalThis as any).__app); }, s);
  if (r !== undefined) console.log(JSON.stringify(r));
  await page.waitForTimeout(Number(process.env.WAIT ?? 2500));
  console.log(await page.evaluate(() => document.querySelector('.hud')?.textContent));
  await page.screenshot({ path: `shots/${out}${i++}.jpg`, type: 'jpeg', quality: 88 });
}
logs.forEach((l) => console.log(l));
await close();
