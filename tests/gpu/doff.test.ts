import test, { after, before } from 'node:test';
import assert from 'node:assert/strict';
import { open, pair, type Diag } from './helper.ts';
let g: Awaited<ReturnType<typeof open>>;
before(async () => { g = await open(); }); after(async () => { await g.close(); assert.deepEqual(g.logs, [], 'コンソールにエラーがない'); });

interface Step { t: number; on: number; ons: number[]; foot: { depth: number; at: number[]; volume: number }[]; diag: Diag; shoe: number[] }
const run = (shoe: object, dir: number) => g.page.evaluate(async (x) => (globalThis as any).__fa.doffing(x), { params: { shoe: pair(shoe) }, dir, every: 10, trace: true }) as Promise<Step[]>;

// 革や底が皮膚の内側へ入る深さを、着脱の間じゅう体積全体で測る。数 mm は革と足の弾性で吸収される範囲
// 長いブーツの革は足に押されて伸びる。3cm までは革の内側として描くので、外からは見えない
const TALL = ['midBoot', 'kneeBoot', 'ridingBoot', 'laceBoot', 'westernBoot', 'slouchBoot', 'overKnee', 'thighBoot', 'heelBoot'];
const CASES: [string, object, number][] = [
  ...['stiletto', 'pumps', 'heelSandal', 'openToe', 'ballet', 'sneaker', 'bootie', 'wedge', 'clearHeel', 'flatSandal', 'midBoot', 'kneeBoot', 'ridingBoot', 'laceBoot', 'westernBoot', 'slouchBoot', 'overKnee', 'thighBoot', 'heelBoot'].map((type): [string, object, number] => [type, { type }, TALL.includes(type) ? 2.5 : 1.35]),
  ['12cm の stiletto', { type: 'stiletto', heel: 12 }, 1.35], ['12cm の heelSandal', { type: 'heelSandal', heel: 12 }, 1.35], ['4cm の bootie', { type: 'bootie', heel: 4 }, 1.6], ['足首の帯付き pumps', { type: 'pumps', strap: 0.8 }, 1.35],
];
for (const [name, shoe, limit] of CASES) test(`${name} の着脱で、足が靴を突き抜けない`, async () => {
  for (const dir of [0, 1]) {
    const r = await run(shoe, dir); const mid = r.filter((x) => x.ons.some((v) => v > 0.02 && v < 0.98));
    const w = mid.reduce((a, b) => (Math.max(b.foot[0]!.depth, b.foot[1]!.depth) > Math.max(a.foot[0]!.depth, a.foot[1]!.depth) ? b : a)); const d = Math.max(w.foot[0]!.depth, w.foot[1]!.depth);
    const lift = Math.max(...mid.filter((x) => x.on < 0.9).map((x) => Math.hypot(x.shoe[4]!, x.shoe[5]!, x.shoe[6]!)));
    console.log(`  ${name} ${dir ? '履く' : '脱ぐ'}: 重なり ${(d * 10).toFixed(1)}mm (装着率 ${w.on.toFixed(2)}) 靴のずれ ${lift.toFixed(1)}cm`);
    assert.deepEqual(r.at(-1)!.ons, [dir, dir]); assert.ok(d < limit, `重なり ${d}`); assert.ok(lift < 3.5, `靴が足に引きずられた ${lift}`);
  }
});
test('10cm を超えるヒールでも、革がすねを登らない', async () => {
  for (const [type, heel] of [['stiletto', 12], ['openToe', 11]] as const) {
    const p = await g.shot({ view: [-60, 16, 30, 0, 9, 8, 26], sim: 1, frames: 6, params: { shoe: pair({ type, heel, strap: 0.5 }), motion: { mode: 'neutral' } } });
    // 斜め横から見て、足首の前側(画面の右上)に黒い革が写らない。踵の革は左半分に写る
    const dark = p.filter((v, i) => i < 2048 && i % 64 >= 36 && v < 45).length; console.log(`  ${type} ${heel}cm: すねの黒い画素 ${dark}/896`); assert.ok(dark < 12, `黒い画素 ${dark}`);
  }
});
