// 座る・正座・体育座り。姿勢が狙いどおりに決まり、行きも帰りも飛ばず、足が床や座面に合うことを確かめる
import test, { after, before } from 'node:test';
import assert from 'node:assert/strict';
import { open, pair } from './helper.ts';
import { SEATS, seatTime, type Seat } from '../../src/core/sit.ts';
import { CAMERAS, HERO, viewFor } from '../../src/core/presets.ts';
let g: Awaited<ReturnType<typeof open>>;
before(async () => { g = await open(64); }); after(async () => { await g.close(); assert.deepEqual(g.logs, [], 'コンソールにエラーがない'); });
interface Row { bone: number[]; bend: number[]; hip: number[]; low: number; seat: number }
/** 動作を順に選びながら1歩ずつ進め、骨の位置・ひざの曲がり・骨盤の位置を読む */
const run = (plan: { mode: string; steps: number }[], params: object = {}) => g.page.evaluate(async ({ plan, params }) => {
  const F = (globalThis as any).__fa, e = F.engine, d = e.device, ph = e.physics; await F.capture({ sim: 1, frames: 1, params: { ...params, motion: { mode: 'stand' } } });
  const st = (globalThis as any).__state, out: any[][] = [], nb = 54 * 64, np = e.buf.pose.size;
  for (const { mode, steps } of plan) {
    st.motion.mode = mode; const a: any[] = [];
    for (let i = 0; i < steps; i++) {
      e.apply(st); e.frame(st, { steps: 1, moving: true });
      const b = d.createBuffer({ size: nb + np, usage: 9 }), c = d.createCommandEncoder(); c.copyBufferToBuffer(e.buf.bodies, 0, b, 0, nb); c.copyBufferToBuffer(e.buf.pose, 0, b, nb, np); d.queue.submit([c.finish()]);
      await b.mapAsync(1); const v = new Float32Array(b.getMappedRange().slice(0)); b.destroy(); const P = v.subarray(nb / 4), n = np / 8;
      let low = 9; for (let k = 0; k < 54; k++) low = Math.min(low, v[k * 16 + 1]!);
      a.push({ bone: [0, 2, 22, 26, 27, 29, 49, 53].flatMap((k) => [v[k * 16]!, v[k * 16 + 1]!, v[k * 16 + 2]!]), bend: [P[n - 12]!, P[2 * n - 12]!], hip: [P[n - 4]!, P[n - 3]!, P[n - 2]!, P[2 * n - 3]!], low, seat: ph.seat.t, ok: v.every(Number.isFinite) });
    }
    out.push(a);
  }
  return out;
}, { plan, params }) as Promise<(Row & { ok: boolean })[][]>;
const jump = (a: Row[]) => { let m = 0; for (let i = 1; i < a.length; i++) for (let k = 0; k < 8; k++) m = Math.max(m, Math.hypot(...[0, 1, 2].map((j) => a[i]!.bone[k * 3 + j]! - a[i - 1]!.bone[k * 3 + j]!))); return m; };
/** ひざの曲がり(度)と、骨盤の中心の高さ(cm) の狙い */
const AIM: Record<Seat, { bend: [number, number]; hip: [number, number] }> = { sit: { bend: [80, 112], hip: [46, 53] }, seiza: { bend: [155, 176], hip: [15, 26] }, hugKnees: { bend: [115, 145], hip: [6, 16] } };
for (const mode of SEATS) for (const [name, params] of [['素足', {}], ['ピンヒール', { shoe: pair({ type: 'stiletto' }) }], ['ロングブーツ', { shoe: pair({ type: 'kneeBoot' }) }]] as const) test(`${mode}: 立った姿から座り、立ち上がる(${name})`, async () => {
  const n = Math.ceil(seatTime(mode) * 60) + 40, r = await run([{ mode, steps: n }, { mode: 'stand', steps: n }], params), end = r[0]!.at(-1)!, deg = end.bend.map((x) => (x * 180) / Math.PI), [down, up] = r.map(jump) as [number, number], low = Math.min(...r.flat().map((x) => x.low));
  console.log(`  ${mode} ${name}: ひざ ${deg.map((x) => x.toFixed(0)).join('/')}度 骨盤 ${end.hip[1]!.toFixed(1)}cm 1歩に最大 座る${down.toFixed(2)}cm 立つ${up.toFixed(2)}cm 骨の最も低い所 ${low.toFixed(2)}cm`);
  assert.ok(r.flat().every((x) => x.ok), '値が壊れない'); assert.ok(r[1]!.at(-1)!.seat === 0 && r[1]!.at(-1)!.bend.every((x) => x < 0.9), '立った姿へ戻る');
  const raise = mode === 'seiza' && name !== '素足' ? 12 : 0;   // 高いヒールの正座では、踵の先に当たらないよう腰を浮かせる
  for (const x of deg) assert.ok(x > AIM[mode].bend[0] - raise * 1.7 && x < AIM[mode].bend[1], `ひざ ${x}`);
  assert.ok(end.hip[1]! > AIM[mode].hip[0] && end.hip[1]! < AIM[mode].hip[1] + raise, `骨盤 ${end.hip[1]}`);
  assert.ok(Math.max(down, up) < 3.2, `1歩に ${Math.max(down, up)}cm`); assert.ok(low > -0.3, `床より下 ${low}cm`);
});
test('座ったまま別の座り方や歩きを選ぶと、いったん立ってから移る', async () => {
  const r = await run([{ mode: 'sit', steps: 200 }, { mode: 'seiza', steps: 460 }, { mode: 'walk', steps: 330 }]);
  const m = jump(r.flat()); console.log(`  1歩に最大 ${m.toFixed(2)}cm`); assert.ok(m < 3.2); assert.ok(r[1]!.at(-1)!.bend[0]! > 2.6); assert.ok(r[2]!.at(-1)!.seat === 0);
});
test('スカートは設定で選んだ時だけ現れ、構図や動作では変わらない', async () => {
  const at = (mode: string, view: readonly (number | undefined)[], skirt: boolean, sim: number) => g.page.evaluate(async ({ mode, view, skirt, sim }) => { const F = (globalThis as any).__fa; await F.capture({ sim, frames: 2, view, params: { motion: { mode }, wear: { skirt } } }); return F.engine.worn as number; }, { mode, view: view.slice(0, 7), skirt, sim });
  const foot = CAMERAS.find((c) => c.name === '足もと')!.view;
  for (const skirt of [false, true]) for (const [mode, view] of [['stand', HERO], ['stand', viewFor('stand', true, false, skirt)], ['sit', viewFor('sit', false, false)], ['sit', foot], ['seiza', viewFor('seiza', false, false)]] as const) assert.equal(await at(mode, view, skirt, mode === 'stand' ? 1 : 6), skirt ? 1 : 0, `${mode} ${skirt}`);
});
test('座る動作を続けて選んでも、骨の関節がずれたまま残らない', async () => {
  for (const [name, type] of [['素足', 'none'], ['ピンヒール', 'stiletto'], ['ロングブーツ', 'kneeBoot']] as const) {
    const r = await g.page.evaluate(async (type) => {
      const F = (globalThis as any).__fa, e = F.engine; await F.capture({ sim: 1, frames: 1, params: { motion: { mode: 'stand' }, shoe: [{ type }, { type }] } }); const st = (globalThis as any).__state; let peak = 0; const rest: number[] = [];
      for (const mode of ['seiza', 'hugKnees', 'sit', 'stand']) {
        st.motion.mode = mode; e.apply(st); let w = 0;
        for (let i = 0; i < 600; i++) { e.physics.run(st, 1); if (i % 5 === 0) { const m = Math.max(...(await e.physics.diagnose()).map((x: any) => x.jointError * 10)); peak = Math.max(peak, m); if (i >= 540) w = Math.max(w, m); } }
        rest.push(w);
      }
      return { peak, rest };
    }, type);
    console.log(`  ${name}: 途中の最大 ${r.peak.toFixed(1)}mm 落ち着いた後 ${r.rest.map((x) => x.toFixed(1)).join('/')}mm`);
    assert.ok(r.peak < 7.5, `${name} 途中 ${r.peak}mm`); assert.ok(Math.max(...r.rest) < 5, `${name} 残り ${r.rest}mm`);
  }
});
