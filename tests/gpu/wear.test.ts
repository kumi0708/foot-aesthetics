import test, { after, before } from 'node:test';
import assert from 'node:assert/strict';
import { open, pair } from './helper.ts';
let g: Awaited<ReturnType<typeof open>>;
before(async () => { g = await open(); }); after(async () => { await g.close(); assert.deepEqual(g.logs, [], 'コンソールにエラーがない'); });

for (const type of ['stiletto', 'pumps', 'heelSandal', 'openToe', 'ballet', 'sneaker', 'bootie', 'wedge', 'clearHeel', 'flatSandal', 'midBoot', 'kneeBoot', 'ridingBoot', 'laceBoot', 'westernBoot', 'slouchBoot', 'overKnee', 'thighBoot', 'heelBoot']) test(`${type} を履いて立つと、足と靴がずれない`, async () => {
  const r = await g.sim({ params: { shoe: pair({ type }) }, seconds: 2.5, settle: 1.2 });
  console.log(`  ${type}: 靴のずれ ${(r.max.shoeError * 10).toFixed(1)}mm 骨のずれ ${(r.max.jointError * 10).toFixed(1)}mm`);
  assert.ok(r.finite, r.bad.join()); assert.ok(r.max.shoeError < 0.3, `靴 ${r.max.shoeError}`); assert.ok(r.max.jointError < 0.6, `骨 ${r.max.jointError}`); assert.ok(r.max.penetration < 0.6, `中底への沈み ${r.max.penetration}`); assert.ok(r.last.every((d) => d.shoeState === 1));
});
test('ヒールで歩いても靴が脱げない', async () => {
  const r = await g.sim({ params: { shoe: pair({ type: 'pumps' }), motion: { mode: 'walk' } }, seconds: 4 });
  console.log(`  歩行: 靴のずれ ${(r.max.shoeError * 10).toFixed(1)}mm`); assert.ok(r.finite); assert.ok(r.max.shoeError < 0.6); assert.ok(r.max.jointError < 1.0);
});
// 本底の厚みは約3mm。平底の靴は踵接地の瞬間だけ深くなるが、底も厚い
for (const [type, mode, limit] of [['heelSandal', 'toeCurl', 0.3], ['flatSandal', 'toeCurl', 0.3], ['clearHeel', 'toeCurl', 0.3], ['heelSandal', 'tiptoe', 0.3], ['heelSandal', 'pointe', 0.35], ['heelSandal', 'walk', 0.5], ['flatSandal', 'walk', 0.8]] as const) test(`${type} で ${mode} をしても、趾が靴底を突き抜けない`, async () => {
  const r = await g.sim({ params: { shoe: pair({ type }), motion: { mode } }, seconds: 4 });
  console.log(`  ${type} ${mode}: 中底への沈み ${(r.max.shoeViolation * 10).toFixed(1)}mm`); assert.ok(r.finite, r.bad.join()); assert.ok(r.max.shoeViolation < limit, `沈み ${r.max.shoeViolation}`);
});
test('脱いだ靴は床に静かに残る', async () => {
  const r = await g.sim({ params: { shoe: pair({ type: 'pumps' }) }, seconds: 9, don: 0, read: ['shoeP'] });
  assert.ok(r.finite); assert.deepEqual(r.don, [0, 0]); for (const f of [0, 1]) { const y = r.data.shoeP![f * 28 + 5]!; console.log(`  高さ ${y.toFixed(2)}cm`); assert.ok(Math.abs(y) < 3, `高さ ${y}`); }
});
test('足を抜く途中も、靴は床の位置に留まり足が突き抜けない', async () => {
  for (const seconds of [1.5, 2.2, 3.0, 4.8]) {
    const r = await g.sim({ params: { shoe: pair({ type: 'pumps' }) }, seconds, settle: 0.2, don: 0, read: ['shoeP'] });
    const move = Math.max(...[0, 1].map((f) => Math.hypot(...r.data.shoeP!.slice(f * 28 + 4, f * 28 + 7)))); const v = Math.max(...r.last.map((d) => d.shoeViolation));
    console.log(`  ${seconds}秒: 置いた位置からのずれ ${move.toFixed(2)}cm 足の突き出し ${(v * 10).toFixed(1)}mm`); assert.ok(r.finite); assert.ok(move < 3, `ずれ ${move}`); assert.ok(v < 0.8, `突き出し ${v}`);
  }
});
test('小さすぎる靴は履けない', async () => { const r = await g.sim({ params: { shoe: pair({ type: 'pumps', size: 0.9 }) }, seconds: 9 }); assert.ok(r.finite); assert.deepEqual(r.misfit, [true, true]); assert.deepEqual(r.don, [0, 0]); });

for (const type of ['slim', 'double', 'rope', 'diamond', 'pearl', 'bangle']) test(`アンクレット ${type} は伸びず、皮膚へ食い込まない`, async () => {
  const r = await g.sim({ params: { anklet: pair({ type, thickness: 2.2, slack: 14 }), motion: { mode: 'ankleCircle', amount: 0.6 } }, seconds: 2.5, read: ['jewel', 'jc'] });
  assert.ok(r.finite, r.bad.join()); const J = r.data.jewel!, C = r.data.jc!; let pen = 0, lo = 9, hi = 0, per = 0;
  for (const st of [0, 3]) {
    const p = Array.from({ length: 64 }, (_, i) => J.slice((st * 72 + 8 + i) * 4, (st * 72 + 8 + i) * 4 + 3)); const len = p.map((a, i) => Math.hypot(...a.map((v, k) => v - p[(i + 1) % 64]![k]!)));
    const m = J[st * 72 * 4 + 1]!; const tot = len.reduce((a, b) => a + b) / (m * 64); per = Math.max(per, tot); for (const l of len) { lo = Math.min(lo, l / m); hi = Math.max(hi, l / m); }
    p.forEach((a, i) => { const c = C.slice((st * 65 + i) * 4, (st * 65 + i) * 4 + 4); pen = Math.max(pen, c[3]! - (a[0]! * c[0]! + a[1]! * c[1]! + a[2]! * c[2]!)); });
  }
  console.log(`  ${type}: 全長 ${per.toFixed(3)}倍 自然長に対する区間長 ${lo.toFixed(3)}〜${hi.toFixed(3)}倍 芯の貫通 ${(pen * 10).toFixed(2)}mm`); assert.ok(per > 0.9 && per < 1.03 && hi < (type === 'bangle' ? 1.01 : 1.2) && lo > (type === 'bangle' ? 0.99 : 0.8), `${lo} ${hi}`); assert.ok(pen < 0.05, `貫通 ${pen}`);
});
test('鎖とチャームは静かに垂れて止まる', async () => {
  const r = await g.sim({ params: { anklet: pair({ type: 'slim', charm: 'heart' }) }, seconds: 3, read: ['jewel', 'jv'] }); const J = r.data.jewel!, V = r.data.jv!; let v = 0;
  for (let i = 0; i < 65; i++) v = Math.max(v, Math.hypot(...V.slice(i * 4, i * 4 + 3))); const drop = J[(8 + 23) * 4 + 1]! - J[17]!; console.log(`  最大速度 ${v.toFixed(2)}cm/s チャームは鎖の ${drop.toFixed(2)}cm 下`); assert.ok(v < 3, `速度 ${v}`); assert.ok(drop > 0.3);
});
test('タイツ・靴・宝飾の同時装着でも NaN が出ない', async () => {
  const r = await g.sim({ params: { textile: pair({ type: 'tights' }), shoe: pair({ type: 'heelSandal' }), anklet: pair({ type: 'pearl', charm: 'star' }), toeRing: pair({ on: true, gem: true }), motion: { mode: 'walk' } }, seconds: 3 }); assert.ok(r.finite, r.bad.join());
});
