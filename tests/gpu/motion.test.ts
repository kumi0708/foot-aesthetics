// 動きの滑らかさ。動作の切り替えや途中の設定変更で姿勢が飛ばないこと、歩く足が床を滑らないことを確かめる
import test, { after, before } from 'node:test';
import assert from 'node:assert/strict';
import { open } from './helper.ts';
let g: Awaited<ReturnType<typeof open>>;
before(async () => { g = await open(64); }); after(async () => { await g.close(); assert.deepEqual(g.logs, [], 'コンソールにエラーがない'); });
/** 設定を順に変えながら物理を1歩ずつ進め、両足の骨の位置と床の速さを読む */
const run = (plan: { motion: object; steps: number }[]) => g.page.evaluate(async (list) => {
  const F = (globalThis as any).__fa, e = F.engine, d = e.device, ph = e.physics; await F.capture({ sim: 1, frames: 1, params: {} });
  const st = (globalThis as any).__state; const out: { pos: number[]; belt: number }[][] = [];
  const size = 54 * 64;
  for (const { motion, steps } of list) {
    Object.assign(st.motion, motion); e.apply(st); const a: { pos: number[]; belt: number }[] = [];
    for (let i = 0; i < steps; i++) {
      const z = ph.travel; ph.run(st, 1);
      const b = d.createBuffer({ size, usage: 9 }), c = d.createCommandEncoder(); c.copyBufferToBuffer(e.buf.bodies, 0, b, 0, size); d.queue.submit([c.finish()]);
      await b.mapAsync(1); const v = new Float32Array(b.getMappedRange().slice(0)); b.destroy();
      a.push({ pos: [0, 2, 22, 26, 27, 29, 49, 53].flatMap((k) => [v[k * 16]!, v[k * 16 + 1]!, v[k * 16 + 2]!]), belt: (ph.travel - z) * 60 });
    }
    out.push(a);
  }
  return out;
}, plan);
type Rows = Awaited<ReturnType<typeof run>>[number];
/** 1歩の間に骨が動いた距離の最大(cm) */
const step = (a: Rows) => { let m = 0; for (let i = 1; i < a.length; i++) for (let k = 0; k < 8; k++) m = Math.max(m, Math.hypot(...[0, 1, 2].map((j) => a[i]!.pos[k * 3 + j]! - a[i - 1]!.pos[k * 3 + j]!))); return m; };

test('動作を途中で切り替えても、姿勢が飛ばない', async () => {
  const modes = ['stand', 'tiptoe', 'heelRaise', 'ankleCircle', 'toeCurl', 'walk', 'weightShift', 'pointe', 'walk', 'stand', 'manual', 'toeSpread', 'tiptoe'];
  const r = await run(modes.map((mode) => ({ motion: { mode, amount: 1, speed: 1 }, steps: 75 })));
  for (let i = 1; i < r.length; i++) {
    const m = step([r[i - 1]!.at(-1)!, ...r[i]!.slice(0, 20)]); console.log(`  ${modes[i - 1]} → ${modes[i]}: 1歩に ${m.toFixed(2)}cm`);
    assert.ok(m < 3.2, `${modes[i - 1]} → ${modes[i]}: ${m.toFixed(2)}cm`);
  }
});
test('歩いている途中で速さや大きさを変えても、姿勢が飛ばない', async () => {
  const r = await run([{ motion: { mode: 'walk', amount: 1, speed: 1 }, steps: 130 }, { motion: { speed: 1.3 }, steps: 20 }, { motion: { amount: 0.8 }, steps: 20 }, { motion: { speed: 0.7 }, steps: 20 }]);
  const usual = step(r[0]!);
  for (let i = 1; i < r.length; i++) { const m = step([r[i - 1]!.at(-1)!, ...r[i]!]); console.log(`  変更${i}: 1歩に ${m.toFixed(2)}cm (変更前 ${usual.toFixed(2)}cm)`); assert.ok(m < usual * 1.6, `変更${i}: ${m.toFixed(2)}cm`); }
});
test('歩く足は、体重が載っている間は床と一緒に動く', async () => {
  const [, a] = await run([{ motion: { mode: 'walk', amount: 1, speed: 1 }, steps: 80 }, { motion: {}, steps: 144 }]); let slip = 0, n = 0;
  // 踵の骨が低く、ほとんど上下していない間を接地中とみなし、床の速さとの差を測る
  for (const f of [0, 1]) {
    const c = f * 12 + 3; const low = Math.min(...a!.map((x) => x.pos[c + 1]!));
    for (let i = 1; i < a!.length; i++) { const p = a![i - 1]!.pos, q = a![i]!.pos; if (q[c + 1]! < low + 0.15 && Math.abs(q[c + 1]! - p[c + 1]!) < 0.03) { slip += Math.abs((q[c + 2]! - p[c + 2]!) * 60 + a![i]!.belt); n++; } }
  }
  const v = slip / n; console.log(`  接地中の滑り 平均 ${v.toFixed(1)}cm/s (床の速さ ${a![0]!.belt.toFixed(0)}cm/s, ${n}コマ)`); assert.ok(n > 20, `${n}`); assert.ok(v < a![0]!.belt * 0.2, `${v}`);
});
