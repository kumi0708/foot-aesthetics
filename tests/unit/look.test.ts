import test from 'node:test';
import assert from 'node:assert/strict';
import { packLook, shoeGeometry, HEEL_RANGE, hexToLinear, kelvinToRgb } from '../../src/core/look.ts';
import { LOOKS, applyLook, CAMERAS, PATH, pathAt } from '../../src/core/presets.ts';
import { sanitize } from '../../src/core/store.ts';
import { defaultState, SHOE_TYPE } from '../../src/core/state.ts';
import { shoeMisfit, ringMisfit, ankletNote, warnings } from '../../src/core/fit.ts';

test('全プリセットは検査を通っても値が変わらず、GPU へ渡す値も有限', () => {
  assert.deepEqual(LOOKS.map((l) => l.name), ['Natural Beauty', 'Silk Elegance', 'Motion Beauty', 'Sculptural Beauty', 'Luxury Fashion']);
  for (const l of LOOKS) { const s = applyLook(defaultState(), l.id); assert.deepEqual(sanitize(s), s, l.id); assert.ok(packLook(s, 1920, 1080).every(Number.isFinite), l.id); }
});
test('プリセットは足の形と肌と物理を変えない', () => {
  const d = defaultState(); d.skin.melanin = 0.7; d.anatomy.arch = 1.2; d.physics.gravity = 5;
  for (const l of LOOKS) { const s = applyLook(d, l.id); assert.deepEqual([s.skin, s.anatomy, s.physics], [d.skin, d.anatomy, d.physics]); }
});
test('ヒール高は靴の種類ごとの範囲に収まる', () => {
  for (const t of SHOE_TYPE) for (const heel of [-5, 0, 7, 99]) { const g = shoeGeometry({ ...defaultState().shoe[0], type: t, heel }); assert.ok(g.heel >= HEEL_RANGE[t][0] && g.heel <= HEEL_RANGE[t][1]); }
});
test('サイズ不適合を判定する', () => {
  const s = defaultState(); const p = { ...s.shoe[0], type: 'pumps' as const };
  assert.equal(shoeMisfit(p), null); assert.ok(shoeMisfit({ ...p, size: 0.9 })); assert.ok(shoeMisfit({ ...p, size: 1.1 })); assert.ok(shoeMisfit({ ...p, width: 0.9 })); assert.equal(shoeMisfit({ ...p, type: 'none', size: 0.5 }), null);
  const r = { ...s.toeRing[0], on: true }; assert.equal(ringMisfit(r), null); assert.ok(ringMisfit({ ...r, position: 0.9 }));
  assert.ok(ankletNote({ ...s.anklet[0], type: 'bangle', slack: 5 }));
  assert.deepEqual(warnings(s), []); s.shoe[1] = { ...p, size: 0.9 }; assert.match(warnings(s)[0]!, /^左足/);
});
test('色の変換', () => { assert.deepEqual(hexToLinear('#000000'), [0, 0, 0]); assert.ok(Math.abs(hexToLinear('#ffffff')[1] - 1) < 1e-6); assert.ok(kelvinToRgb(3000)[0] > kelvinToRgb(3000)[2]); });
test('自動撮影の道筋は切れ目がなく、カメラは床の上にある', () => {
  assert.equal(CAMERAS.length, 12); assert.deepEqual(pathAt(0).map((v) => +v!.toFixed(6)), [...PATH[0]!]);
  let p = pathAt(0); for (let i = 1; i <= 2000; i++) { const q = pathAt(i / 2000); // 見た目の速さは、被写体までの距離に対する移動量で決まる
    assert.ok(Math.hypot(q[0] - p[0], q[1] - p[1], q[2] - p[2]) / Math.hypot(q[0] - q[3], q[1] - q[4], q[2] - q[5]) < 0.02, String(i)); assert.ok(q[1] > 3); p = q; }
});
