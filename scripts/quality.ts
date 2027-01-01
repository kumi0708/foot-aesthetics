/**
 * 動作中の画質を数値と画像で確かめる。同じ瞬間を描き込んだ画(正解)と、動作中の画との差を PSNR で出す。
 *   node scripts/quality.ts <出力名> [プロジェクトの場所]
 */
import { launch } from './browser.ts';
import { mkdirSync, writeFileSync } from 'node:fs';
setTimeout(() => { console.error('60秒を超えたため中断'); process.exit(1); }, 60000).unref();
const out = process.argv[2] ?? 'q';
const dress = { shoe: [{ type: 'stiletto' }, { type: 'stiletto' }], anklet: [{ type: 'diamond' }, { type: 'slim' }], textile: [{ type: 'stocking' }, { type: 'stocking' }] };
const cases = [
  { name: 'bare', params: { motion: { mode: 'toeCurl' } } },
  { name: 'tights', params: { motion: { mode: 'tiptoe' }, textile: [{ type: 'tights' }, { type: 'tights' }] } },
  { name: 'dress', params: { motion: { mode: 'weightShift' }, ...dress } },
];
const { page, close, logs } = await launch({ width: 1600, height: 900 });
mkdirSync('shots', { recursive: true });
for (const c of cases) {
  const r = await page.evaluate(async (c) => {
    const { engine, capture } = (globalThis as any).__fa; const q = () => engine.device.queue.onSubmittedWorkDone();
    engine.resize(1600, 900, 0.4);
    // 動作中の状態を作り、最後の1枚と、その姿勢のまま描き込んだ1枚を取り出す
    const live = await capture({ params: c.params, sim: 1.5, frames: 2, live: 45 }) as string;
    const still = async () => { for (let i = 0; i < 110; i++) { engine.frame((globalThis as any).__state, {}); if (i % 8 === 7) await q(); } const u = (document.querySelector('canvas') as HTMLCanvasElement).toDataURL('image/png'); await q(); return u; };
    // 正解は出力と同じ解像度で描き込む。輪郭の階段もここで差として現れる
    engine.resize(1600, 900, 1); const ref = await still();
    const px = async (u: string) => { const i = new Image(); i.src = u; await i.decode(); const k = document.createElement('canvas'); k.width = i.width; k.height = i.height; const g = k.getContext('2d', { willReadFrequently: true })!; g.drawImage(i, 0, 0); return g.getImageData(0, 0, i.width, i.height).data; };
    const a = await px(live), b = await px(ref); let e = 0, eg = 0, ng = 0;
    for (let i = 0; i < a.length; i++) if (i % 4 < 3) { const d = (a[i]! - b[i]!) ** 2; e += d; const r = i + 8, u = i + 1600 * 8; if (u < b.length && Math.abs(b[r]! - b[i]!) + Math.abs(b[u]! - b[i]!) > 40) { eg += d; ng++; } }
    return { live, ref, psnr: 10 * Math.log10((255 * 255) / (e / (a.length * 0.75))), edge: 10 * Math.log10((255 * 255) / (eg / ng)) };
  }, c as any) as { live: string; ref: string; psnr: number; edge: number };
  for (const k of ['live', 'ref'] as const) writeFileSync(`shots/${out}_${c.name}_${k}.png`, Buffer.from(r[k].split(',')[1]!, 'base64'));
  console.log(`${c.name} PSNR ${r.psnr.toFixed(2)} dB 輪郭 ${r.edge.toFixed(2)} dB`);
}
logs.forEach((l) => console.log(l)); await close();
