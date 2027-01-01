import test, { after, before } from 'node:test';
import assert from 'node:assert/strict';
import { open, pair, PLAIN } from './helper.ts';
let g: Awaited<ReturnType<typeof open>>;
before(async () => { g = await open(); }); after(async () => { await g.close(); assert.deepEqual(g.logs, [], 'コンソールにエラーがない'); });
// 爪を緑、革を黒にして、動作中の描画(毎フレーム距離場を更新)で緑の画素だけを数える
const green = async (type: string, sim: number, mode = 'walk') => {
  const p = await g.pixels({ view: [-38, 22, 64, 0, 4, 14, 21], sim, frames: 1, live: 10, params: { shoe: pair({ type, material: 'suede', color: '#0c0b0d' }), nails: Array(10).fill({ finish: 'matte', color: '#00e040', opacity: 1 }), motion: { mode }, photo: PLAIN } });
  return p.filter(([r, v, b]) => v! > 45 && v! > r! * 1.35 && v! > b! * 1.25).length;
};
test('歩いても、つま先を覆う靴から爪が突き抜けない', async () => {
  const bare = await green('none', 1, 'neutral'); assert.ok(bare > 60, `素足なら爪が写る ${bare}`);
  for (const type of ['heelBoot', 'thighBoot', 'laceBoot', 'pumps', 'sneaker']) {
    const n: number[] = []; for (let t = 1.3; t < 2.5; t += 0.12) n.push(await green(type, t));
    console.log(`  ${type}: 爪の色の画素 ${n.join(' ')} (素足 ${bare})`); assert.ok(Math.max(...n) <= 2, `${type} ${n.join()}`);
  }
});
test('つま先の開いた靴では、爪が見えたままになる', async () => {
  const bare = await green('none', 1, 'neutral'), open = await green('openToe', 1, 'neutral'), sandal = await green('heelSandal', 1, 'neutral');
  console.log(`  爪の色の画素 素足 ${bare} オープントゥ ${open} サンダル ${sandal}`); assert.ok(open > 10 && sandal > bare * 0.5, `${open} ${sandal}`);
});
