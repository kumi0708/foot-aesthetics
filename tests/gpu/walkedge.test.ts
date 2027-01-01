import { test, after } from 'node:test';
import assert from 'node:assert/strict';
import { launch } from '../../scripts/browser.ts';
import { WALK_TALL } from '../../src/core/presets.ts';

const W = 390, H = 844, g = await launch({ width: W, height: H });
after(() => g.close());
// 歩いている最中の画を、同じ姿勢で描き込んだ画と比べる。輪郭のぎざつき・はみ出し・白い粒は、縁の近くの大きなずれとして現れる
test('歩行中の輪郭が、描き込んだ画の輪郭から大きく外れない', async () => {
  const rates: number[] = [];
  for (const sim of [1, 1.6]) {
    rates.push(await g.page.evaluate(async ({ sim, view, W, H }) => {
      const { engine, capture } = (globalThis as any).__fa, c = document.querySelector('canvas') as HTMLCanvasElement;
      const lum = async (u: string) => { const i = new Image(); i.src = u; await i.decode(); const k = new OffscreenCanvas(W, H).getContext('2d')!; k.drawImage(i, 0, 0); const p = k.getImageData(0, 0, W, H).data; return Float32Array.from({ length: W * H }, (_, i) => p[i * 4]! * 0.3 + p[i * 4 + 1]! * 0.59 + p[i * 4 + 2]! * 0.11); };
      engine.resize(W, H, 0.6); const a = await lum(await capture({ view, params: { motion: { mode: 'walk' } }, sim, frames: 2, live: 30 }));
      engine.resize(W, H, 1); for (let i = 0; i < 110; i++) { engine.frame((globalThis as any).__state, {}); if (i % 8 === 7) await engine.device.queue.onSubmittedWorkDone(); }
      const b = await lum(c.toDataURL('image/png')); const near = new Uint8Array(W * H);
      for (let y = 3; y < H * 0.9; y++) for (let x = 3; x < W - 3; x++) { const i = y * W + x; if (Math.abs(b[i + 2]! - b[i - 2]!) + Math.abs(b[i + 2 * W]! - b[i - 2 * W]!) > 40) for (let j = -2; j <= 2; j++) near.fill(1, i + j * W - 2, i + j * W + 3); }
      let n = 0, bad = 0; for (let i = 0; i < near.length; i++) if (near[i]) { n++; if (Math.abs(a[i]! - b[i]!) > 40) bad++; }
      engine.resize(W, H, 1); return (100 * bad) / n;
    }, { sim, view: WALK_TALL as unknown as number[], W, H }));
  }
  console.log(`  縁の近くで大きくずれた画素 ${rates.map((r) => r.toFixed(2)).join(' / ')}%`);
  assert.ok(Math.max(...rates) < 2.5, rates.join());
});
