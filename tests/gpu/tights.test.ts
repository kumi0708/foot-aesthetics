import test, { after, before } from 'node:test';
import assert from 'node:assert/strict';
import { open, pair } from './helper.ts';
let g: Awaited<ReturnType<typeof open>>;
before(async () => { g = await open(); }); after(async () => { await g.close(); assert.deepEqual(g.logs, [], 'コンソールにエラーがない'); });

const CA = 40, CT = 78, CN = CA * CT, TOE = 55;   // 布の格子。TOE 段目から先が趾の付け根とつま先
// 布が足から取り残されたり、趾の裏へすり抜けたりすると、本来の位置から離れて付け根に溜まる
const CASES: [string, object, object][] = [
  ['つま先立ち', { mode: 'tiptoe' }, {}], ['趾を反らす', { mode: 'manual', toeFlex: -0.8, heel: 0.2 }, {}], ['かかとを最大まで上げる', { mode: 'manual', heel: 1 }, {}],
  ['趾を握る', { mode: 'toeCurl' }, {}], ['歩く', { mode: 'walk' }, {}], ['ヒールサンダルを履く', { mode: 'stand' }, { shoe: pair({ type: 'heelSandal' }) }],
];
for (const [name, motion, more] of CASES) test(`${name}: タイツが趾の付け根に溜まらない`, async () => {
  const r = await g.sim({ params: { textile: pair({ type: 'tights' }), motion, ...more }, seconds: 2.5, read: ['cloth0', 'clothK', 'cloth'] });
  const x = r.data.cloth0!, k = r.data.clothK!, c = r.data.cloth!; let drift = 0, lift = 0;
  for (let i = 0; i < CN * 2; i++) {
    drift = Math.max(drift, Math.hypot(x[i * 4]! - k[i * 8 + 4]!, x[i * 4 + 1]! - k[i * 8 + 5]!, x[i * 4 + 2]! - k[i * 8 + 6]!));
    if (i % CN >= TOE * CA) lift = Math.max(lift, c[i * 4]!);
  }
  console.log(`  ${name}: 本来の位置からのずれ ${(drift * 10).toFixed(1)}mm 趾での浮き ${(lift * 10).toFixed(1)}mm`);
  assert.ok(r.finite); assert.ok(drift < 1.6, `布のずれ ${drift}`); assert.ok(lift < 0.75, `布の浮き ${lift}`);
});
