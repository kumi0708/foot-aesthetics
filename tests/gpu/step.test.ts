// 靴の脱ぎ履き: 片足で立ち、もう片方を動かす。宙に浮かず、滑らず、跳ねない
import test, { after, before } from 'node:test';
import assert from 'node:assert/strict';
import { open, pair } from './helper.ts';
let g: Awaited<ReturnType<typeof open>>;
before(async () => { g = await open(); }); after(async () => { await g.close(); assert.deepEqual(g.logs, [], 'コンソールにエラーがない'); });

type V = [number, number, number];
interface Frame { don: number[]; feet: { body: number[]; leg: number[]; knee: number; load: number }[] }
/** 四元数と位置 (q, p) で点を運ぶ */
const at = (m: number[], v: V): V => {
  const [x, y, z, w] = m as [number, number, number, number], c = (a: V, b: V): V => [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]];
  const t = c([x, y, z], v), u = c([x, y, z], [t[0] + w * v[0], t[1] + w * v[1], t[2] + w * v[2]]); return [v[0] + 2 * u[0] + m[4]!, v[1] + 2 * u[1] + m[5]!, v[2] + 2 * u[2] + m[6]!];
};
/** ひざと踵が1コマで進み方をどれだけ変えたか(cm)と、両足の荷重の和の最小(kg) */
const measure = (r: Frame[]) => {
  let jump = 0; const least = Math.min(...r.map((x) => x.feet[0]!.load + x.feet[1]!.load));
  for (const f of [0, 1]) { for (const k of [r.map((x) => at(x.feet[f]!.leg, [0, 46.5, 4.9])), r.map((x) => at(x.feet[f]!.body, [0, 2, 2.5]))]) for (let i = 2; i < k.length; i++) jump = Math.max(jump, dist(k[i]!, [0, 1, 2].map((c) => 2 * k[i - 1]![c]! - k[i - 2]![c]!) as V)); }
  return { jump, least };
};
const dist = (a: V, b: V) => Math.hypot(a[0] - b[0], a[1] - b[1], a[2] - b[2]);
for (const [type, heel] of [['pumps', 8], ['stiletto', 12], ['flatSandal', 1], ['kneeBoot', 8]] as const) test(`${type} を片足ずつ脱ぎ履きし、支える足が浮かず、滑らず、跳ねない`, async () => {
  for (const dir of [0, 1]) {
    const r = await g.page.evaluate((x) => (globalThis as any).__fa.donTrack(x), { params: { shoe: pair({ type, heel }) }, dir }) as Frame[];
    assert.deepEqual(r.at(-1)!.don, [dir, dir], '両足とも終わる'); assert.ok(r.length < 620, `長すぎない ${r.length}`);
    const moving = (x: Frame, f: number) => x.don[f]! > 0.02 && x.don[f]! < 0.98; let slip = 0; const { jump, least } = measure(r);
    assert.ok(!r.some((x) => moving(x, 0) && moving(x, 1)), '同時には動かさない'); const bend = heel > 4 ? 0.9 : 0.45; assert.ok([0, 1].every((f) => r.some((x) => moving(x, f) && x.feet[f]!.knee > bend)), 'ひざを曲げて足を抜く');
    for (const f of [0, 1]) {
      // 着地の直前からは次の足へ体重を移し始めるので、それより前の、片足で支えている間を見る
      const hold = r.filter((x) => x.don[1 - f]! > (dir ? 0.02 : 0.08) && x.don[1 - f]! < (dir ? 0.92 : 0.98)).map((x) => at(x.feet[f]!.body, [0, 1, 16.4])); slip = Math.max(slip, ...hold.map((p) => Math.hypot(p[0] - hold[0]![0], p[2] - hold[0]![2])));
    }
    console.log(`  ${type} ${dir ? '履く' : '脱ぐ'}: ${(r.length / 60).toFixed(1)}秒 支える足の滑り ${(slip * 10).toFixed(1)}mm ひざと踵の跳ね ${(jump * 10).toFixed(1)}mm/コマ 両足の荷重の最小 ${least.toFixed(1)}kg`);
    assert.ok(slip < 0.6, `滑り ${slip}`); assert.ok(jump < 0.9, `跳ね ${jump}`); assert.ok(least > 2, `宙に浮いた ${least}`);
  }
});

for (const [name, opt, end] of [['右足だけ脱ぐ', { dir: 0, only: 0 }, [0, 1]], ['左足だけ脱ぐ', { dir: 0, only: 1 }, [1, 0]], ['片足を抜く途中で履き直す', { dir: 0, flip: 110 }, [1, 1]], ['2足目の途中で履き直す', { dir: 0, flip: 290 }, [1, 1]], ['履く途中で脱ぐ', { dir: 1, flip: 150 }, [0, 0]]] as const) test(`${name}ときも、宙に浮かず跳ねない`, async () => {
  const r = await g.page.evaluate((x) => (globalThis as any).__fa.donTrack(x), { params: { shoe: pair({ type: 'pumps', heel: 8 }) }, ...opt }) as Frame[]; const { jump, least } = measure(r);
  console.log(`  ${name}: ${(r.length / 60).toFixed(1)}秒 ひざと踵の跳ね ${(jump * 10).toFixed(1)}mm/コマ 両足の荷重の最小 ${least.toFixed(1)}kg`);
  assert.deepEqual(r.at(-1)!.don, [...end]); assert.ok(jump < 0.9, `跳ね ${jump}`); assert.ok(least > 2, `宙に浮いた ${least}`);
});
test('歩いている途中に脱ぎ始めても、数歩で静かに止まり、床で弾まない', async () => {
  for (const lead of [132, 156, 180]) {
    const r = await g.page.evaluate((x) => (globalThis as any).__fa.donTrack(x), { params: { shoe: pair({ type: 'pumps', heel: 10 }), motion: { mode: 'walk' } }, dir: 0, lead, until: 190 }) as Frame[]; const { jump, least } = measure(r);
    const from = r.findIndex((x) => x.don[0]! < 1); console.log(`  歩行${lead}コマ目から: ${(from / 60).toFixed(1)}秒で止まって脱ぎ始める ひざと踵の跳ね ${(jump * 10).toFixed(1)}mm/コマ 両足の荷重の最小 ${least.toFixed(1)}kg`);
    assert.ok(from > 0, '止まって脱ぎ始める'); assert.ok(jump < 0.75, `跳ね ${jump}`); assert.ok(least > 1, `宙に浮いた ${least}`);
  }
});
