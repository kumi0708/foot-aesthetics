import test from 'node:test';
import assert from 'node:assert/strict';
import { BODIES, bodyOf, bodyPatch, FLESH, legFlesh, legRoom, thighFlesh } from '../../src/anatomy/body.ts';
import { buildFootShape, HEADER, LOFTS, MAX_ROWS, ROW_STRIDE, TABLE_FLOATS } from '../../src/anatomy/shape.ts';
import { buildSkeleton, BONES, SKEL_VEC4 } from '../../src/anatomy/skeleton.ts';
import { defaultState } from '../../src/core/state.ts';
import { RULES } from '../../src/core/controls.ts';

const base = defaultState().anatomy;
const finite = (a: ArrayLike<number>) => Array.from(a).every(Number.isFinite);
test('形状表と骨格は有限値で、既定の大きさに収まる', () => {
  const s = buildFootShape(base); assert.equal(s.tables.length, TABLE_FLOATS); assert.ok(finite(s.tables));
  const k = buildSkeleton(s); assert.equal(k.data.length, SKEL_VEC4 * 4); assert.ok(finite(k.data)); assert.equal(k.rest.length, BONES.length);
});
/** 隣り合う断面で半径が急に変わらず、裏返りもないこと */
const sound = (t: Float32Array) => { for (let l = 0; l < LOFTS; l++) { const o = l * (HEADER + MAX_ROWS * ROW_STRIDE), n = t[o]!; for (let r = 1; r < n - 1; r++) { const q = o + HEADER + r * ROW_STRIDE; if (!(t[q + 2]! > 0.1 && t[q + 3]! > 0.1)) return false; } } return true; };
test('操作できる端の値を組み合わせても形状が壊れない', () => {
  const rs = [...RULES].filter(([k, c]) => k.startsWith('anatomy.') && c.k === 'range') as [string, { min: number; max: number }][];
  assert.ok(rs.length >= 6);
  const check = (pick: (i: number) => number) => {
    const a: any = { ...base }; rs.forEach(([k, c], i) => { const p = pick(i); if (p >= 0) a[k.slice(8)] = p ? c.max : c.min; });
    const s = buildFootShape(a); assert.ok(finite(s.tables) && sound(s.tables), JSON.stringify(a)); assert.ok(finite(buildSkeleton(s).data), JSON.stringify(a));
    for (const y of [20, 25, 28, 31, 34, 38]) { const f = legFlesh(a, y); assert.ok(f.inner <= 1.3 && f.outer <= 1.3 && f.back <= 1.36, JSON.stringify(a)); }
  };
  // 項目が多く総当たりはできないので、全て端・2項目ずつの全組・乱数で選んだ端の組を調べる
  check(() => 0); check(() => 1);
  for (let i = 0; i < rs.length; i++) for (let j = 0; j < i; j++) for (let m = 0; m < 4; m++) check((n) => (n === i ? m & 1 : n === j ? m >> 1 : -1));
  let seed = 7; const rnd = () => (seed = (seed * 48271) % 2147483647) / 2147483647;
  for (let n = 0; n < 1500; n++) check(() => (rnd() < 0.5 ? 0 : 1));
});
test('趾は5本で、母趾から小趾へ順に短くなり、第2趾から外側へ付け根が後ろへ下がる', () => {
  const t = buildFootShape(base).toes; assert.equal(t.length, 5);
  for (let i = 1; i < 5; i++) assert.ok(t[i]!.tip < t[i - 1]!.tip, String(i));
  for (let i = 2; i < 5; i++) assert.ok(t[i]!.mtp[2] < t[i - 1]!.mtp[2], String(i));
});
test('同じ設定からは同じ形状ができる', () => { assert.deepEqual(buildFootShape(base).tables, buildFootShape({ ...base }).tables); });
test('肉付きの各項目は、それぞれ形を変える', () => {
  const t0 = buildFootShape(base).tables;
  for (const k of Object.keys(FLESH) as (keyof typeof FLESH)[]) { if (k === 'malleolus' || k === 'kneecap' || k === 'muscle') continue;   // 断面表ではなく、シェーダーへ直接渡す
    const c = RULES.get(`anatomy.${k}`) as { max: number }; assert.ok(c, k); assert.notDeepEqual(buildFootShape({ ...base, [k]: c.max }).tables, t0, k); }
});
test('ふくらはぎと足首の太さは別々に効き、標準では立ち幅を変えない', () => {
  const calf = { ...base, calf: 1.2 }, ankle = { ...base, ankle: 1.15 };
  assert.ok(legFlesh(calf, 28).inner > 1.15); assert.equal(legFlesh(calf, 11).inner, 1); assert.ok(legFlesh(ankle, 11).inner > 1.1); assert.equal(legFlesh(ankle, 28).inner, 1);
  assert.equal(legRoom(base), 0); assert.ok(legRoom(calf) > 0.8);
});
test('体型のひな形は範囲内にあり、選んだ体型を見分けられる', () => {
  for (const b of BODIES) { const a = { ...base, ...bodyPatch(b.id) }; assert.equal(bodyOf(a), b.id); for (const [k, v] of Object.entries(bodyPatch(b.id))) { const c = RULES.get(`anatomy.${k}`) as { min: number; max: number }; assert.ok(v >= c.min && v <= c.max, `${b.id}.${k}`); } }
  assert.equal(bodyOf(base), 'standard'); assert.equal(bodyOf({ ...base, calf: 1.01 }), undefined);
});

test('太ももは、ひざから上へ滑らかに太くなり、どの体型でも距離場の箱に収まる', () => {
  const at = (k: 'min' | 'max') => ({ ...base, ...Object.fromEntries(Object.keys(FLESH).map((n) => { const r = RULES.get(`anatomy.${n}`) as { min: number; max: number }; return [n, r[k]]; })) });
  const rows = (a: typeof base, id: number) => { const t = buildFootShape(a).tables, o = id * (HEADER + MAX_ROWS * ROW_STRIDE) + HEADER; return Array.from({ length: 36 }, (_, i) => [...t.slice(o + i * ROW_STRIDE, o + (i + 1) * ROW_STRIDE)]); };
  for (const a of [base, at('min'), at('max'), ...BODIES.map((b) => ({ ...base, ...bodyPatch(b.id) }))]) {
    const r = rows(a, LOFTS - 1).map((x) => (x[2]! + x[3]!) / 2);
    assert.ok(r.every((x) => x > 2.5 && x < 9), r.join()); assert.ok(r[33]! > r[13]! * 1.12, `${r[33]} ${r[13]}`);
    // 隣り合う断面の太さの変わり方が急でない(段や節が出ない)
    for (let i = 2; i < r.length; i++) assert.ok(Math.abs(r[i]! - 2 * r[i - 1]! + r[i - 2]!) < 0.16, `${i}: ${r[i]}`);
    // 前側の範囲には、ひざ頭などの余白 1.05cm が含まれる
    for (const [x0, x1, z0, z1] of buildFootShape(a).legBox) assert.ok(x0 > -12.3 && x1 < 8.3 && z0 > -5.6 && z1 - 1.05 < 13.9, [x0, x1, z0, z1].join());
  }
  assert.ok(thighFlesh(at('max'), 66).front > thighFlesh(base, 66).front);
});
