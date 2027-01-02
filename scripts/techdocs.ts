/**
 * README の技術説明に使う画像を、実際の描画結果と GPU 内のデータから作る。
 *   node scripts/techdocs.ts inside            骨格・布・軟組織・距離場の断面
 *   node scripts/techdocs.ts passes            描画の途中段階
 *   node scripts/techdocs.ts looks [組の名前]  肌・爪・布・靴・宝飾・動き・座り姿・自分視点・着脱・光の一覧
 */
import { mkdirSync, writeFileSync } from 'node:fs';
import { launch } from './browser.ts';
import { viewFor } from '../src/core/presets.ts';
setTimeout(() => { console.error('170秒を超えたため中断'); process.exit(1); }, 170000).unref();
const OUT = 'docs/images/tech'; mkdirSync(OUT, { recursive: true });
const mode = process.argv[2] ?? 'inside', only = process.argv[3];
const { page, close, logs } = await launch({ width: 640, height: 480 });
const both = (x: object) => [x, x];

await page.evaluate(() => {
  const F = (globalThis as any).__fa, e = F.engine, d = e.device as GPUDevice;
  const H: any = (globalThis as any).__doc = {};
  H.buffer = async (src: GPUBuffer) => {
    const b = d.createBuffer({ size: src.size, usage: 9 }), c = d.createCommandEncoder(); c.copyBufferToBuffer(src, 0, b, 0, src.size); d.queue.submit([c.finish()]);
    await b.mapAsync(1); const r = new Float32Array(b.getMappedRange().slice(0)); b.destroy(); return r;
  };
  const half = (h: number) => { const s = h & 0x8000 ? -1 : 1, x = (h >> 10) & 31, m = h & 1023; return x === 31 ? (m ? NaN : s * Infinity) : x ? s * 2 ** (x - 15) * (1 + m / 1024) : s * 2 ** -14 * (m / 1024); };
  H.texture = async (name: string) => {
    const t = e.tex[name] as GPUTexture, full = t.format === 'rgba32float', row = Math.ceil((t.width * (full ? 16 : 8)) / 256) * 256;
    const b = d.createBuffer({ size: row * t.height, usage: 9 }), c = d.createCommandEncoder(); c.copyTextureToBuffer({ texture: t }, { buffer: b, bytesPerRow: row }, [t.width, t.height]); d.queue.submit([c.finish()]);
    await b.mapAsync(1); const raw = b.getMappedRange(), v = full ? new Float32Array(raw) : new Uint16Array(raw), n = row / (full ? 4 : 2), o = new Float32Array(t.width * t.height * 4);
    for (let y = 0; y < t.height; y++) for (let x = 0; x < t.width * 4; x++) { const q = v[y * n + x]!; o[y * t.width * 4 + x] = full ? q : half(q); }
    b.destroy(); return { w: t.width, h: t.height, v: o };
  };
  H.jpeg = async (c: OffscreenCanvas, q = 0.88) => { const r = new Uint8Array(await (await c.convertToBlob({ type: 'image/jpeg', quality: q })).arrayBuffer()); let s = ''; for (let i = 0; i < r.length; i += 8192) s += String.fromCharCode(...r.subarray(i, i + 8192)); return btoa(s); };
  H.image = async (url: string) => { const im = new Image(); im.src = url; await im.decode(); const c = new OffscreenCanvas(im.width, im.height); c.getContext('2d')!.drawImage(im, 0, 0); return c; };
  /** 画素ごとの関数から画像を作る */
  H.paint = (w: number, h: number, f: (i: number) => number[]) => { const c = new OffscreenCanvas(w, h), g = c.getContext('2d')!, m = g.createImageData(w, h); for (let i = 0; i < w * h; i++) { const [r, k, b] = f(i); m.data.set([r! * 255, k! * 255, b! * 255, 255], i * 4); } g.putImageData(m, 0, 0); return c; };
  /** 足ローカル → ワールド → 画面 */
  H.project = (f: number, p: number[]) => {
    const [x, z, yaw, sg, sc] = e.footFrame[f], c = Math.cos(yaw), s = Math.sin(yaw), a = p[0]! * sc * sg, b = p[2]! * sc;
    const w = e.camera.position.clone().set(a * c + b * s + x, p[1]! * sc, -a * s + b * c + z), dist = w.distanceTo(e.camera.position); w.project(e.camera);
    return [(w.x * 0.5 + 0.5) * e.canvas.width, (0.5 - w.y * 0.5) * e.canvas.height, dist];
  };
  /** 図を重ねる下地。彩度と明るさを落とす */
  H.base = async (o: object, dim = 0.55) => { const c = await H.image(await F.capture(o)), g = c.getContext('2d')!; g.fillStyle = `rgba(14,16,22,${dim})`; g.fillRect(0, 0, c.width, c.height); return c; };
});
const write = (name: string, b64: string) => { const b = Buffer.from(b64, 'base64'); writeFileSync(`${OUT}/${name}.jpg`, b); console.log(name, (b.length / 1024).toFixed(0) + 'KB'); };
const size = (w: number, h: number, scale = 1) => page.evaluate(([w, h, s]) => (globalThis as any).__fa.engine.resize(w, h, s), [w, h, scale] as const);

if (mode === 'inside') {
  await size(960, 640);
  const view = [-50, 15, 34, -5, 6, 11, 20];
  // 骨格: 剛体の位置と向き、関節、腱を GPU から読み、描画に重ねる
  if (!only || only === 'bones') for (const [name, motion] of [['bones-stand', { mode: 'stand' }], ['bones-tiptoe', { mode: 'tiptoe', amount: 0.9 }]] as const)
    write(name, await page.evaluate(async ([view, motion]) => {
      const H = (globalThis as any).__doc, e = (globalThis as any).__fa.engine, c = await H.base({ view, sim: 3, frames: 70, params: { motion } }), g = c.getContext('2d')!;
      const B = await H.buffer(e.buf.bodies), K = await H.buffer(e.buf.skel), NB = K[0], NJ = 40, NC = 13; g.lineCap = 'round';
      for (const f of [1, 0]) {
        const at = (b: number, p: number[]) => {   // 基準姿勢の点 p を、骨 b の今の位置と向きへ移す
          const o = (f * 27 + b) * 16, r = [0, 1, 2].map((k) => p[k]! - K[16 + b * 4 + k]), [x, y, z, w] = [B[o + 4], B[o + 5], B[o + 6], B[o + 7]];
          const t = [2 * (y * r[2]! - z * r[1]!), 2 * (z * r[0]! - x * r[2]!), 2 * (x * r[1]! - y * r[0]!)];
          return H.project(f, [r[0]! + w * t[0]! + y * t[2]! - z * t[1]! + B[o], r[1]! + w * t[1]! + z * t[0]! - x * t[2]! + B[o + 1], r[2]! + w * t[2]! + x * t[1]! - y * t[0]! + B[o + 2]]);
        };
        const v = (i: number) => [K[i * 4], K[i * 4 + 1], K[i * 4 + 2], K[i * 4 + 3]], J = 4 + NB, C = J + NJ * 2 + NC * 2;
        const line = (a: number[], b: number[], col: string, w: number) => { g.strokeStyle = col; g.lineWidth = w; g.beginPath(); g.moveTo(a[0]!, a[1]!); g.lineTo(b[0]!, b[1]!); g.stroke(); };
        for (let i = 0; i < K[3]; i++) { const h = v(C + i * 3), col = ['#ff6b5e', '#ffb04a', '#ffd75e'][h[2]!] ?? '#fff'; line(at(h[0]!, v(C + i * 3 + 1)), at(h[1]!, v(C + i * 3 + 2)), col, 2.5); }
        for (let i = 0; i < K[1]; i++) { const h = v(J + i * 2), p = v(J + i * 2 + 1); for (const b of [h[0]!, h[1]!]) line(at(b, v(4 + b)), at(b, p), 'rgba(236,240,248,.92)', 5); }
        for (let i = 0; i < K[1]; i++) { const h = v(J + i * 2), p = at(h[0]!, v(J + i * 2 + 1)); g.fillStyle = h[2]! >= 8 ? '#4fc3ff' : '#8fa3bd'; g.beginPath(); g.arc(p[0], p[1], h[2]! >= 8 ? 6 : 3.5, 0, 7); g.fill(); }
      }
      return H.jpeg(c);
    }, [view, motion] as any));
  // 布: 節点を結んだ格子。手前に見える側だけを描く
  if (!only || only === 'cloth') write('cloth-grid', await page.evaluate(async (view) => {
    const H = (globalThis as any).__doc, e = (globalThis as any).__fa.engine, c = await H.base({ view, sim: 2, frames: 70, params: { textile: [{ type: 'tights' }, { type: 'tights' }], photo: { fstop: 22 } } }, 0.3), g = c.getContext('2d')!;
    const P = await H.buffer(e.buf.cloth0), A = await H.texture('gA0'), CT = 78, CA = 40;
    for (let f = 0; f < 2; f++) { const q: any[] = []; for (let i = 0; i < CT * CA; i++) { const o = (f * CT * CA + i) * 4, s = H.project(f, [P[o], P[o + 1], P[o + 2]]), x = Math.round(s[0]), y = Math.round(s[1]); const z = x >= 0 && y >= 0 && x < A.w && y < A.h ? A.v[(y * A.w + x) * 4] : 0; q.push([...s, s[2] < z + 0.35]); }
      for (let t = 0; t < CT; t++) for (let a = 0; a < CA; a++) { const p = q[t * CA + a]; if (!p[3]) continue; for (const [n, col] of [[t * CA + ((a + 1) % CA), 'rgba(120,214,255,.8)'], [t + 1 < CT ? (t + 1) * CA + a : -1, 'rgba(255,196,120,.7)']] as const) { const r = q[n]; if (!r || !r[3]) continue; g.strokeStyle = col; g.lineWidth = 1.1; g.beginPath(); g.moveTo(p[0], p[1]); g.lineTo(r[0], r[1]); g.stroke(); } } }
    return H.jpeg(c);
  }, view));
  // 軟組織: 格子点を、静止形状からの動きの大きさで塗り分ける
  if (!only || only === 'soft') write('soft-tissue', await page.evaluate(async (view) => {
    const H = (globalThis as any).__doc, e = (globalThis as any).__fa.engine, c = await H.base({ view, sim: 3, frames: 70, params: { motion: { mode: 'tiptoe', amount: 0.9 } } }, 0.62), g = c.getContext('2d')!;
    const P = await H.buffer(e.buf.soft0), D = await H.buffer(e.buf.disp), n = P.length / 8, m: any[] = []; (globalThis as any).__soft = [P.slice(0, 12), D.slice(0, 12)];
    for (let f = 0; f < 2; f++) for (let i = 0; i < n; i++) { const o = (f * n + i) * 4, s = H.project(f, [P[o], P[o + 1], P[o + 2]]); m.push([...s, Math.hypot(D[o], D[o + 1], D[o + 2])]); }
    m.sort((a, b) => b[2] - a[2]); for (const [x, y, , k] of m) { const t = Math.min(k / 0.3, 1); g.fillStyle = `hsla(${210 - 200 * t},90%,${62 + 6 * t}%,.85)`; g.beginPath(); g.arc(x, y, 1.6 + 2.6 * t, 0, 7); g.fill(); }
    return H.jpeg(c);
  }, view));
  // 距離場: 足と靴を縦に切った断面。線は 2.5mm ごとの等距離線
  if (!only || only === 'sdf') for (const [name, type] of [['sdf-foot', 'none'], ['sdf-shoe', 'pumps']] as const) write(name, await page.evaluate(async (type) => {
    const H = (globalThis as any).__doc, F = (globalThis as any).__fa, e = F.engine, d = e.device as GPUDevice, W = 1056, Hh = 576; await F.capture({ sim: 3, frames: 4, params: { shoe: [{ type }, { type }] } });
    const shoeField = (await import('/src/shaders/shoefield.wgsl' + '?raw')).default;
    const k = await e.lib.compute('slice', [...e.sources.visible.slice(0, 9), shoeField, `const SHOE_OPEN = false;
@bind var<uniform> shape: Shape;
@bind var<uniform> look: Look;
@bind var<storage, read> tab: array<f32>;
@bind var<storage, read> disp: array<vec4f>;
@bind var<storage, read> pose: array<FootPose, 2>;
@bind var<storage, read> shoeP: array<ShoePose, 2>;
@bind var shoeT: texture_3d<f32>;
@bind var lin: sampler;
@bind var<storage, read_write> res: array<vec2f>;
@compute @workgroup_size(8, 8)
fn main(@builtin(global_invocation_id) g: vec3u) {
  let p = vec3f(0.9, 14.6 - (f32(g.y) + 0.5) * 0.0275, -1.8 + (f32(g.x) + 0.5) * 0.0275); var s = 9.0;
  if (shoeP[0].a.y > 0.5) { let q = shoeLocal(shoeP[0], p); if (shoeIn(q)) { s = shoeDist(0u, q).x; } }
  res[g.y * ${W}u + g.x] = vec2f(footSDF(0u, p).skin, s);
}`].filter((x, i, a) => a.indexOf(x) === i), ['main']);
    const r = d.createBuffer({ size: W * Hh * 8, usage: GPUBufferUsage.STORAGE | GPUBufferUsage.COPY_SRC }), c = d.createCommandEncoder(), p = c.beginComputePass(); p.setPipeline(k.pipes.main); p.setBindGroup(0, k.bind({ ...e.buf, shoeT: e.view.shoeT, lin: e.lin, res: r })); p.dispatchWorkgroups(W / 8, Hh / 8); p.end(); d.queue.submit([c.finish()]);
    const v = await H.buffer(r), mix = (a: number[], b: number[], t: number) => a.map((x, i) => x + (b[i]! - x) * t), st = (x: number) => Math.min(Math.max(x, 0), 1);
    return H.jpeg(H.paint(W, Hh, (i: number) => {
      const a = v[i * 2], s = v[i * 2 + 1], y = 14.6 - (Math.floor(i / W) + 0.5) * 0.0275; if (y < 0) return [0.1, 0.1, 0.12];
      const l = Math.abs(((a / 0.25) % 1 + 1.5) % 1 - 0.5) * 0.25 / 0.0275, line = 1 - st(l - 0.2);
      let q = a < 0 ? mix([0.98, 0.74, 0.62], [0.55, 0.16, 0.16], st(-a / 2.6)) : mix([0.55, 0.78, 0.95], [0.07, 0.11, 0.24], st(a / 4)); q = mix(q, a < 0 ? [0.35, 0.08, 0.08] : [0.95, 0.98, 1], line * (a < 0 ? 0.45 : 0.35));
      q = mix(q, [0.13, 0.12, 0.14], st(0.5 - s / 0.0275)); q = mix(q, [1, 0.84, 0.4], 1 - st(Math.abs(s) / 0.0275 - 0.6)); return mix(q, [1, 1, 1], 1 - st(Math.abs(a) / 0.0275 - 0.8));
    }), 0.9);
  }, type));
}
if (mode === 'passes') {
  await size(720, 405);
  const P = { shoe: both({ type: 'heelSandal', material: 'satin', color: '#b8862f' }), anklet: both({ type: 'rope' }), photo: { fstop: 22 } };
  // 動作中と同じ設定で描き、その1フレームの途中結果を取り出す
  const r = await page.evaluate(async (P) => {
    const H = (globalThis as any).__doc, F = (globalThis as any).__fa, o: Record<string, string> = {}; const url = await F.capture({ view: [-40, 20, 46, -1, 4.6, 11.5, 21], sim: 2, frames: 2, live: 24, params: P });
    o['pass-final'] = await H.jpeg(await H.image(url)); const T: any = {}; for (const n of ['gA0', 'gN0', 'gC', 'gM', 'gK', 'dirD', 'dirS', 'rawD', 'rawS', 'sD']) T[n] = await H.texture(n);
    const { w, h } = T.gA0, put = async (n: string, f: (i: number) => number[]) => { o[n] = await H.jpeg(H.paint(w, h, f), 0.8); };
    const tone = (t: any, k: number) => (i: number) => [0, 1, 2].map((c) => { const x = Math.max(t.v[i * 4 + c] * k, 0); return (x / (1 + x)) ** (1 / 2.2); });
    const A = T.gA0.v, N = T.gN0.v, C = T.gC.v; const col = [[0.05, 0.06, 0.09], [0.35, 0.38, 0.45], [0.95, 0.66, 0.55], [0.85, 0.2, 0.3], [0.3, 0.55, 0.85], [0.95, 0.75, 0.3], [0.5, 0.9, 0.9], [0.6, 0.45, 0.85], [0.5, 0.8, 0.45]];
    o.ids = [...new Set(Array.from({ length: w * h }, (_, i) => A[i * 4 + 1]))].join(',');
    await put('pass-depth', (i) => { const z = A[i * 4], t = A[i * 4 + 1] ? Math.min(Math.max((95 - z) / 60, 0), 1) : 0; return [t, t, t]; });
    await put('pass-id', (i) => col[A[i * 4 + 1]] ?? [1, 0, 1]);
    await put('pass-normal', (i) => (A[i * 4 + 1] ? [0, 1, 2].map((c) => N[i * 4 + c] * 0.5 + 0.5) : [0, 0, 0]));
    await put('pass-albedo', (i) => [0, 1, 2].map((c) => Math.max(C[i * 4 + c], 0) ** (1 / 2.2)));
    await put('pass-direct', tone(T.dirD, 1.4)); await put('pass-spec', tone(T.rawS, 1.6)); await put('pass-indirect', tone({ v: T.rawD.v.map((x: number, k: number) => x - T.dirD.v[k]) }, 4));
    await put('pass-filtered', tone(T.sD, 1.4)); return o;
  }, P);
  console.log('物体の番号', r.ids); delete r.ids; for (const n in r) write(n, r[n]!);
}
if (mode === 'looks') {
  const V = { pair: [-42, 20, 48, -1, 4.6, 11.5, 21], shoe: [-52, 19, 42, -1, 4.8, 11, 22], nail: [-9, 14, 40, -5.6, 1.2, 20.3, 13], leg: [-34, 17, 30, -5.5, 6.2, 11, 19], ankle: [-32, 16, 26, -5.8, 8.6, 6.5, 12], side: [-66, 13, 30, -1, 7, 11, 24] };
  const shot = async (name: string, view: number[], params: object, o: object = {}) => write(name, await page.evaluate(async (x) => { const H = (globalThis as any).__doc; return H.jpeg(await H.image(await (globalThis as any).__fa.capture(x)), 0.86); }, { view, params, sim: 2, frames: 80, ...o }));
  const nails = (x: object) => ({ nails: Array.from({ length: 10 }, () => ({ ...x })) });
  const groups: Record<string, () => Promise<void>> = {
    skin: async () => {
      for (const [i, m] of [0.05, 0.27, 0.55, 0.9, 1.35].entries()) await shot(`skin-${i}`, V.pair, { skin: { melanin: m } });
      // 皮下散乱と透過を切った場合との比較
      for (const v of [0, 1]) await shot(`sss-${v}`, [-12, 12, 41, -5.3, 1.3, 19.8, 15], { skin: { sss: v * 1.5 }, nails: nails({ finish: 'none' }).nails, photo: { fstop: 22 } });
    },
    nail: async () => { for (const [n, x] of Object.entries({ gel: {}, matte: { color: '#8a3b4a' }, pearl: { color: '#f0d8dc' }, metallic: { color: '#c9a25c' }, glitter: { color: '#b56a8c' }, french: { color: '#f1c9bd' } })) await shot(`nail-${n}`, V.nail, nails({ finish: n, ...x })); await shot('nail-marble', V.nail, nails({ finish: 'gel', art: 'marble', color: '#24485c', color2: '#f3ead8' })); await shot('nail-flower', V.nail, nails({ finish: 'gel', art: 'flower', color: '#d98a98', color2: '#fff4ee' })); },
    textile: async () => { for (const [n, x] of Object.entries({ d10: { type: 'stocking', denier: 10 }, d30: { type: 'tights', denier: 30 }, d80: { type: 'tights', denier: 80 }, fishnet: { type: 'tights', pattern: 'fishnet' }, dots: { type: 'tights', pattern: 'dots' }, lace: { type: 'tights', pattern: 'lace' } })) await shot(`textile-${n}`, V.leg, { textile: both(x), photo: { fstop: 22 } }); for (const [n, x] of Object.entries({ toe: {}, toecap: { toe: 'reinforced' } })) await shot(`textile-${n}`, [-38, 30, 66, -4.5, 2.2, 17.5, 11], { textile: both({ type: 'stocking', ...x }), photo: { fstop: 22 } }); },
    shoe: async () => { const C: Record<string, object> = { stiletto: { color: '#9d0b18' }, pumps: {}, heelSandal: { material: 'satin', color: '#b8862f' }, openToe: { material: 'leather', color: '#7a3b2a' }, ballet: { material: 'satin', color: '#d9a3a0' }, sneaker: { material: 'leather', color: '#eceae6' }, bootie: { material: 'suede', color: '#4a3528' }, wedge: { material: 'leather', color: '#a9743f' }, clearHeel: { material: 'resin', color: '#dfe9ff' }, flatSandal: { material: 'leather', color: '#8a5a34' } }; for (const n in C) await shot(`shoe-${n}`, V.shoe, { shoe: both({ type: n, ...C[n] }) }, { frames: 64 }); },
    jewel: async () => { for (const n of ['slim', 'double', 'rope', 'diamond', 'pearl', 'bangle']) await shot(`jewel-${n}`, V.ankle, { anklet: both({ type: n, metal: n === 'diamond' ? 'platinum' : 'gold', thickness: n === 'diamond' ? 2.4 : 1.6, charm: n === 'slim' ? 'heart' : 'none' }) }); },
    motion: async () => { for (const [n, m, t] of [['tiptoe', { mode: 'tiptoe', amount: 0.9 }, 3], ['pointe', { mode: 'pointe', amount: 0.9 }, 3], ['curl', { mode: 'toeCurl', amount: 1 }, 1.6], ['spread', { mode: 'toeSpread', amount: 1 }, 1.7], ['walk', { mode: 'walk', amount: 0.8 }, 2.35], ['circle', { mode: 'ankleCircle', amount: 1 }, 2.2]] as const) await shot(`motion-${n}`, n === 'walk' ? [-100, 17, 82, 0, 12.5, 11, 27] : V.side, { motion: m }, { sim: t }); },
    boot: async () => {
      const C: Record<string, object> = { heelBoot: { color: '#121011', heel: 9.5 }, midBoot: { color: '#2a1a14' }, kneeBoot: { color: '#14100f', heel: 8 }, ridingBoot: { color: '#3b2015', heel: 2.5 }, laceBoot: { color: '#141314', heel: 3 }, westernBoot: { color: '#8a5430', heel: 4.5 }, slouchBoot: { material: 'suede', color: '#8a6a4e', heel: 6 }, overKnee: { material: 'suede', color: '#8a8078', heel: 8 }, thighBoot: { material: 'enamel', heel: 9.5 } };
      for (const n in C) await shot(`boot-${n}`, [-107.5, 25, 118.4, 1, 32, 9.4, 27.5], { shoe: both({ type: n, material: 'leather', ...C[n] }) }, { frames: 64 });
    },
    doff: async () => { for (const [i, t] of [0, 1.5, 2.4, 3.2, 4.8, 7].entries()) await shot(`doff-${i}`, [-104, 25, 74, 2, 21, -10, 25], { motion: { mode: 'neutral' }, shoe: both({ type: 'pumps' }) }, t ? { don: 0, donTime: t, frames: 64 } : { frames: 64 }); },
    tall: async () => { for (const [i, t] of [0, 1.3, 2.8, 3.5].entries()) await shot(`tall-${i}`, [-112, 34, -112, 0, 25, -8, 25], { motion: { mode: 'neutral' }, shoe: both({ type: 'kneeBoot', material: 'leather', color: '#14100f', heel: 8 }) }, t ? { don: 0, donTime: t, frames: 64 } : { frames: 64 }); },
    // 腰かけの残像が次の画に残らないよう、座る姿は最後に撮る
    seat: async () => { for (const m of ['seiza', 'hugKnees', 'sit']) await shot(`seat-${m}`, [...viewFor(m, false, false)].slice(0, 7) as number[], { motion: { mode: m }, ...(m === 'sit' ? { wear: { skirt: true }, shoe: both({ type: 'stiletto', color: '#9d0b18' }), textile: both({ type: 'stocking' }) } : {}) }, { sim: 7 }); },
    own: async () => { const boots = { wear: { skirt: true }, shoe: both({ type: 'overKnee' }), textile: both({ type: 'tights', pattern: 'fishnet', color: '#0c0b0d' }) };
      for (const m of ['stand', 'hugKnees', 'sit']) await shot(`own-${m}`, [...viewFor(m, true, false, m === 'sit')].slice(0, 7) as number[], { motion: { mode: m === 'stand' ? 'neutral' : m }, ...(m === 'sit' ? boots : {}) }, { sim: 7 }); },
    light: async () => {
      const P = [19, 3.2, 17, 8.5]; for (let k = 0; k < 4; k++) await shot(`light-${k}`, V.pair, { shoe: both({ type: 'pumps' }), photo: { envPower: 0.01, lights: P.map((p, i) => ({ power: i === k ? p * [1.2, 6, 3, 2.5][k]! : 0 })) } });
      await shot('light-all', V.pair, { shoe: both({ type: 'pumps' }) });
      for (const [n, c] of [['marble', '#e6e0da'], ['wood', '#b98c62'], ['glass', '#8a8a90'], ['cloth', '#6d5a62']] as const) await shot(`floor-${n}`, V.pair, { photo: { floor: n, floorColor: c, floorGloss: n === 'glass' ? 0.85 : 0.45 } });
    },
    refine: async () => {
      // 同じ場所を、動作中の内部解像度の1枚・積み上げ後・静止画で比べる
      const o = { shoe: both({ type: 'heelSandal', material: 'satin', color: '#b8862f' }), anklet: both({ type: 'diamond', metal: 'platinum', thickness: 2.2 }) }, v = [-40, 16, 40, -5.6, 5, 10, 15];
      await size(560, 420, 0.4); await shot('refine-live', v, o, { frames: 2, live: 40 });
      write('refine-raw', await page.evaluate(async () => { const H = (globalThis as any).__doc, t = await H.texture('cur'), a = H.paint(t.w, t.h, (i: number) => [0, 1, 2].map((c) => { const x = Math.max(t.v[i * 4 + c] * 1.1, 0); return Math.min((x / (1 + x)) ** (1 / 1.5) * 1.15, 1); })), c = new OffscreenCanvas(560, 420), g = c.getContext('2d')!; g.imageSmoothingEnabled = false; g.drawImage(a, 0, 0, 560, 420); return H.jpeg(c, 0.86); }));
      await size(560, 420, 1); await shot('refine-still', v, o, { frames: 200 });
    },
  };
  await size(560, 420);
  for (const n of only ? only.split(',') : Object.keys(groups)) await groups[n]!();
}
logs.forEach((l) => console.log(l)); await close(); process.exit(0);
