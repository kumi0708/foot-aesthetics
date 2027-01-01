import test, { after, before } from 'node:test';
import assert from 'node:assert/strict';
import { open, pair, PLAIN } from './helper.ts';
let g: Awaited<ReturnType<typeof open>>;
before(async () => { g = await open(320); }); after(async () => { await g.close(); assert.deepEqual(g.logs, [], 'コンソールにエラーがない'); });
const mean = (a: number[]) => a.reduce((x, y) => x + y) / a.length;
const diff = (a: number[], b: number[]) => mean(a.map((v, i) => Math.abs(v - b[i]!)));

test('全方向から描けて、真っ黒や白飛びの画にならない', async () => {
  for (const view of ['hero', 'top', 'medial', 'lateral', 'front', 'back', 'sole', 'toes', 'macro']) { const p = await g.shot({ view, frames: 12 }); const m = mean(p); const sd = Math.sqrt(mean(p.map((v) => (v - m) ** 2))); console.log(`  ${view}: 平均 ${m.toFixed(0)} 標準偏差 ${sd.toFixed(1)}`); assert.ok(m > 25 && m < 235 && sd > 5, view); }
});
test('同じ条件の静止画は再現する', async () => { const o = { view: 'hero', sim: 0.5, frames: 60 }; const d = diff(await g.shot(o), await g.shot(o)); console.log(`  平均差 ${d.toFixed(3)}/255`); assert.ok(d < 1.0); });
test('材質を変えると前の材質が残らない', async () => {
  const v = [-6.5, 17, 40, -4.9, 1.1, 21.3, 12.5]; const n = (finish: string) => ({ view: v, frames: 64, params: { nails: Array(10).fill({ finish, color: '#c7455f' }) } });
  const top = (p: number[], q: number[]) => Math.max(...p.map((x, i) => (i % 64 > 11 && i % 64 < 26 && i >> 6 > 31 && i >> 6 < 45 ? Math.abs(x - q[i]!) : 0))); // 母趾の爪の範囲
  // 切り替え直後の1枚は、前の材質によらず縁の収束が少し遅い。別の材質(グロス)から切り替えた直後の画を基準にし、ラメだけが残す差を見る
  const m: number[][] = []; for (let i = 0; i < 4; i++) { await g.shot(n('gloss')); m.push(await g.shot(n('matte'))); }
  const noise = Math.max(...m.flatMap((x, i) => m.slice(0, i).map((y) => top(x, y))));
  const gl = await g.shot(n('glitter')), after = await g.shot(n('matte')), d = m.map((x) => top(after, x)).sort((x, y) => x - y)[2]!;
  console.log(`  残り ${d.toFixed(1)} 雑音だけの差 ${noise.toFixed(1)} ラメとの差 ${top(m[0]!, gl).toFixed(1)} /255`); assert.ok(noise < 9); assert.ok(d < noise + 1, `残り ${d}`);
});
test('設定の変更が画に反映される', async () => {
  const base = await g.shot({ view: 'hero', frames: 30 });
  for (const [k, params] of Object.entries({ 肌: { skin: { melanin: 0.95 } }, 靴: { shoe: pair({ type: 'bootie' }) }, タイツ: { textile: pair({ type: 'tights', denier: 80 }) }, 床: { photo: { floor: 'glass', floorColor: '#8a8a90' } }, 形: { anatomy: { length: 26 } } })) { const d = diff(base, await g.shot({ view: 'hero', frames: 30, params })); console.log(`  ${k}: ${d.toFixed(1)}`); assert.ok(d > 1, k); }
});
test('靴を履いて足を曲げても、肌に赤茶色の斑点が出ない', async () => {
  const nails = Array(10).fill({ color: '#e8e0d8' });
  for (const [type, mode, sim] of [['heelSandal', 'toeCurl', 1.5], ['heelSandal', 'toeCurl', 3], ['pumps', 'walk', 1.95], ['clearHeel', 'tiptoe', 1.5], ['flatSandal', 'stand', 1]] as const) {
    const r = await g.red({ view: 'q34', sim, frames: 16, params: { nails, photo: PLAIN, motion: { mode }, shoe: pair({ type }) } }); console.log(`  ${type} ${mode}: ${(r * 100).toFixed(2)}%`); assert.ok(r < 0.001, `${type} ${mode} ${r}`);
  }
});
test('趾を限界まで反らしても、甲の肌に趾の血色が帯状に写らない', async () => {
  // 甲だけを大きく写し、帯の縁の傾きに沿って血色を平均する。肌の模様は打ち消し合い、縁の段差だけが残る
  for (const [toeFlex, heel] of [[-1, 1], [-0.6, 1]] as const) {
    const p = await g.blush({ view: [-24, 20, 44, -6.2, 3.6, 14, 5], sim: 2, frames: 40, params: { motion: { mode: 'manual', toeFlex, heel }, photo: { fstop: 22 } } });
    const line = Array.from({ length: 48 }, (_, y) => mean(Array.from({ length: 64 }, (_, x) => p[(y + 16 - Math.round(x * 0.26)) * 64 + x]!)));
    const step = Math.max(...line.slice(3).map((v, i) => Math.abs(v - line[i]!)));
    console.log(`  反り ${toeFlex}: 血色の段差 ${step.toFixed(4)}`); assert.ok(step < 0.025, `段差 ${step}`);
  }
});
test('タイツは趾の隙間にも張り、足先が1本ずつ分かれて見えない', async () => {
  // 真上から見て、左右のすぐ近くを布に挟まれた床の画素(趾の間の細い隙間)を数える。布はほぼ黒なので、床の影とは明るさで分かれる
  const p = await g.pixels({ view: [-6, 60, 24, -6, 1, 20.5, 9], sim: 1, frames: 50, params: { photo: PLAIN, textile: pair({ type: 'tights', denier: 80 }) } }); const n = Math.sqrt(p.length), R = 9;
  const dark = p.map((c) => c[0]! + c[1]! + c[2]! < 190); let gap = 0;
  for (let y = 0; y < n; y++) for (let x = R; x < n - R; x++) {
    const i = y * n + x; if (dark[i]) continue;
    let l = false, r = false; for (let k = 1; k <= R; k++) { l ||= dark[i - k]!; r ||= dark[i + k]!; } if (l && r) gap++;
  }
  const area = dark.filter(Boolean).length; console.log(`  趾の隙間に見える床 ${gap} 画素 / 布 ${area} 画素`); assert.ok(area > 20000); assert.ok(gap < 60, `${gap}`);
});
