// 座る姿勢の計算。節目の姿勢で足首・ひざ・股関節がつながり、途中で飛ばないことを確かめる
import test from 'node:test';
import assert from 'node:assert/strict';
import { ankleAt, isSeat, kneeAt, SEATS, seatPose, seatTime, soleOf } from '../../src/core/sit.ts';
import { defaultState, MOTION } from '../../src/core/state.ts';
import { sanitize } from '../../src/core/store.ts';
import { applyLook, LOOKS, viewFor } from '../../src/core/presets.ts';
test('座る動作は、動作の一覧の末尾に並ぶ', () => { assert.deepEqual(MOTION.slice(-3), [...SEATS]); assert.ok(!isSeat('walk')); });
for (const k of SEATS) test(`${k}: 立った姿から始まり、途中で値が飛ばない`, () => {
  const a = seatPose(k, 0); for (const l of a.legs) { assert.equal(l[0], 0); assert.equal(l[1], 0); assert.ok(Math.abs(l[8]!) < 0.2); }
  for (let t = 0, p = a; t < seatTime(k) + 1; t += 1 / 60) { const q = seatPose(k, t); q.legs.forEach((l, f) => l.forEach((v, c) => { assert.ok(Number.isFinite(v)); assert.ok(Math.abs(v - p.legs[f]![c]!) < 3, `${t} ${c}`); })); p = q; }
});
test('正座のひざは、ヒールの有無によらず床の高さに着く', () => {
  for (const s of [undefined, [soleOf(9, 0), soleOf(9, 0)] as const]) for (const l of seatPose('seiza', 9, 0, 0, s).legs) { const k = kneeAt(ankleAt(l[0]!, l[1]!, l[2]!), l[3]!); assert.ok(Math.abs(k[0] - 3.8) < 0.1, `${k[0]}`); }
});
test('スカートは既定でオフ。古い保存データもオフで補い、世界観を替えても選んだ状態を保つ', () => {
  assert.equal(defaultState().wear.skirt, false); assert.equal(sanitize({}).wear.skirt, false); assert.equal(sanitize({ wear: { skirt: 'x' } }).wear.skirt, false);
  const s = defaultState(); s.wear.skirt = true; assert.equal(sanitize(s).wear.skirt, true); for (const l of LOOKS) assert.equal(applyLook(s, l.id).wear.skirt, true);
});
test('自分視点は真下を向かず、画面の上が前を保つ', () => {
  for (const m of MOTION) for (const tall of [false, true]) for (const skirt of [false, true]) { const v = viewFor(m, true, tall, skirt), a = Math.atan2(v[5] - v[2], v[1] - v[4]) * 180 / Math.PI; assert.ok(a > 1.5, `${m} ${tall} ${skirt}: 前へ${a.toFixed(2)}度`); }
});
