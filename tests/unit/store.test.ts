import test from 'node:test';
import assert from 'node:assert/strict';
import { Store, sanitize } from '../../src/core/store.ts';
import { defaultState } from '../../src/core/state.ts';
import { RULES, ruleKey, STUDIOS } from '../../src/core/controls.ts';
import { getPath } from '../../src/core/store.ts';

test('設定は JSON を経由しても変わらない', () => {
  const a = new Store(); a.set('skin.melanin', 0.6); a.set(['shoe.0.type', 'shoe.1.type'], 'wedge'); a.set('nails.3.color', '#123456');
  const b = new Store(); b.load(a.toJSON());
  assert.deepEqual(b.state, a.state);
});
test('壊れた設定は既定値か範囲内へ直る', () => {
  const d = defaultState();
  const s = sanitize({ skin: { melanin: 1e9, pore: 'x', oil: NaN }, shoe: [{ type: '<script>', color: 'red' }], nails: 'none', motion: { mode: 'fly', paused: 1 }, unknown: 1, __proto__: { bad: 1 } });
  assert.equal(s.skin.melanin, (RULES.get('skin.melanin') as { max: number }).max);
  assert.equal(s.skin.pore, d.skin.pore); assert.equal(s.skin.oil, d.skin.oil);
  assert.equal(s.shoe[0].type, 'none'); assert.equal(s.shoe[0].color, d.shoe[0].color);
  assert.equal(s.nails.length, 10); assert.equal(s.motion.mode, 'stand'); assert.equal(s.motion.paused, false);
  assert.deepEqual(Object.keys(s), Object.keys(d));
});
test('以前の版の「足首の太さ」は、ひざ下全体の太さとして読み込む', () => {
  const a = sanitize({ anatomy: { ankle: 1.1 } }).anatomy; assert.deepEqual([a.ankle, a.calf, a.knee], [1.1, 1.1, 1.1]);
  const b = sanitize({ anatomy: { ankle: 1.1, calf: 0.9 } }).anatomy; assert.deepEqual([b.calf, b.knee], [0.9, 1]);
});
test('別のファイルや壊れた JSON は読み込まず、今の設定を保つ', () => {
  const s = new Store(); s.set('skin.vein', 1.1); const before = JSON.stringify(s.state);
  for (const t of ['{', 'null', '{}', '{"app":"other","state":{}}']) assert.throws(() => s.load(t));
  assert.equal(JSON.stringify(s.state), before);
});
test('取り消しとやり直し。連続した同じ項目は1手にまとまる', () => {
  const s = new Store(); const v0 = s.state.skin.oil;
  for (const v of [0.1, 0.2, 0.3]) s.set('skin.oil', v);
  s.set('skin.blush', 0.4);
  s.undo(); assert.equal(s.state.skin.oil, 0.3); s.undo(); assert.equal(s.state.skin.oil, v0); assert.equal(s.canUndo, false);
  s.redo(); s.redo(); assert.equal(s.state.skin.blush, 0.4); assert.equal(s.canRedo, false);
  s.undo(); s.set('skin.vein', 1.2); assert.equal(s.canRedo, false);
});
test('全初期化は既定値へ戻り、取り消せる', () => {
  const s = new Store(); s.set('photo.floor', 'wood'); s.reset(); assert.deepEqual(s.state, defaultState()); s.undo(); assert.equal(s.state.photo.floor, 'wood');
});
test('全ての操作項目が実在の設定を指し、既定値が範囲内にある', () => {
  const d = defaultState(); let n = 0;
  for (const st of STUDIOS) for (const c of st.ctls as any[]) {
    const key: string | undefined = c.path ?? c.p; if (!key) continue; n++;
    const p = key.replace('.$', '.0').replace('.#', '.0').replace('.*', '.0'); const v = getPath(d, p);
    assert.notEqual(v, undefined, p);
    if (c.k === 'range') assert.ok(v >= c.min && v <= c.max, `${p}=${v}`);
    if (c.k === 'select') assert.ok(c.options.some(([o]: [string]) => o === String(v)), `${p}=${v}`);
    assert.ok(RULES.has(ruleKey(p)), p);
  }
  assert.ok(n > 60, `操作項目 ${n}`);
});
