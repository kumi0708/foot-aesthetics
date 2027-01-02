// 動きのブレと、体を床や座面で支えている感じ。肌の動きの追跡が途切れないこと、ひざ・足・太ももが支えから浮かないことを確かめる
import test, { after, before } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { open } from './helper.ts';
import { viewFor } from '../../src/core/presets.ts';
let g: Awaited<ReturnType<typeof open>>;
before(async () => { g = await open(360); }); after(async () => { await g.close(); assert.deepEqual(g.logs, [], 'コンソールにエラーがない'); });

/** 隣り合う肌の画素で、前のコマからの動き(画素)がどれだけ違うか。大きく違う所は、前のコマと位置が合わずににじむ */
const tear = (mode: 'walk' | 'sit' | 'seiza', at: number[]) => g.page.evaluate(async ({ view, mode, at }) => {
  const F = (globalThis as any).__fa, e = F.engine, d = e.device; await F.capture({ view, sim: 1, frames: 1, params: { motion: { mode: 'stand' } } }); const st = (globalThis as any).__state; st.motion.mode = mode;
  const c = document.querySelector('canvas')!; e.resize(c.width, c.height, 1);
  const get = async (n: string, bpp: number) => { const t = e.tex[n], row = Math.ceil(t.width * bpp / 256) * 256, b = d.createBuffer({ size: row * t.height, usage: 9 }), q = d.createCommandEncoder(); q.copyTextureToBuffer({ texture: t }, { buffer: b, bytesPerRow: row }, [t.width, t.height]); d.queue.submit([q.finish()]); await b.mapAsync(1); return { row, w: t.width, h: t.height, a: b.getMappedRange() as ArrayBuffer }; };
  const half = (x: number) => { const s = x >> 15 ? -1 : 1, p = (x >> 10) & 31, m = x & 1023; return p ? s * 2 ** (p - 15) * (1 + m / 1024) : s * m * 2 ** -24; }; const out: { worst: number; n: number }[] = [];
  for (let i = 1; i <= Math.max(...at); i++) {
    e.apply(st); e.frame(st, { steps: 1, moving: true }); if (i % 3 === 0) await d.queue.onSubmittedWorkDone(); if (!at.includes(i)) continue;
    const m = await get('gM', 8), z = await get(`gA${(e.frameIndex - 1) & 1}`, 16), M = new Uint16Array(m.a), Z = new Float32Array(z.a), v: number[] = [];
    for (let y = 2; y < m.h - 2; y += 2) for (let x = 2; x < m.w - 3; x += 2) {
      const a = y * z.row / 4 + x * 4, b = y * m.row / 2 + x * 4; if (Z[a + 1] !== 2 || Z[a + 5] !== 2 || Math.abs(Z[a]! - Z[a + 4]!) > 0.6) continue;
      v.push(Math.hypot((half(M[b]!) - half(M[b + 4]!)) * m.w, (half(M[b + 1]!) - half(M[b + 5]!)) * m.h));
    }
    v.sort((p, q) => p - q); out.push({ worst: v[Math.floor(v.length * 0.998)]!, n: v.length });
  }
  return out;
}, { view: [...viewFor(mode, false, false)].slice(0, 7), mode, at });
for (const [mode, name, at] of [['walk', '歩く', [300, 320, 340]], ['sit', '座る', [50, 90]], ['seiza', '正座', [60, 130, 210]]] as const) test(`${name}間、肌の動きの追跡がひざや太ももで途切れない`, async () => {
  const r = await tear(mode, [...at]); console.log(`  ${name}: ${r.map((x) => x.worst.toFixed(2)).join(' ')} 画素`); for (const x of r) { assert.ok(x.n > 1000, '脚が写っている'); assert.ok(x.worst < 0.35, `${x.worst}画素`); }
});

/** 肌の最も低い点の高さ(mm)。[足, すね, ひざまわり, 太もも裏の座面からの高さ] を左右の順に */
const SRC = `const SHOE_OPEN = false;
${readFileSync('src/shaders/touch.wgsl', 'utf8').split('\n').filter((l) => l.startsWith('@bind')).join('\n').replace('read_write> pose', 'read> pose')}
@bind var<storage, read_write> res: array<atomic<i32>, 8>;
fn put(i: u32, v: f32) { atomicMin(&res[i], i32(v * 1000.0)); }
@compute @workgroup_size(64) fn main(@builtin(global_invocation_id) g: vec3u) {
  let f = g.y % 2u; let j = g.x;
  if (g.y < 2u) {
    let y = 14.0 + 0.9 * f32(j / 32u); let th = TAU * f32(j % 32u) / 32.0; let dir = vec3f(cos(th), 0.0, sin(th)); let c = vec3f(-0.06 * max(y - 50.0, 0.0), y, mix(3.6, KZ, ramp(25.0, 42.0, y))); var r = 1.0;
    for (var k = 0; k < 24; k++) { r -= textureSampleLevel(legT, lin, (c + dir * r - LEG0) / LEXT, 0.0).x * 0.9; }
    let w = fromFoot(f, pose[f].legP.xyz + qrot(pose[f].legQ, kneeBent(kneeV(f), c + dir * r)));
    put(f * 4u + select(2u, 1u, y < 40.0), w.y); if (y > 50.0) { put(f * 4u + 3u, w.y - 41.0); }
  } else {
    let b = pose[f].bodyP.xyz; let e = qrot(pose[f].bodyQ, vec3f(0.0, 2.0, 9.0)) + b; var q = vec3f(e.x - 8.0 + 0.5 * f32(j % 32u), -1.0, e.z - 16.0 + 0.5 * f32(j / 32u));
    for (var k = 0; k < 60; k++) { let d = footD(f, q).x; if (d < 0.004) { put(f * 4u, q.y); return; } q.y += max(d * 0.9, 0.01); if (q.y > 20.0) { return; } }
  }
}`;
const gaps = (mode: string, steps: number, every: number) => g.page.evaluate(async ({ mode, steps, every, SRC }) => {
  const F = (globalThis as any).__fa, e = F.engine, d = e.device; await F.capture({ sim: 1, frames: 1, params: { motion: { mode: 'stand' } } }); const k = (globalThis as any).__gap ??= await e.lib.compute('gap', [...e.sources.visible.slice(0, 11), SRC], ['main']);
  const st = (globalThis as any).__state, out: { t: number; mm: number[] }[] = []; st.motion.mode = mode;
  for (let i = 1; i <= steps; i++) {
    e.apply(st); e.frame(st, { steps: 1, moving: true }); if (i % every) continue;
    const s = d.createBuffer({ size: 32, usage: 140 }), b = d.createBuffer({ size: 32, usage: 9 }); d.queue.writeBuffer(s, 0, new Int32Array(8).fill(1e6)); const c = d.createCommandEncoder(), p = c.beginComputePass();
    p.setPipeline(k.pipes.main); p.setBindGroup(0, k.bind({ ...e.buf, ...e.view, lin: e.lin, res: s })); p.dispatchWorkgroups(32, 4); p.end(); c.copyBufferToBuffer(s, 0, b, 0, 32); d.queue.submit([c.finish()]); await b.mapAsync(1);
    out.push({ t: i / 60, mm: [...new Int32Array(b.getMappedRange())].map((x) => x / 100) });
  }
  return out;
}, { mode, steps, every, SRC });
test('正座では、ついたひざが床から浮かず、足とすねが床へ寝る', async () => {
  const r = await gaps('seiza', 330, 15), last = r.at(-1)!.mm; console.log(`  正座: 終わりの高さ ${last.map((x) => x.toFixed(1)).join(' ')}mm`);
  for (const x of r) { if (x.t >= 1.75) assert.ok(x.mm[2]! < 10, `${x.t}秒 右ひざ ${x.mm[2]}mm`); if (x.t >= 3) { assert.ok(x.mm[6]! < 10, `${x.t}秒 左ひざ ${x.mm[6]}mm`); for (const f of [0, 4]) assert.ok(x.mm[f]! < 18 && x.mm[f]! > -11, `${x.t}秒 足 ${x.mm[f]}mm`); } }
  for (const f of [0, 4]) { assert.ok(last[f]! < 1 && last[f + 2]! < 2 && last[f + 1]! < 8, '足・ひざ・すねが床に着く'); assert.ok(last[f + 2]! > -4, '床へめり込まない'); }
});
test('座ると、太ももの裏が座面に載る', async () => {
  const r = (await gaps('sit', 270, 270)).at(-1)!.mm; console.log(`  座る: 座面から ${r[3]!.toFixed(1)} / ${r[7]!.toFixed(1)}mm`); assert.ok(r[3]! < 1 && r[7]! < 9, '座面に載る'); assert.ok(Math.min(r[3]!, r[7]!) > -18, '沈みすぎない');
});
test('歩く足は床の近くを運び、着地の直前に宙を漂わない', async () => {
  const r = (await gaps('walk', 380, 2)).slice(-38), top = [0, 4].map((f) => Math.max(...r.map((x) => x.mm[f]!))), both = Math.max(...r.map((x) => Math.min(x.mm[0]!, x.mm[4]!))); console.log(`  歩く: 最も高い時 ${top.map((x) => x.toFixed(0)).join(' / ')}mm 両足のうち低い方 ${both.toFixed(1)}mm`);
  for (const x of top) assert.ok(x > 12 && x < 46, `${x}mm`); assert.ok(both < 1.5, '必ずどちらかの足が床に着いている');
});
test('足首を深く曲げて趾を反らしても、趾先が切り落とされず、断面の赤い色が出ない', async () => {
  // 右の趾先は下腿の座標で高さ 16cm に達し、足と下腿の継ぎ目(13.5cm)を越える。切れると、肌の中の透過光が赤黒く見える
  // 趾先の影の赤みは緑の 2 倍ほど、断面の赤は 3 倍ほどになる
  for (const sim of [1.9, 2.2, 2.6]) {
    const p = await g.pixels({ view: [...viewFor('seiza', false, false)].slice(0, 7), sim, frames: 24, params: { motion: { mode: 'seiza' }, nails: Array(10).fill({ finish: 'none' }) } });
    const n = p.filter(([r, h]) => r! > 50 && r! > h! * 2.5).length; console.log(`  正座 ${sim}秒: 赤い画素 ${n}`); assert.ok(n <= 2, `${sim}秒 ${n}画素`);
  }
});
