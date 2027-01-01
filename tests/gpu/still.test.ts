// 静止画を分けて渡す描き方。動き出しを待たせないための仕組みを確かめる
import test, { after, before } from 'node:test';
import assert from 'node:assert/strict';
import { open, pair } from './helper.ts';
let g: Awaited<ReturnType<typeof open>>;
before(async () => { g = await open(256); }); after(async () => { await g.close(); assert.deepEqual(g.logs, [], 'コンソールにエラーがない'); });
const setup = { view: 'q34', sim: 1, frames: 40, params: { shoe: pair({ type: 'heelSandal' }), textile: pair({ type: 'tights' }) } };

test('分けて描いても、途中で中断しても、一度に描いた静止画と同じになる', async () => {
  await g.shot(setup);
  const r = await g.page.evaluate(async () => {
    const { engine } = (globalThis as any).__fa, s = (globalThis as any).__state, q = engine.device.queue;
    // 専用シェーダーは裏で用意され、途中で切り替わると丸めの差が出る。そろうまで待ってから比べる
    await engine.warm(s); while ([...engine.variants.values()].some((v) => !v)) await new Promise((ok) => setTimeout(ok, 50));
    const parts = () => new Promise((ok) => engine.frameInParts(s, {}, ok));
    // 同じ乱数の並びから8枚を積み上げ、画面の画素を読む
    const draw = async (one: () => Promise<unknown> | unknown) => {
      engine.stillFrames = 29; engine.accum = 0; engine.seedBump = 0; engine.histOk = true;
      for (let i = 0; i < 8; i++) { await one(); await q.onSubmittedWorkDone(); }
      const b = engine.device.createBuffer({ size: 256 * 256 * 16, usage: 9 }), e = engine.device.createCommandEncoder();
      e.copyTextureToBuffer({ texture: engine.tex[`acc${engine.accum & 1}`] }, { buffer: b, bytesPerRow: 4096 }, [256, 256]); q.submit([e.finish()]);
      await b.mapAsync(1); const a = new Float32Array(b.getMappedRange().slice(0)); b.destroy(); return a;
    };
    const diff = (a: Float32Array, b: Float32Array) => { let m = 0; for (let i = 0; i < a.length; i++) m = Math.max(m, Math.abs(a[i]! - b[i]!)); return m; };
    const whole = await draw(() => engine.frame(s, {})); const again = await draw(() => engine.frame(s, {}));
    engine.strips = { direct: 5, indirect: 3 }; const split = await draw(parts);
    // 区切りは最少でも4つ。0〜2つ目が終わったところで止め、描き直す
    let k = 0, early = 0; const broken = await draw(async () => { engine.frameInParts(s, {}, () => { early++; }); for (let i = 0; i < k % 3; i++) await q.onSubmittedWorkDone(); k++; engine.cancel(); await parts(); });
    return { size: Math.max(...whole.slice(0, 4000)), again: diff(whole, again), split: diff(whole, split), broken: diff(whole, broken), early };
  });
  console.log(`  画素の最大差: 描き直し ${r.again} 分割 ${r.split} 中断あり ${r.broken}`);
  assert.equal(r.early, 0, '中断の前に描き終わっていない'); assert.ok(r.size > 0); assert.ok(r.split <= r.again + 1e-4, `${r.split}`); assert.ok(r.broken <= r.again + 1e-4, `${r.broken}`);
});
test('静止画の仕事を先にためず、中断したら残りを渡さない', async () => {
  await g.shot(setup);
  const r = await g.page.evaluate(async () => {
    const { engine } = (globalThis as any).__fa, s = (globalThis as any).__state, q = engine.device.queue; await q.onSubmittedWorkDone();
    const submit = q.submit.bind(q); let n = 0; q.submit = (x: unknown) => { n++; submit(x); };
    try {
      engine.stillFrames = 29; engine.accum = 0; let done = 0;
      engine.frameInParts(s, {}, () => { done++; }); const first = n; engine.cancel(); await new Promise((ok) => setTimeout(ok, 300)); const cancelled = n;
      n = 0; await new Promise((ok) => engine.frameInParts(s, {}, ok)); return { first, cancelled, done, total: n, drawing: engine.drawing };
    } finally { delete q.submit; }
  });
  console.log(`  最初に渡す数 ${r.first} 中断後 ${r.cancelled} 1枚の区切り ${r.total}`);
  assert.equal(r.first, 1); assert.equal(r.cancelled, 1); assert.equal(r.done, 0); assert.ok(r.total >= 4); assert.equal(r.drawing, false);
});
