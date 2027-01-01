import test, { after, before } from 'node:test';
import assert from 'node:assert/strict';
import { open } from './helper.ts';
let g: Awaited<ReturnType<typeof open>>;
before(async () => { g = await open(96); }); after(async () => { await g.close(); assert.deepEqual(g.logs, [], 'コンソールにエラーがない'); });
const knees = (params: object, settle: number, frames: number) => g.page.evaluate(async (x) => (globalThis as any).__fa.knees(x), { params, settle, frames }) as Promise<number[][]>;

test('歩行のひざは、着地で伸び、振り出しで曲がり、動きが途切れない', async () => {
  const k = await knees({ motion: { mode: 'walk' } }, 2, 110);
  for (const f of [0, 1]) {
    const a = k.map((x) => x[f]!), v = a.slice(1).map((x, i) => x - a[i]!), jerk = v.slice(1).map((x, i) => Math.abs(x - v[i]!));
    const lo = Math.min(...a), hi = Math.max(...a), dv = Math.max(...v.map(Math.abs)), da = Math.max(...jerk);
    console.log(`  ${f ? '右' : '左'}: ${lo.toFixed(1)}〜${hi.toFixed(1)}度 1コマの変化 最大${dv.toFixed(2)}度 変化の差 最大${da.toFixed(2)}度`);
    assert.ok(a.every(Number.isFinite)); assert.ok(lo >= 0 && lo < 14, `伸び ${lo}`); assert.ok(hi > 35 && hi < 72, `曲げ ${hi}`);
    assert.ok(dv < 8, `変化 ${dv}`); assert.ok(da < 2, `急な変化 ${da}`);
  }
});
test('モデル立ちでは支える脚が伸び、ゆるめた脚だけが曲がる。正面立ちは両脚とも伸びる', async () => {
  const s = (await knees({}, 3, 4)).at(-1)!, n = (await knees({ motion: { mode: 'neutral' } }, 3, 4)).at(-1)!;
  console.log(`  モデル立ち ${s.map((x) => x.toFixed(1)).join(' / ')}度 正面立ち ${n.map((x) => x.toFixed(1)).join(' / ')}度`);
  assert.ok(Math.min(...s) < 12 && Math.max(...s) > 18, s.join()); assert.ok(Math.max(...n) < 14, n.join());
});
