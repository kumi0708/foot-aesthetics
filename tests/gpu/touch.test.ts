// 左右の脚の触れ合い。太もも同士が重ならずに押し合い、開く角度が途切れずに変わることを確かめる
import test, { after, before } from 'node:test';
import assert from 'node:assert/strict';
import { open, pair } from './helper.ts';
let g: Awaited<ReturnType<typeof open>>;
before(async () => { g = await open(64); }); after(async () => { await g.close(); assert.deepEqual(g.logs, [], 'コンソールにエラーがない'); });
interface Row { left: number; raw: number; open: number[]; press: number; lean: number[] }
/** 立った姿から動作を選び、立った姿へ戻る。6歩に1度、重なりを測る。脚の傾きは毎回読む */
const run = (mode: string, steps: number, params: object = {}) => g.page.evaluate(async ({ mode, steps, params }) => {
  const F = (globalThis as any).__fa, e = F.engine; await F.capture({ sim: 1, frames: 1, params: { ...params, motion: { mode: 'stand' } } }); const st = (globalThis as any).__state, out: any[][] = [];
  for (const m of [mode, 'stand']) {
    st.motion.mode = m; const a: any[] = []; let r: any;
    for (let i = 0; i < steps; i++) { e.apply(st); e.frame(st, { steps: 1, moving: true }); if (i % 6 === 0 || i === steps - 1) r = await F.legs(); const P = await F.readBuffer('pose'), n = P.length / 2; a.push({ ...r, lean: [P[10], P[n + 10]] }); }
    out.push(a);
  }
  return out;
}, { mode, steps, params }) as Promise<Row[][]>;
const top = (a: Row[], k: (r: Row) => number) => Math.max(...a.map(k));
const step = (a: Row[], k: (r: Row) => number) => Math.max(...a.slice(1).map((r, i) => Math.abs(k(r) - k(a[i]!))));
const THICK = { anatomy: { volume: 1.2, thigh: 1.22 } };
for (const [name, params] of [['素足', {}], ['太めの体型', THICK], ['サイハイブーツ', { shoe: pair({ type: 'thighBoot' }) }]] as const) test(`座ってそろえた太ももは、重ならずに押し合う(${name})`, async () => {
  const [down, up] = await run('sit', 260, params) as [Row[], Row[]], all = [...down, ...up], end = down.at(-1)!;
  const lean = Math.max(...[down, up].flatMap((a) => [0, 1].map((f) => step(a, (r) => r.lean[f]!)))), turn = step(all, (r) => r.open[0]!);
  console.log(`  ${name}: 重なり ${top(all, (r) => r.raw).toFixed(1)}mm → ${top(all, (r) => r.left).toFixed(2)}mm 開き ${end.open.map((x) => x.toFixed(2)).join('/')}度 押される深さ ${end.press.toFixed(1)}mm 6歩の変化 ${turn.toFixed(2)}度 1歩の脚の傾き ${(lean * 114.6).toFixed(2)}度`);
  assert.ok(top(all, (r) => r.left) < (name === 'サイハイブーツ' ? 0.3 : 0.1), '肌が重ならない');   // 履き口では革の厚みが急に変わるので、画素より小さい重なりを許す assert.ok(end.press > 2 && end.press < 12, `押される深さ ${end.press}mm`);
  assert.ok(end.open[0]! > 0.5 && end.open[0]! < 5, `開き ${end.open[0]}度`); assert.ok(Math.abs(end.open[0]! - end.open[1]!) < 0.01, '左右が同じだけ押し返す');
  assert.ok(turn < 0.5, `開く角度が飛ばない ${turn}度`); assert.ok(lean * 114.6 < 1, `脚の傾きが飛ばない ${lean * 114.6}度`); assert.ok(up.at(-1)!.open[0]! < 0.01, '立つと元へ戻る');
});
test('太めの体型の正座と体育座りでも、太ももが重ならない', async () => {
  for (const [mode, n] of [['seiza', 330], ['hugKnees', 230]] as const) { const r = (await run(mode, n, THICK)).flat(), m = top(r, (x) => x.left); console.log(`  ${mode}: 重なり ${top(r, (x) => x.raw).toFixed(1)}mm → ${m.toFixed(2)}mm`); assert.ok(m < 0.1, `${mode} ${m}mm`); }
});
test('歩く脚には、触れ合いの計算が形を変えない', async () => {
  const r = (await run('walk', 240))[0]!; assert.ok(top(r, (x) => x.open[0]!) === 0 && top(r, (x) => x.press) === 0, '歩行では触れない');
});
