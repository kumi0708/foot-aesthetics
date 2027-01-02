// 座る姿勢の計算。節目の姿勢で足首・ひざ・股関節がつながり、途中で飛ばないことを確かめる
import test from 'node:test';
import assert from 'node:assert/strict';
import { ankleAt, cutRing, isSeat, kneeAt, SEATS, seatPose, seatTime, soleOf } from '../../src/core/sit.ts';
import { MOTION } from '../../src/core/state.ts';
test('座る動作は、動作の一覧の末尾に並ぶ', () => { assert.deepEqual(MOTION.slice(-3), [...SEATS]); assert.ok(!isSeat('walk')); });
for (const k of SEATS) test(`${k}: 立った姿から始まり、途中で値が飛ばない`, () => {
  const a = seatPose(k, 0); for (const l of a.legs) { assert.equal(l[0], 0); assert.equal(l[1], 0); assert.ok(Math.abs(l[8]!) < 0.2); }
  for (let t = 0, p = a; t < seatTime(k) + 1; t += 1 / 60) { const q = seatPose(k, t); q.legs.forEach((l, f) => l.forEach((v, c) => { assert.ok(Number.isFinite(v)); assert.ok(Math.abs(v - p.legs[f]![c]!) < 3, `${t} ${c}`); })); p = q; }
});
test('正座のひざは、ヒールの有無によらず床の高さに着く', () => {
  for (const s of [undefined, [soleOf(9, 0), soleOf(9, 0)] as const]) for (const l of seatPose('seiza', 9, 0, 0, s).legs) { const k = kneeAt(ankleAt(l[0]!, l[1]!, l[2]!), l[3]!); assert.ok(Math.abs(k[0] - 4.4) < 0.1, `${k[0]}`); }
});
test('切れ口は、立つと太ももの高さ、座ると低く後ろに移る', () => {
  const h = (r: number[][]) => r.reduce((a, p) => a + p[1]!, 0) / r.length, z = (r: number[][]) => r.reduce((a, p) => a + p[2]!, 0) / r.length;
  const stand = cutRing(null), P = seatPose('sit', 5), sit = cutRing(P.legs[0], P.shift); assert.ok(Math.abs(h(stand) - 70.6) < 0.5); assert.ok(h(sit) < 54 && h(sit) > 42, `${h(sit)}`); assert.ok(z(sit) < z(stand));
});
