import test, { after, before } from 'node:test';
import assert from 'node:assert/strict';
import { bodyPatch, FLESH } from '../../src/anatomy/body.ts';
import { RULES } from '../../src/core/controls.ts';
import { open, pair } from './helper.ts';
let g: Awaited<ReturnType<typeof open>>;
before(async () => { g = await open(); }); after(async () => { await g.close(); assert.deepEqual(g.logs, [], 'コンソールにエラーがない'); });

const end = (k: 'min' | 'max') => Object.fromEntries([...Object.keys(FLESH), 'ankle'].map((n) => [n, (RULES.get(`anatomy.${n}`) as { min: number; max: number })[k]]));
const shapes = { 最も細い: end('min'), 最も太い: end('max'), ふっくら: bodyPatch('full') };
for (const [name, anatomy] of Object.entries(shapes)) {
  test(`${name}肉付きでも、素足で静かに立ち、歩いても関節が外れない`, async () => {
    const a = await g.sim({ params: { anatomy, motion: { mode: 'neutral' } }, seconds: 3.5, settle: 2 }), b = await g.sim({ params: { anatomy, motion: { mode: 'walk' } }, seconds: 3 });
    console.log(`  ${name}: 立位の速度 ${a.max.speed.toFixed(2)}cm/s 沈み ${(a.max.penetration * 10).toFixed(2)}mm 歩行の骨のずれ ${(b.max.jointError * 10).toFixed(2)}mm 沈み ${(b.max.penetration * 10).toFixed(2)}mm`);
    assert.ok(a.max.penetration > 0 && b.max.penetration > 0 && a.last.every((d) => d.loadKg > 5), '床に立った状態を測れている');
    assert.ok(a.finite && b.finite, [...a.bad, ...b.bad].join()); assert.ok(a.max.speed < 3, `速度 ${a.max.speed}`); assert.ok(a.max.penetration < 0.6, `沈み ${a.max.penetration}`); assert.ok(b.max.jointError < 0.6, `骨 ${b.max.jointError}`); assert.ok(b.max.penetration < 1, `沈み ${b.max.penetration}`);
  });
  for (const type of ['stiletto', 'bootie', 'thighBoot']) test(`${name}肉付きで ${type} を履いても、靴とタイツがずれず、アンクレットが食い込まない`, async () => {
    const anklet = type !== 'stiletto' ? {} : { anklet: pair({ type: 'pearl', thickness: 2.2, slack: 14 }) };
    const r = await g.sim({ params: { anatomy, shoe: pair({ type }), textile: pair({ type: 'tights' }), ...anklet }, seconds: 2.5, settle: 1.2, read: ['cloth0', 'clothK', 'jewel', 'jc'] });
    const x = r.data.cloth0!, k = r.data.clothK!, J = r.data.jewel!, C = r.data.jc!; let drift = 0, pen = -9;
    for (let i = 0; i < 40 * 78 * 2; i++) drift = Math.max(drift, Math.hypot(x[i * 4]! - k[i * 8 + 4]!, x[i * 4 + 1]! - k[i * 8 + 5]!, x[i * 4 + 2]! - k[i * 8 + 6]!));
    if (type === 'stiletto') for (const st of [0, 3]) for (let i = 0; i < 64; i++) { const a = (st * 72 + 8 + i) * 4, c = (st * 65 + i) * 4; pen = Math.max(pen, C[c + 3]! - (J[a]! * C[c]! + J[a + 1]! * C[c + 1]! + J[a + 2]! * C[c + 2]!)); }
    console.log(`  ${name} ${type}: 靴のずれ ${(r.max.shoeError * 10).toFixed(2)}mm 靴底への沈み ${(r.max.shoeViolation * 10).toFixed(2)}mm 布のずれ ${(drift * 10).toFixed(1)}mm${pen > -9 ? ` 鎖の貫通 ${(pen * 10).toFixed(2)}mm` : ''}`);
    assert.ok(r.finite, r.bad.join()); assert.ok(r.last.every((d) => d.shoeState === 1)); assert.ok(r.max.shoeError < 0.3, `靴 ${r.max.shoeError}`); assert.ok(r.max.jointError < 0.6, `骨 ${r.max.jointError}`);
    assert.ok(drift > 0 && drift < 1.6, `布 ${drift}`); assert.ok(pen < 0.05, `鎖 ${pen}`);
  });
}
test('体型を変えると、脚の見た目の太さが順に変わる', async () => {
  // 背景より明るい画素を脚として数える
  const area = async (id: string) => { const p = await g.shot({ view: [-104, 13, 28, 0.5, 15.8, 9, 25, 0.9], sim: 0.5, frames: 16, params: { anatomy: bodyPatch(id), motion: { mode: 'neutral' }, photo: { bg: '#101010', bg2: '#101010', floor: 'glass' } } }); return p.slice(0, 64 * 36).filter((v) => v > 60).length; };
  const a = [await area('slender'), await area('standard'), await area('full')];
  console.log(`  脚の画素数 ほっそり ${a[0]} 標準 ${a[1]} ふっくら ${a[2]}`); assert.ok(a[0]! < a[1]! && a[1]! < a[2]!, a.join());
});
test('つまみで少しずつ変えても、一度に変えたときと同じ形になる', async () => {
  // 画像は光の標本の揺れで毎回わずかに違うので、形を決める数値そのものを比べる
  const end = { ...bodyPatch('full'), toeLength: 1.02 }, near = { ...end, volume: 1.14, toeWidth: 0.99, toeLength: 1.01, calf: 1 }, far = { ...bodyPatch('slender'), toeLength: 0.9 }, keys = ['tab', 'skel', 'shape', 'pose', 'poseShoe'];
  for (const [name, more] of Object.entries({ 素足: {}, 靴とアンクレット: { shoe: pair({ type: 'openToe' }), anklet: pair({ type: 'slim' }) } })) {
    const run = (anatomy: object) => g.sim({ params: { anatomy, motion: { mode: 'neutral' }, ...more }, seconds: 1.5, read: keys });
    await run(far); const a = await run(end); await run(near); const b = await run(end);
    for (const k of keys) { const x = a.data[k]!, y = b.data[k]!; const d = Math.max(...x.map((v, i) => Math.abs(v - y[i]!)).filter(Number.isFinite)); console.log(`  ${name} ${k}: 差 ${d.toExponential(1)}`); assert.ok(x.length > 50 && d < 1e-3, `${name} ${k} ${d}`); }
  }
});
test('歩きながら肉付きを変え続けても、関節が外れず動きが途切れない', async () => {
  const r = await g.page.evaluate(async ([a, b]: any) => {
    const { engine } = (globalThis as any).__fa, st = structuredClone((globalThis as any).__state), ph = engine.physics; Object.assign(st.anatomy, a); st.motion.mode = 'walk'; for (const s of st.shoe) s.type = 'none'; for (const s of st.anklet) s.type = 'none';
    engine.apply(st); ph.reset(); ph.time = 0; for (let i = 0; i < 120; i += 4) ph.run(st, 4);
    let joint = 0, back = 0, t = ph.time;
    for (let i = 0; i < 90; i++) { const u = 0.5 - 0.5 * Math.cos(i / 14); for (const k in a) st.anatomy[k] = a[k] + (b[k] - a[k]) * u; engine.apply(st, true); ph.run(st, 1); if (ph.time <= t) back++; t = ph.time; if (i % 5 === 4) for (const d of await ph.diagnose()) joint = Math.max(joint, d.jointError); }
    return { joint, back };
  }, [bodyPatch('slender'), bodyPatch('full')] as const) as { joint: number; back: number };
  console.log(`  骨のずれ ${(r.joint * 10).toFixed(2)}mm 時刻の巻き戻り ${r.back}回`); assert.ok(r.joint > 0 && r.joint < 0.6, `骨 ${r.joint}`); assert.equal(r.back, 0);
});
