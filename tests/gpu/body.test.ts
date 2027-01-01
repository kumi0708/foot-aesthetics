import test, { after, before } from 'node:test';
import assert from 'node:assert/strict';
import { open, pair } from './helper.ts';
let g: Awaited<ReturnType<typeof open>>;
before(async () => { g = await open(); }); after(async () => { await g.close(); assert.deepEqual(g.logs, [], 'コンソールにエラーがない'); });
const log = (n: string, r: any) => console.log(`  ${n}: 骨のずれ ${(r.max.jointError * 10).toFixed(1)}mm 沈み ${(r.max.penetration * 10).toFixed(1)}mm 速度 ${r.max.speed.toFixed(0)}cm/s`);

test('立位は静かに釣り合い、体重を床で受ける', async () => {
  const r = await g.sim({ params: { motion: { mode: 'neutral' } }, seconds: 4, settle: 2 }); log('立位', r);
  assert.ok(r.finite, r.bad.join()); assert.ok(r.max.jointError < 0.15); assert.ok(r.max.penetration < 0.4);
  for (const d of r.last) { assert.ok(d.loadKg > 5, `荷重 ${d.loadKg}`); assert.ok(d.pressure.filter((x) => x > 0).length >= 5); }
});
for (const mode of ['tiptoe', 'heelRaise', 'ankleCircle', 'toeCurl', 'toeSpread', 'walk', 'weightShift', 'pointe', 'manual']) test(`動作 ${mode} で関節が外れず、NaN が出ない`, async () => {
  const r = await g.sim({ params: { motion: { mode, amount: 1, speed: 1.5, heel: 1, toeFlex: 1, toeSpread: 1, ankle: 0.6 } }, seconds: 4 }); log(mode, r);
  assert.ok(r.finite, r.bad.join()); assert.ok(r.max.jointError < 0.6, `関節 ${r.max.jointError}cm`); assert.ok(r.max.penetration < 1.0, `沈み ${r.max.penetration}cm`);
});
test('物理設定の端でも発散しない', async () => {
  for (const v of [{ gravity: 0, load: 0, tissue: 0, muscle: 0, damping: 0, friction: 0 }, { gravity: 20, load: 1, tissue: 1, muscle: 1, damping: 1, friction: 1 }]) {
    const r = await g.sim({ params: { physics: v, motion: { mode: 'heelRaise' } }, seconds: 3 }); log(JSON.stringify(v), r); assert.ok(r.finite); assert.ok(r.max.jointError < 1.0);
  }
});
test('同じ条件からは同じ結果になる', async () => {
  const o = { params: { motion: { mode: 'walk' }, textile: pair({ type: 'tights' }) }, seconds: 1.5, read: ['pose', 'cloth0'] };
  const a = await g.sim(o), b = await g.sim(o);
  for (const k of ['pose', 'cloth0']) { let m = 0; a.data[k]!.forEach((v, i) => { m = Math.max(m, Math.abs(v - b.data[k]![i]!)); }); console.log(`  ${k} 最大差 ${m}`); assert.ok(m < 1e-3, `${k} ${m}`); }
});
