import test, { after, before } from 'node:test';
import assert from 'node:assert/strict';
import { bodyPatch, FLESH } from '../../src/anatomy/body.ts';
import { RULES } from '../../src/core/controls.ts';
import { open, pair } from './helper.ts';
let g: Awaited<ReturnType<typeof open>>;
before(async () => { g = await open(); }); after(async () => { await g.close(); assert.deepEqual(g.logs, [], 'コンソールにエラーがない'); });

const end = (k: 'min' | 'max') => Object.fromEntries([...Object.keys(FLESH), 'ankle'].map((n) => [n, (RULES.get(`anatomy.${n}`) as { min: number; max: number })[k]]));
// 青い革にして、色だけで肌(赤みが勝つ)と革(青みが勝つ)を数え分ける。画角には筒の中ほどだけを入れ、赤みのある靴底は入れない
const count = async (type: string, y: number, h: number, from: number[], more: { up?: number; sim?: number; anatomy?: object; motion?: object; shoe?: object }) => {
  y += more.up ?? 0; const p = await g.pixels({ view: [from[0]!, y, from[1]!, 0, y, 7, h], sim: more.sim ?? 1.2, frames: 10, params: { shoe: pair({ type, material: 'suede', color: '#1238c0', ...more.shoe }), anatomy: more.anatomy ?? {}, motion: more.motion ?? { mode: 'stand' }, photo: { bg: '#303030', bg2: '#303030', fstop: 22 } } });
  let skin = 0, boot = 0; for (const [r, , b] of p as [number, number, number][]) { if (r > 40 && r > b * 1.25) skin++; if (b > 25 && b > r * 1.4) boot++; } return { skin, boot };
};
const SIDES = { 前: [-60, 110], 後ろ: [70, -105] } as const;
const POSES: Record<string, Parameters<typeof count>[4]> = {
  立ち姿: {}, '歩行の着地': { motion: { mode: 'walk' }, sim: 2.0 }, '歩行の振り出し': { motion: { mode: 'walk' }, sim: 2.45 }, つま先立ち: { motion: { mode: 'tiptoe' }, sim: 1.8, up: 5 }, 足首回し: { motion: { mode: 'ankleCircle' }, sim: 1.6, up: 5 },
  最も細い: { anatomy: end('min') }, 最も太い: { anatomy: end('max') }, ふっくら: { anatomy: bodyPatch('full') }, きつい筒: { shoe: { ease: 0 } },
};
// 種類, 画角の中心の高さ, 画角(度)
for (const [type, y, h] of [['thighBoot', 34, 14], ['overKnee', 32, 11], ['kneeBoot', 24, 8], ['slouchBoot', 20, 5]] as const) test(`${type} の筒から、どの姿勢と体型でも肌が突き抜けない`, async () => {
  const bare = await count('none', y, h, SIDES.前 as unknown as number[], {}); assert.ok(bare.skin > 2000, `素足なら肌が写る ${bare.skin}`);
  for (const [name, more] of Object.entries(POSES)) for (const [side, from] of Object.entries(SIDES)) {
    const c = await count(type, y, h, from as unknown as number[], more); console.log(`  ${type} ${name} ${side}: 肌 ${c.skin} 革 ${c.boot} (素足の肌 ${bare.skin})`);
    assert.ok(c.boot > bare.skin * 0.4, `革が写る ${c.boot}`); assert.ok(c.skin < 20, `${name} ${side} 肌 ${c.skin}`);
  }
});
