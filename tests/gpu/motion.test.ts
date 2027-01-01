// 動きの滑らかさ。動作の切り替えや途中の設定変更で姿勢が飛ばないこと、歩く足が床を滑らないことを確かめる
import test, { after, before } from 'node:test';
import assert from 'node:assert/strict';
import { open, pair } from './helper.ts';
let g: Awaited<ReturnType<typeof open>>;
before(async () => { g = await open(64); }); after(async () => { await g.close(); assert.deepEqual(g.logs, [], 'コンソールにエラーがない'); });
/** 設定を順に変えながら物理を1歩ずつ進め、両足の骨の位置と床の速さを読む */
const run = (plan: { motion: object; steps: number }[], params: object = {}) => g.page.evaluate(async ({ plan: list, params }) => {
  const F = (globalThis as any).__fa, e = F.engine, d = e.device, ph = e.physics; await F.capture({ sim: 1, frames: 1, params });
  const st = (globalThis as any).__state; const out: { pos: number[]; belt: number }[][] = [];
  const size = 54 * 64;
  for (const { motion, steps } of list) {
    Object.assign(st.motion, motion); e.apply(st); const a: { pos: number[]; belt: number }[] = [];
    for (let i = 0; i < steps; i++) {
      const z = ph.travel; ph.run(st, 1);
      const b = d.createBuffer({ size, usage: 9 }), c = d.createCommandEncoder(); c.copyBufferToBuffer(e.buf.bodies, 0, b, 0, size); d.queue.submit([c.finish()]);
      await b.mapAsync(1); const v = new Float32Array(b.getMappedRange().slice(0)); b.destroy();
      a.push({ pos: [0, 2, 22, 26, 27, 29, 49, 53, 8, 35].flatMap((k) => [v[k * 16]!, v[k * 16 + 1]!, v[k * 16 + 2]!]), belt: (ph.travel - z) * 60 });
    }
    out.push(a);
  }
  return out;
}, { plan, params });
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
for (const [name, params] of [['素足', {}], ['ピンヒール', { shoe: pair({ type: 'stiletto' }) }], ['スニーカー', { shoe: pair({ type: 'sneaker' }) }]] as const) test(`歩く足は、跳ねずに床へ着く(${name})`, async () => {
  const [, a] = await run([{ motion: { mode: 'walk', speed: 1 }, steps: 100 }, { motion: {}, steps: 160 }], params);
  // 踵と母趾球の骨が最も低い高さから 2.5mm 以内にある間の、上下の加速度。以前の動きでは母趾球が 2200cm/s² を超えて跳ねていた
  for (const [part, ks] of [['踵', [1, 5]], ['母趾球', [8, 9]]] as const) { let worst = 0, n = 0;
    for (const k of ks) { const y = a!.map((x) => x.pos[k * 3 + 1]!), low = Math.min(...y); for (let i = 1; i < y.length - 1; i++) if (y[i]! < low + 0.25) { worst = Math.max(worst, Math.abs(y[i + 1]! - 2 * y[i]! + y[i - 1]!) * 3600); n++; } }
    console.log(`  ${name} ${part}: 接地中の上下の加速度 最大 ${worst.toFixed(0)}cm/s² (${n}コマ)`); assert.ok(n > 40, `${n}`); assert.ok(worst < 1100, `${part} ${worst.toFixed(0)}`); }
});
test('モデル立ちは、片脚に体重をのせ、もう一方の踵を上げて静かに止まる', async () => {
  const r = await g.sim({ seconds: 4, settle: 3 }); const [a, b] = r.last; console.log(`  荷重 ${a!.loadKg.toFixed(1)} / ${b!.loadKg.toFixed(1)}kg 踵の高さ ${a!.calcaneusY.toFixed(1)} / ${b!.calcaneusY.toFixed(1)}cm`);
  const [q] = await run([{ motion: { mode: 'stand' }, steps: 240 }]); let sway = 0;
  for (let k = 0; k < q![0]!.pos.length; k++) { const v = q!.slice(-60).map((x) => x.pos[k]!); sway = Math.max(sway, Math.max(...v) - Math.min(...v)); }
  console.log(`  最後の1秒の揺れ ${(sway * 10).toFixed(2)}mm`); assert.ok(sway < 0.02, `${sway}`);
  assert.ok(a!.loadKg > 5 && a!.loadKg > b!.loadKg * 1.8); assert.ok(b!.calcaneusY > a!.calcaneusY + 4); assert.ok(b!.pressure.filter((x) => x > 0).length >= 3);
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
test('素足の立ち姿では、支える足の趾が床に着いている', async () => {
  const y = await g.page.evaluate(async () => {
    const F = (globalThis as any).__fa, e = F.engine, d = e.device; await F.capture({ sim: 2, frames: 1, params: {} });
    const size = 27 * 64, b = d.createBuffer({ size, usage: 9 }), c = d.createCommandEncoder(); c.copyBufferToBuffer(e.buf.bodies, 0, b, 0, size); d.queue.submit([c.finish()]);
    await b.mapAsync(1); const v = new Float32Array(b.getMappedRange().slice(0)); b.destroy(); return [13, 18, 22].map((k) => v[k * 16 + 1]!);
  });
  // 以前、着脱の計算を足しただけで趾先が約2mm持ち上がり、床から浮いて見えたことがある
  console.log(`  支える足の骨の高さ ${y.map((x) => x.toFixed(2)).join(' / ')}cm`); for (const [i, top] of [1.5, 1.48, 1.2].entries()) assert.ok(y[i]! < top, `${i}: ${y[i]}`);
});
