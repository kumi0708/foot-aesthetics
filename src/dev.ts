import { Engine } from './gpu/engine.ts';
import { defaultState } from './core/state.ts';
import shoeFieldSrc from './shaders/shoefield.wgsl?raw';

const VIEWS: Record<string, number[]> = {
  hero: [-34, 26, 62, 0, 4.5, 11, 22], legs: [-50, 19, 97, 0.5, 15.8, 9, 25.5], top: [0, 66, 44, 0, 0, 12, 24], topR: [-6, 56, 36, -6, 1, 13, 24],
  medial: [60, 8, 10, -6, 7, 10, 24], lateral: [-68, 8, 10, -6, 7, 10, 22], front: [-6, 12, 62, -6, 5, 12, 18],
  back: [-6, 10, -55, -6, 6, 5, 22], sole: [-6, -60, 12, -6, 0, 12, 24], toes: [-16, 15, 46, -6, 1.2, 20, 17],
  toesTop: [-6, 34, 27, -6, 1, 20.5, 18], ankle: [-30, 14, -16, -6, 8, 5, 24], q34: [-42, 24, 50, -4, 4.5, 11, 20],
  macro: [-9, 12, 38, -4.4, 1.3, 21.5, 14],
};
/** 片足の姿勢データの末尾から数えた、ひざの角度の位置(後ろに服の軸 2×4 が続く) */
const KNEE = 12;
const canvas = document.querySelector('canvas')!;
const engine = new Engine(canvas);
const merge = (a: any, b: any) => { for (const k in b) { if (b[k] && typeof b[k] === 'object' && a[k]) merge(a[k], b[k]); else a[k] = b[k]; } return a; };
try {
  await engine.init();
  engine.resize(innerWidth, innerHeight);
  const capture = async (s: { view?: string | number[]; frames?: number; params?: object; sim?: number; live?: number; don?: number; donTime?: number; from?: number }) => {
    const v = typeof s.view === 'string' ? VIEWS[s.view]! : (s.view ?? VIEWS.hero!);
    engine.camera.position.set(v[0]!, v[1]!, v[2]!); engine.target.set(v[3]!, v[4]!, v[5]!); engine.camera.fov = v[6]!;
    const vert = Math.abs(v[0]! - v[3]!) + Math.abs(v[2]! - v[5]!) < 3;
    engine.camera.up.set(0, vert ? 0 : 1, vert ? (v[1]! > 0 ? -1 : 1) : 0);
    const st = merge(defaultState(), s.params ?? {}); (globalThis as any).__state = st;
    // sim 秒ぶんの物理を先に進め、その後に静止させて描画を収束させる
    engine.physics.don = [1, 1]; engine.physics.donTarget = [1, 1];
    engine.apply(st);
    if (s.sim !== undefined) { engine.physics.reset(); engine.physics.time = 0; }
    const n = Math.round((s.sim ?? 0) * 60);
    for (let i = 0; i < n; i += 4) { engine.physics.run(st, Math.min(4, n - i)); if (i % 40 === 0) await engine.device.queue.onSubmittedWorkDone(); }
    if (s.from !== undefined) { engine.physics.don = [s.from, s.from]; engine.physics.donTarget = [s.from, s.from]; for (let i = 0; i < 40; i++) engine.physics.run(st, 4); await engine.device.queue.onSubmittedWorkDone(); }
    if (s.don !== undefined) { engine.physics.donTarget = [s.don, s.don]; for (let i = 0; i < (s.donTime ?? 1) * 60; i += 4) { engine.physics.run(st, 4); if (i % 40 === 0) await engine.device.queue.onSubmittedWorkDone(); } }
    if (s.don !== undefined || s.from !== undefined) await engine.warm(st);
    engine.markDirty();
    for (let i = 0; i < (s.frames ?? 90); i++) {
      engine.apply(st); engine.frame(st);
      if (i % 8 === 7) await engine.device.queue.onSubmittedWorkDone();
    }
    for (let i = 0; i < (s.live ?? 0); i++) { engine.apply(st); engine.frame(st, { steps: 1, moving: true }); if (i % 3 === 2) await engine.device.queue.onSubmittedWorkDone(); }
    const url = canvas.toDataURL('image/png');
    await engine.device.queue.onSubmittedWorkDone();
    return url;
  };
  // 動いている状態(毎フレーム距離場を更新)での GPU 時間を測る
  const perf = async (o: { params?: object; view?: number[]; scale?: number; still?: boolean }) => {
    engine.resize(innerWidth, innerHeight, o.scale ?? 1);
    await capture({ params: o.params ?? {}, ...(o.view ? { view: o.view } : {}), frames: 2 });
    const st = merge(defaultState(), o.params ?? {}); const opt = o.still ? { moving: true } : { steps: 1, moving: true };
    // 専用シェーダーの用意と平均の初期化が済むまで空回しする
    for (let i = 0; i < 6; i++) { engine.frame(st, opt); await engine.device.queue.onSubmittedWorkDone(); }
    await engine.idle(); engine.timer.clear();
    const t0 = performance.now(); const n = 48;
    for (let i = 0; i < n; i++) { engine.apply(st); engine.frame(st, opt); if (i % 2) await engine.device.queue.onSubmittedWorkDone(); }
    await engine.device.queue.onSubmittedWorkDone();
    const wall = (performance.now() - t0) / n; await new Promise((r) => setTimeout(r, 60));
    return { adapter: engine.adapterInfo, wall, total: engine.timer.total, passes: engine.timer.ms, res: [engine.rw, engine.rh] };
  };
  const readBuffer = async (name: string) => {
    const src = (engine as any).buf[name] as GPUBuffer; const d = engine.device;
    const b = d.createBuffer({ size: src.size, usage: GPUBufferUsage.MAP_READ | GPUBufferUsage.COPY_DST });
    const e = d.createCommandEncoder(); e.copyBufferToBuffer(src, 0, b, 0, src.size); d.queue.submit([e.finish()]);
    await b.mapAsync(GPUMapMode.READ); const r = new Float32Array(b.getMappedRange().slice(0)); b.destroy(); return r;
  };
  /** 物理だけを固定刻みで進め、途中の診断値と最後の状態を返す(自動テスト用) */
  const simulate = async (o: { params?: object; seconds: number; settle?: number; don?: number; read?: string[] }) => {
    const st = merge(defaultState(), o.params ?? {});
    const ph = engine.physics; ph.don = [1, 1]; ph.donTarget = [1, 1]; ph.misfit = [false, false];
    engine.apply(st); ph.reset(); ph.time = 0;
    if (o.don !== undefined) ph.donTarget = [o.don, o.don];
    const max = { jointError: 0, penetration: 0, speed: 0, shoeError: 0, shoeViolation: 0 }; let finite = true;
    const n = Math.round(o.seconds * 60), settle = Math.round((o.settle ?? 1) * 60);
    for (let i = 0; i < n; i += 4) {
      ph.run(st, 4); const d = await ph.diagnose();
      for (const f of d) for (const k in max) {
        const v = (f as any)[k] as number; if (!Number.isFinite(v)) finite = false;
        if (i >= settle) (max as any)[k] = Math.max((max as any)[k], v);
      }
    }
    const names = ['pose', 'soft0', 'cloth0', 'jewel', 'shoeP', 'disp']; const bad: string[] = [];
    for (const b of names) if ((await readBuffer(b)).some((v) => !Number.isFinite(v))) bad.push(b);
    const data: Record<string, number[]> = {}; for (const b of o.read ?? []) data[b] = Array.from(await readBuffer(b));
    return { max, last: await ph.diagnose(), finite: finite && !bad.length, bad, data, don: [...ph.don], misfit: [...ph.misfit] };
  };
  /** 着脱の途中で、靴の革や底が皮膚の何 cm 内側まで入っているかを、体積全体で調べる(検証用)。足が触れて押し合う前の形で比べる */
  const OVERLAP = `const SHOE_OPEN = true;
@bind var<uniform> shape: Shape;
@bind var<uniform> look: Look;
@bind var<storage, read> tab: array<f32>;
@bind var<storage, read> disp: array<vec4f>;
@bind var<storage, read> pose: array<FootPose, 2>;
@bind var<storage, read> shoeP: array<ShoePose, 2>;
@bind var shoeT: texture_3d<f32>;
@bind var lin: sampler;
@bind var<storage, read_write> res: array<atomic<u32>, 4>;   // 足ごとに (深さと位置, 1mm を超える体積)
@compute @workgroup_size(4, 4, 4)
fn main(@builtin(global_invocation_id) g: vec3u) {
  let f = g.x / 64u; let p = pose[f].vol.xyz + (vec3f(f32(g.x % 64u), vec2f(g.yz)) + 0.5) * 0.2;
  if (shoeP[f].a.y < 0.5) { return; }
  let q = shoeLocal(shoeP[f], p); if (!shoeIn(q)) { return; }
  if (shoeDist(f, q).x > 0.0) { return; }
  let d = -footSDF(f, p).skin; if (d < 0.1) { return; }
  let c = vec3u((q - SHOE0) / SVOX);
  atomicMax(&res[f * 2u], (min(u32(d * 20.0), 255u) << 24u) | (min(c.x, 127u) << 17u) | (min(c.y, 255u) << 9u) | min(c.z, 511u));
  atomicAdd(&res[f * 2u + 1u], 1u);
}`;
  let ovK: any;
  const overlap = async () => {
    const e = engine as any, d = engine.device;
    ovK ??= await e.lib.compute('overlap', [...e.sources.visible.slice(0, 9), shoeFieldSrc, OVERLAP], ['main']);
    const r = d.createBuffer({ size: 16, usage: GPUBufferUsage.STORAGE | GPUBufferUsage.COPY_SRC }), b = d.createBuffer({ size: 16, usage: GPUBufferUsage.MAP_READ | GPUBufferUsage.COPY_DST });
    const enc = d.createCommandEncoder(), p = enc.beginComputePass(); p.setPipeline(ovK.pipes.main); p.setBindGroup(0, ovK.bind({ ...e.buf, shoeT: e.view.shoeT, lin: e.lin, res: r })); p.dispatchWorkgroups(32, 42, 36); p.end();
    enc.copyBufferToBuffer(r, 0, b, 0, 16); d.queue.submit([enc.finish()]); await b.mapAsync(GPUMapMode.READ); const u = new Uint32Array(b.getMappedRange().slice(0)); b.destroy(); r.destroy();
    return [0, 1].map((f) => { const v = u[f * 2]!; return { depth: (v >>> 24) / 20, at: [((v >>> 17) & 127) / 10 - 5.6, ((v >>> 9) & 255) / 10 - 0.15, (v & 511) / 10 - 1.2], volume: u[f * 2 + 1]! * 0.008 }; });
  };
  /** 左右の脚の重なり。両方の内側にある点の深さの最大(mm)。負はすき間。open = 太ももが外へ開いた角度(度), press = 触れて押される深さ(mm) */
  const LEGS = `const SHOE_OPEN = false;
@bind var<uniform> frame: Frame;
@bind var<uniform> shape: Shape;
@bind var<uniform> look: Look;
@bind var<storage, read> tab: array<f32>;
@bind var<storage, read> disp: array<vec4f>;
@bind var<storage, read> pose: array<FootPose, 2>;
@bind var<storage, read> shoeP: array<ShoePose, 2>;
@bind var coarseT: texture_3d<f32>;
@bind var fineT: texture_3d<f32>;
@bind var shoeT: texture_3d<f32>;
@bind var lin: sampler;
@bind var<storage, read_write> res: array<atomic<i32>, 2>;
@compute @workgroup_size(4, 4, 4)
fn main(@builtin(global_invocation_id) g: vec3u) {
  let q = vec3f(-12.0 + 0.4 * f32(g.x), 15.0 + 1.2 * f32(g.y), -5.0 + 0.4 * f32(g.z)); let l = kneeBent(kneeV(0u), q);
  let p = fromFoot(0u, pose[0].legP.xyz + qrot(pose[0].legQ, l)); let m = legOf(1u, toFoot(1u, p));
  atomicMax(&res[0], i32(-10000.0 * max(legD(0u, l).x, legD(1u, m).x)) + 1000000);
  atomicMax(&res[1], i32(-10000.0 * max(legRaw(0u, l, false), legRaw(1u, m, false))) + 1000000);
}`;
  let legK: any;
  const legs = async () => {
    const e = engine as any, d = engine.device; legK ??= await e.lib.compute('legs', [...e.sources.visible.slice(0, 11), LEGS], ['main']);
    const r = d.createBuffer({ size: 16, usage: GPUBufferUsage.STORAGE | GPUBufferUsage.COPY_SRC }), b = d.createBuffer({ size: 16, usage: GPUBufferUsage.MAP_READ | GPUBufferUsage.COPY_DST });
    const enc = d.createCommandEncoder(), p = enc.beginComputePass(); p.setPipeline(legK.pipes.main); p.setBindGroup(0, legK.bind({ ...e.buf, ...e.view, lin: e.lin, res: r })); p.dispatchWorkgroups(15, 12, 15); p.end();
    enc.copyBufferToBuffer(r, 0, b, 0, 16); d.queue.submit([enc.finish()]); await b.mapAsync(GPUMapMode.READ); const u = new Int32Array(b.getMappedRange().slice(0)); b.destroy(); r.destroy();
    const P = await readBuffer('pose'), n = P.length / 2, at = n - KNEE - 16;
    return { left: (u[0]! - 1e6) / 1000, raw: (u[1]! - 1e6) / 1000, open: [0, n].map((o) => (P[o + at]! * 180) / Math.PI), press: 10 * Math.max(...P.slice(at + 4, at + 16), ...P.slice(n + at + 4, n + at + 16)) };
  };
  /** 脱ぐ(dir=0)・履く(dir=1)動きを通しで進め、一定間隔で重なりを測る */
  const doffing = async (o: { params?: object; dir?: number; every?: number; trace?: boolean; idle?: boolean }) => {
    const st = merge(defaultState(), o.params ?? {}); const ph = engine.physics, dir = o.dir ?? 0, every = o.every ?? 6;
    ph.don = [1, 1]; ph.donTarget = [1, 1]; ph.misfit = [false, false]; engine.apply(st); ph.reset(); ph.time = 0;
    for (let i = 0; i < 60; i += 4) ph.run(st, 4);
    // 片足ずつ動かし、体重が両足へ戻るまで進める。止まらない時のために上限を置く
    if (dir) { ph.donTarget = [0, 0]; for (let i = 0; i < 900 && ph.busy(st); i += 4) ph.run(st, 4); await engine.device.queue.onSubmittedWorkDone(); }
    ph.donTarget = [dir, dir]; const out = [];
    for (let i = 0; i < 900; i += every) {
      for (let k = 0; k < every; k += 4) ph.run(st, Math.min(4, every - k));
      const ons = [...ph.don]; if (!o.idle && ons.every((x) => x === 0 || x === 1) && ph.busy(st)) continue;   // 体重だけを移している間は測らない
      out.push({ t: (i + every) / 60, on: ons[0], ons, foot: await overlap(), diag: (await ph.diagnose())[0], ...(o.trace ? { pose: Array.from((await readBuffer('pose')).slice(0, 32)), shoe: Array.from((await readBuffer('shoeP')).slice(0, 56)) } : {}) });
      if (ons[0] === dir && ons[1] === dir && !ph.busy(st)) break;
    }
    return out;
  };
  /** 1コマずつ進めて描き、ひざの曲がり(度)を [左, 右] で記録する(自動テスト用) */
  const knees = async (o: { params?: object; settle: number; frames: number }) => {
    const st = merge(defaultState(), o.params ?? {}), ph = engine.physics, out: number[][] = [];
    engine.apply(st); ph.reset(); ph.time = 0;
    for (let i = 0; i < o.settle * 60; i += 4) { ph.run(st, 4); if (i % 40 === 0) await engine.device.queue.onSubmittedWorkDone(); }
    for (let i = 0; i < o.frames; i++) { engine.frame(st, { steps: 1, moving: true }); const d = await readBuffer('pose'), n = d.length / 2; out.push([d[n - KNEE]!, d[n * 2 - KNEE]!].map((v) => (v * 180) / Math.PI)); }
    return out;
  };
  /** 着脱を1コマずつ進め、両足の姿勢・荷重・体重の配分を記録する(自動テスト用) */
  const donTrack = async (o: { params?: object; dir?: number; only?: 0 | 1; flip?: number; lead?: number; until?: number; hold?: boolean }) => {   // only = 片足だけ, flip = 途中で反対へ切り替えるコマ
    const st = merge(defaultState(), o.params ?? {}), ph = engine.physics, dir = o.dir ?? 0, out = [];
    ph.don = [dir ? 0 : 1, dir ? 0 : 1]; ph.donTarget = [...ph.don]; engine.apply(st); ph.reset(); ph.time = 0;
    for (let i = 0; i < (o.lead ?? 120); i += 4) ph.run(st, 4);   // lead = 始めるまでのコマ
    await engine.device.queue.onSubmittedWorkDone(); if (!o.hold) ph.donTarget = [dir, dir]; if (o.only !== undefined) ph.donTarget[1 - o.only] = 1 - dir;
    for (let i = 0; i < (o.until ?? 1200); i++) {
      if (i === o.flip) ph.donTarget = [1 - dir, 1 - dir];
      engine.frame(st, { steps: 1, moving: true }); const d = await readBuffer('pose'), n = d.length / 2, g = await ph.diagnose();
      out.push({ don: [...ph.don], feet: [0, 1].map((f) => ({ body: [...d.slice(f * n, f * n + 8)], leg: [...d.slice(f * n + 8, f * n + 16)], knee: d[f * n + n - KNEE]!, load: g[f]!.loadKg })) });
      if (!o.hold && !ph.busy(st)) break;   // hold = 着脱せず、選んだ動作のまま記録する
    }
    return out;
  };
  (globalThis as any).__fa = { donTrack, knees, overlap, doffing, simulate, perf, readBuffer, legs, diag: () => engine.physics.diagnose(), ready: true, engine, capture };
} catch (e) {
  (globalThis as any).__faError = String(e);
  throw e;
}
