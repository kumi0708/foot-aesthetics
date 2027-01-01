/**
 * 実描画の確認用ハーネス。
 *   node scripts/shot.ts <出力名> '<JSON: [{name, view, params, frames}]>' [幅] [高さ]
 * システムの Chrome をヘッドレスで起動し、各条件の画面を1枚の一覧画像にまとめる。
 */
import { launch } from './browser.ts';
import { mkdirSync, writeFileSync } from 'node:fs';

// 停止しない描画があっても検証全体を止めないための上限
setTimeout(() => { console.error('撮影が60秒を超えたため中断'); process.exit(1); }, 60000).unref();

const [out = 'shot', json = '[{}]', w = '640', h = '480', cols = '3'] = process.argv.slice(2);
interface Shot { name?: string; view?: string | number[]; params?: Record<string, unknown>; frames?: number; sim?: number }
const shots = JSON.parse(json) as Shot[];
const { page, close, logs } = await launch({ width: Number(w), height: Number(h), query: process.env.Q ?? '' });
const t0 = Date.now();
const imgs: string[] = [];
for (const s of shots) {
  const r = await page.evaluate(async (x) => {
    const fa = (globalThis as any).__fa;
    return fa.capture(x);
  }, s as any);
  imgs.push(r as string);
  if (process.env.DIAG) console.log(s.name, JSON.stringify(await page.evaluate(() => (globalThis as any).__fa.diag())));
}
const sheet = await page.evaluate(async ({ imgs, names, cols }) => {
  const els = await Promise.all(imgs.map(async (u) => { const i = new Image(); i.src = u; await i.decode(); return i; }));
  const n = Math.min(cols, els.length), W = els[0]!.width, H = els[0]!.height;
  const c = document.createElement('canvas');
  c.width = W * n; c.height = H * Math.ceil(els.length / n);
  const g = c.getContext('2d')!;
  els.forEach((e, i) => {
    g.drawImage(e, (i % n) * W, Math.floor(i / n) * H);
    g.fillStyle = '#fff'; g.font = '14px sans-serif'; g.shadowColor = '#000'; g.shadowBlur = 3;
    if (names[i]) g.fillText(names[i]!, (i % n) * W + 8, Math.floor(i / n) * H + 18);
  });
  return c.toDataURL('image/jpeg', 0.92);
}, { imgs, names: shots.map((s) => s.name ?? ''), cols: Number(cols) });
mkdirSync('shots', { recursive: true });
writeFileSync(`shots/${out}.jpg`, Buffer.from(sheet.split(',')[1]!, 'base64'));
for (const l of logs) console.log(l);
console.log(`shots/${out}.jpg (${Date.now() - t0}ms)`);
await close();
