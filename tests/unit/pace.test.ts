import assert from 'node:assert/strict';
import { test } from 'node:test';
import { DT, Scaler, stride } from '../../src/core/pace.ts';

test('動きは、画面に出た間隔と同じだけ進む', () => {
  for (const ms of [6.9, 8.3, 11.1, 20, 21.5, 25, 33.3, 41.7, 50, 60]) { const s = stride(ms / 1000); assert.ok(Math.abs(s.steps * s.pace * DT - ms / 1000) < 1e-9, `${ms}ms`); assert.ok(s.steps <= 3 && s.pace <= 1.2501 && s.pace > 0); }
});
test('60Hz の画面では、時計の揺れがあっても1歩ずつ進む', () => { for (const ms of [14, 16, 16.67, 17.4, 19.3]) assert.deepEqual(stride(ms / 1000), { steps: 1, pace: 1 }); });
test('長く止まった後も、動きが大きく飛ばない', () => { const s = stride(0.1); assert.ok(s.steps * s.pace * DT <= 0.0626); });
test('動作中の解像度は、境目の重さでも行き来しない', () => {
  // 1枚の時間が画素数に比例する画面。30秒のあいだ0.5秒ごとに判断する
  for (const full of [8, 14, 20, 30, 45, 70]) {
    const s = new Scaler(1); let n = 0; for (let t = 0; t < 30; t += 0.5) if (s.feed(1 + full * s.value ** 2 * (1 + 0.06 * Math.sin(t * 3)), t)) n++;
    assert.ok(n <= 4, `重さ ${full}: ${n}回`); assert.ok(1 + full * s.value ** 2 < 16 || s.value <= 0.36, `重さ ${full}: 倍率 ${s.value}`);
  }
});
