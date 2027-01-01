// 脱いだ靴に寄ったときの、履き口の縁と革の境目
import test, { after, before } from 'node:test';
import assert from 'node:assert/strict';
import { open, pair, PLAIN } from './helper.ts';
const N = 320; let g: Awaited<ReturnType<typeof open>>;
before(async () => { g = await open(N); }); after(async () => { await g.close(); assert.deepEqual(g.logs, [], 'コンソールにエラーがない'); });
const photo = { ...PLAIN, fstop: 22, exposure: 3 };
const off = (view: number[], shoe: object) => g.pixels({ view, don: 0, donTime: 4.4, sim: 1, frames: 24, params: { stance: { gap: 12.4, yaw: 7 }, shoe: pair(shoe), photo } });
const luma = (c: number[]) => c[0]! * 0.3 + c[1]! * 0.59 + c[2]! * 0.11;
/** 画面の横方向 x0〜x1(割合)にある画素のうち、条件に合うものの割合 */
const share = (p: number[][], x0: number, x1: number, f: (c: number[]) => boolean) => { const a = p.filter((_, i) => i % N >= x0 * N && i % N < x1 * N); return a.filter(f).length / a.length; };

test('履き口の縁は欠けず、なめらかに続く', async () => {
  for (const [name, shoe] of [['帯なし', { type: 'pumps', material: 'suede' }], ['帯あり', { type: 'pumps', material: 'suede', strap: 0.8 }]] as const) {
    // 革の照り返しを縁と取り違えないよう、つやのないスエードで形だけを見る。行ごとに、明るい床から暗い縁へ変わる位置を拾い、その曲がり方の急さを見る
    const p = await off([20, 34, 40, 2.2, 9, 7, 4], shoe);
    const edge = Array.from({ length: N }, (_, y) => { for (let x = 4; x < N; x++) if (luma(p[y * N + x]!) < 70) return x; return N; });
    const bend = Math.max(...edge.slice(8, -8).map((v, i) => Math.abs(edge[i]! + edge[i + 16]! - 2 * v)));
    console.log(`  ${name}: 縁の折れ ${bend} 画素`); assert.ok(bend <= 4, `${name} ${bend}`);
  }
});
test('ブーツの履き口に、向こうが透ける切り欠きがない', async () => {
  const p = await off([20, 40, 40, 5.3, 15.2, 8, 3], { type: 'bootie' });
  const r = share(p, 0.45, 1, (c) => luma(c) > 150); console.log(`  透けた割合 ${(r * 100).toFixed(2)}%`); assert.ok(r < 0.002, `${r}`);
});
test('内張りに甲革の色が割り込まない', async () => {
  // 革は黒、内張りの影は茶色なので、明るさに加えて色味でも見分ける
  const p = await off([10, 40, 24, 5, 2, 10, 8], { type: 'ballet' });
  const r = share(p, 0.52, 1, (c) => luma(c) < 60 && c[0]! - c[2]! < 25); console.log(`  割り込んだ割合 ${(r * 100).toFixed(2)}%`); assert.ok(r < 0.0005, `${r}`);
});
test('甲革の外にはみ出した底の縁が、中敷の色にならない', async () => {
  const p = await off([10, 24, -50, 5, 8.6, 2, 4], { type: 'pumps' });
  const r = share(p, 0, 0.4, (c) => c[0]! - c[2]! > 40 && c[0]! < c[2]! * 2.1);   // 白い照り返しと、茶色い本底は除く
  console.log(`  中敷の色の割合 ${(r * 100).toFixed(2)}%`); assert.ok(r < 0.002, `${r}`);
});
