import test from 'node:test';
import assert from 'node:assert/strict';
import { buildFootShape, TABLE_FLOATS } from '../../src/anatomy/shape.ts';
import { buildSkeleton, BONES, SKEL_VEC4 } from '../../src/anatomy/skeleton.ts';
import { defaultState } from '../../src/core/state.ts';
import { RULES } from '../../src/core/controls.ts';

const base = defaultState().anatomy;
const finite = (a: ArrayLike<number>) => Array.from(a).every(Number.isFinite);
test('形状表と骨格は有限値で、既定の大きさに収まる', () => {
  const s = buildFootShape(base); assert.equal(s.tables.length, TABLE_FLOATS); assert.ok(finite(s.tables));
  const k = buildSkeleton(s); assert.equal(k.data.length, SKEL_VEC4 * 4); assert.ok(finite(k.data)); assert.equal(k.rest.length, BONES.length);
});
test('操作できる端の値を全て組み合わせても形状が壊れない', () => {
  const rs = [...RULES].filter(([k, c]) => k.startsWith('anatomy.') && c.k === 'range') as [string, { min: number; max: number }][];
  assert.ok(rs.length >= 6);
  for (let m = 0; m < 1 << rs.length; m++) {
    const a: any = { ...base }; rs.forEach(([k, c], i) => { a[k.slice(8)] = m >> i & 1 ? c.max : c.min; });
    const s = buildFootShape(a); assert.ok(finite(s.tables), JSON.stringify(a)); assert.ok(finite(buildSkeleton(s).data), JSON.stringify(a));
  }
});
test('趾は5本で、母趾から小趾へ順に短くなり、第2趾から外側へ付け根が後ろへ下がる', () => {
  const t = buildFootShape(base).toes; assert.equal(t.length, 5);
  for (let i = 1; i < 5; i++) assert.ok(t[i]!.tip < t[i - 1]!.tip, String(i));
  for (let i = 2; i < 5; i++) assert.ok(t[i]!.mtp[2] < t[i - 1]!.mtp[2], String(i));
});
test('同じ設定からは同じ形状ができる', () => { assert.deepEqual(buildFootShape(base).tables, buildFootShape({ ...base }).tables); });
