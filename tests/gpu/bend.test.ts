// ひざの曲げ。伸ばした形と曲げた形を行き来しても位置がずれず、面の向きが実際の形と合うことを、曲げ角ごとに確かめる
import test, { after, before } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { open } from './helper.ts';
let g: Awaited<ReturnType<typeof open>>;
before(async () => { g = await open(64); }); after(async () => { await g.close(); assert.deepEqual(g.logs, [], 'コンソールにエラーがない'); });
const bind = readFileSync('src/shaders/touch.wgsl', 'utf8').split('\n').filter((l) => l.startsWith('@bind')).join('\n').replace('read_write> pose', 'read> pose');
const ANGLES = [0.1, 0.35, 0.8, 1.2, 1.57, 1.9, 2.3, 2.85];
const SRC = `const SHOE_OPEN = false;
${bind}
@bind var<storage, read_write> res: array<vec4f, 2048>;
fn val(a: f32, l: vec3f) -> f32 { let q = kneeStraight(vec2f(a, 0.02), l); return textureSampleLevel(legT, lin, (q - LEG0) / LEXT, 0.0).x; }
@compute @workgroup_size(64) fn main(@builtin(global_invocation_id) g: vec3u) {
  let i = g.x; let a = array<f32, 8>(0.1, 0.35, 0.8, 1.2, 1.57, 1.9, 2.3, 2.85)[i / 256u]; let j = i % 256u; let K = vec2f(a, 0.02);
  let y = 33.0 + 1.7 * f32(j / 16u); let th = TAU * f32(j % 16u) / 16.0; var r = 1.0; let dir = vec3f(cos(th), 0.0, sin(th)); let c = vec3f(-0.06 * max(y - 50.0, 0.0), y, KZ);
  for (var k = 0; k < 20; k++) { r += -textureSampleLevel(legT, lin, (c + dir * r - LEG0) / LEXT, 0.0).x * 0.9; }
  let q = c + dir * r; let l = kneeBent(K, q); let e = length(kneeStraight(K, l) - q); let fold = foldGap; let h = 0.06;
  let n = vec3f(val(a, l + vec3f(h, 0, 0)) - val(a, l - vec3f(h, 0, 0)), val(a, l + vec3f(0, h, 0)) - val(a, l - vec3f(0, h, 0)), val(a, l + vec3f(0, 0, h)) - val(a, l - vec3f(0, 0, h))) / (2.0 * h);
  let t = kneeTurn(K, q, legGradS(q, 0u).xyz); res[i] = vec4f(e, degrees(acos(clamp(dot(normalize(n), normalize(t)), -1.0, 1.0))), length(n), select(0.0, 1.0, fold < 0.4 || e > 0.3));
}`;
test('ひざを曲げた形の位置と面の向きが、どの角度でも正しい', async () => {
  const r: number[] = await g.page.evaluate(async (SRC) => {
    const F = (globalThis as any).__fa, e = F.engine, d = e.device; await F.capture({ sim: 1, frames: 1, params: {} }); const k = await e.lib.compute('jac', [...e.sources.visible.slice(0, 11), SRC], ['main']);
    const o = d.createBuffer({ size: 32768, usage: 132 }), b = d.createBuffer({ size: 32768, usage: 9 }), c = d.createCommandEncoder(), p = c.beginComputePass(); p.setPipeline(k.pipes.main); p.setBindGroup(0, k.bind({ ...e.buf, ...e.view, lin: e.lin, res: o })); p.dispatchWorkgroups(32); p.end();
    c.copyBufferToBuffer(o, 0, b, 0, 32768); d.queue.submit([c.finish()]); await b.mapAsync(1); return [...new Float32Array(b.getMappedRange())];
  }, SRC);
  ANGLES.forEach((a, i) => {
    // ひざ裏の折り目の中では、向きが一つに決まらない点がある。全体の 95% で比べる
    const ok = Array.from({ length: 256 }, (_, j) => r.slice((i * 256 + j) * 4, (i * 256 + j) * 4 + 4)).filter((x) => !x[3]), at = (k: number, p: number) => ok.map((x) => x[k]!).sort((x, y) => x - y)[Math.floor((ok.length - 1) * p)]!;
    console.log(`  ${(a * 57.3).toFixed(0)}度: 往復 ${(at(0, 1) * 10).toFixed(3)}mm 向き 中央 ${at(1, 0.5).toFixed(2)}度 95% ${at(1, 0.95).toFixed(2)}度`);
    assert.ok(ok.length > 170, '調べた点の数'); assert.ok(at(0, 1) < 0.01, '往復の誤差'); assert.ok(at(1, 0.5) < 1 && at(1, 0.95) < 6, '面の向き');
  });
});
