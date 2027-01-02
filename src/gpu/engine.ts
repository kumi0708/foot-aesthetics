import { PerspectiveCamera, Vector3 } from 'three';
import common from '../shaders/common.wgsl?raw';
import footSrc from '../shaders/foot.wgsl?raw';
import bakeEvalSrc from '../shaders/bakeeval.wgsl?raw';
import bakeSrc from '../shaders/bake.wgsl?raw';
import bakeFineSrc from '../shaders/bakefine.wgsl?raw';
import spaceSrc from '../shaders/space.wgsl?raw';
import sceneSrc from '../shaders/scene.wgsl?raw';
import skinSrc from '../shaders/skin.wgsl?raw';
import nailSrc from '../shaders/nail.wgsl?raw';
import nailMatSrc from '../shaders/nailmat.wgsl?raw';
import floorSrc from '../shaders/floor.wgsl?raw';
import propsSrc from '../shaders/props.wgsl?raw';
import seatSrc from '../shaders/seat.wgsl?raw';
import cameraSrc from '../shaders/camera.wgsl?raw';
import visibleSrc from '../shaders/visible.wgsl?raw';
import gbufferSrc from '../shaders/gbuffer.wgsl?raw';
import lightSrc from '../shaders/light.wgsl?raw';
import directSrc from '../shaders/direct.wgsl?raw';
import indirectSrc from '../shaders/indirect.wgsl?raw';
import temporalSrc from '../shaders/temporal.wgsl?raw';
import atrousSrc from '../shaders/atrous.wgsl?raw';
import sssSrc from '../shaders/sss.wgsl?raw';
import compositeSrc from '../shaders/composite.wgsl?raw';
import bloomSrc from '../shaders/bloom.wgsl?raw';
import taauSrc from '../shaders/taau.wgsl?raw';
import dofSrc from '../shaders/dof.wgsl?raw';
import postSrc from '../shaders/post.wgsl?raw';
import poseSrc from '../shaders/pose.wgsl?raw';
import clothSampleSrc from '../shaders/clothsample.wgsl?raw';
import clothSrc from '../shaders/cloth.wgsl?raw';
import textileSrc from '../shaders/textile.wgsl?raw';
import shoeSrc from '../shaders/shoe.wgsl?raw';
import shoeGeoSrc from '../shaders/shoegeo.wgsl?raw';
import shoeSampleSrc from '../shaders/shoesample.wgsl?raw';
import legBakeSrc from '../shaders/legbake.wgsl?raw';
import shoeBakeSrc from '../shaders/shoebake.wgsl?raw';
import shoeCoarseSrc from '../shaders/shoecoarse.wgsl?raw';
import shoeRelaxSrc from '../shaders/shoerelax.wgsl?raw';
import shoeBlurSrc from '../shaders/shoeblur.wgsl?raw';
import shoeBodySrc from '../shaders/shoebody.wgsl?raw';
import shoeMatSrc from '../shaders/shoemat.wgsl?raw';
import shoeFieldSrc from '../shaders/shoefield.wgsl?raw';
import bootSrc from '../shaders/boot.wgsl?raw';
import jewelSrc from '../shaders/jewel.wgsl?raw';
import jewelSampleSrc from '../shaders/jewelsample.wgsl?raw';
import gemSrc from '../shaders/gem.wgsl?raw';
import softSampleSrc from '../shaders/softsample.wgsl?raw';
import softSrc from '../shaders/soft.wgsl?raw';
import motionSrc from '../shaders/motion.wgsl?raw';
import physicsSrc from '../shaders/physics.wgsl?raw';
import finalizeSrc from '../shaders/finalize.wgsl?raw';
import { StructLayout } from './layout.ts';
import { ShaderLib, type Kernel, type Resource } from './kernel.ts';
import { GpuTimer } from './timer.ts';
import { LEG_ONLY, legRoom, malleolusShift, relief, thighFlesh } from '../anatomy/body.ts';
import { buildFootShape, TABLE_FLOATS, type FootShape } from '../anatomy/shape.ts';
import { bootTop, LookLayout, packLook } from '../core/look.ts';
import { defaultState, type State } from '../core/state.ts';
import { CLOTH_NODES, Physics, SOFT_NODES } from './physics.ts';
import { buildSkeleton, schedule, SKEL_VEC4 } from '../anatomy/skeleton.ts';

/** すねから太ももまでの距離場(横と前後 0.25cm、上下 0.42cm 間隔) */
const LEG = [84, 144, 80] as const;
export const VOL = { cnx: 32, cny: 72, cnz: 72, vox: 0.1 };
export const FrameLayout = new StructLayout('Frame', {
  viewProj: 'mat4x4f', invViewProj: 'mat4x4f', prevViewProj: 'mat4x4f',
  camPos: 'vec4f', camR: 'vec4f', camU: 'vec4f', camF: 'vec4f',
  res: 'vec4f', jitter: 'vec4f', misc: 'vec4f', lens: 'vec4f',
  foot: ['vec4f', 2], footS: ['vec4f', 2], strip: 'vec4f', // strip.x = 照明の計算を始める行
});
export const ShapeLayout = new StructLayout('Shape', { tendon: 'vec4f', nail: ['vec4f', 5], nailH: ['vec4f', 5], toeRest: ['vec4f', 5], toeLen: ['vec4f', 2], legBox: ['vec4f', 2], leg: 'vec4f' });
export const POSE_FLOATS = 112;
const SHOE_DIM = [112, 256, 288] as const;
/** 靴1足ぶんの状態(ShoePose)の大きさ */
export const SHOE_FLOATS = 40;
const SHOE_SLICES = 72;

/** 物理演算の開始姿勢。以後は GPU 側の剛体から毎ステップ書き換えられる。 */
export function restPose(s: FootShape): Float32Array<ArrayBuffer> {
  const p = new Float32Array(POSE_FLOATS);
  p.set([0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, -6.4, -0.6, -2.2, 0]);
  s.toes.forEach((t, i) => {
    const [yaw, mtp, pip, dip, roll] = t.rest;
    p.set([...t.mtp, t.scale, mtp, pip, dip, yaw, t.pip, t.dip, t.tip, roll], 20 + i * 12);
  });
  return p;
}
const halton = (i: number, b: number) => { let f = 1, r = 0; while (i > 0) { f /= b; r += f * (i % b); i = Math.floor(i / b); } return r; };

const TEX: Record<string, GPUTextureFormat> = {
  vis: 'rgba32float', gA0: 'rgba32float', gA1: 'rgba32float', gN0: 'rgba16float', gN1: 'rgba16float', gC: 'rgba16float', gM: 'rgba16float', gK: 'rgba16float',
  dirD: 'rgba16float', dirS: 'rgba16float', rawD: 'rgba16float', rawS: 'rgba16float', hD0: 'rgba16float', hD1: 'rgba16float', hS0: 'rgba16float', hS1: 'rgba16float',
  fD0: 'rgba16float', fD1: 'rgba16float', fS0: 'rgba16float', fS1: 'rgba16float', sD: 'rgba16float',
  dof: 'rgba16float', cur: 'rgba16float', mv: 'rgba16float', acc0: 'rgba32float', acc1: 'rgba32float',
};

/** 機能ごとに専用の版を作る、重いシェーダー */
type Heavy = 'visible' | 'gbuffer' | 'direct' | 'indirect';

export interface FrameOptions { moving?: boolean; maxAccum?: number; steps?: number }

export class Engine {
  device!: GPUDevice;
  ctx!: GPUCanvasContext;
  camera = new PerspectiveCamera(24, 1, 1, 900);
  target = new Vector3(0, 4, 11);
  timer!: GpuTimer;
  physics!: Physics;
  shape!: FootShape;
  /** 内部解像度の倍率 */ scale = 1;
  /** 収束モードで積分した標本数 */ accum = 0;
  stillFrames = 0;
  /** 設定を変えてからのフレーム数。直後は古い履歴を早く捨てる */
  private lookAge = 0;
  frameIndex = 0;
  adapterInfo = '';
  private k!: Record<'bakeOpen' | 'bakefineOpen' | 'bake' | 'bakefine' | 'finalize' | 'temporal' | 'atrous' | 'sss' | 'composite' | 'bloom' | 'dof' | 'taau' | 'shoebake' | 'shoeblur' | 'shoecoarse' | 'shoerelax' | 'legbake', Kernel>;
  private post!: { kernel: Kernel; pipeline: GPURenderPipeline };
  buf: Record<string, GPUBuffer> = {};
  private vol!: Record<string, GPUTexture>;
  private tex: Record<string, GPUTexture> = {};
  private view: Record<string, GPUTextureView> = {};
  private lin!: GPUSampler;
  private prevVP: Float32Array | null = null;
  private shapeKey = '';
  /** 足側の体形(ふくらはぎ等を除く)と、それに合わせ終えた宝飾・靴の木型の状態 */
  private footKey = ''; private jewelFoot = ''; private lastFoot = ''; private waitFoot = ''; private waitFrom = 0; private bones: [number, number, number][] | null = null;
  private lookKey = '';
  private camKey = '';
  private textileKey = '';
  private shoeKey = '';
  private jewelKey = '';
  private dirty = true;
  private travel = 0;
  private toeOut = 1; private stoolZ = 0;
  private coarseShape = false;
  rw = 1; rh = 1;
  constructor(readonly canvas: HTMLCanvasElement) {}

  private lib!: ShaderLib;
  private sources!: Record<Heavy, string[]>;
  private variants = new Map<string, Kernel | null>();
  /**
   * 使わない機能の分岐を定数で落とした専用シェーダーを作る。
   * bit0 = 靴, bit1 = ジュエリー, bit2 = 可視判定と材質ではタイツ / 照明では全光源を毎回評価, bit3 = 着脱中の靴の変形, bit4 = 長いブーツの筒, bit5 = 服と腰かけ
   */
  private async variant(name: Heavy, bits: number) {
    const key = name + bits;
    if (this.variants.has(key)) return;
    this.variants.set(key, null);
    const flags = `const HAS_SHOE = ${!!(bits & 1)}; const HAS_JEWEL = ${!!(bits & 2)}; const HAS_TEX = ${!!(bits & 4)}; const FAST = ${name.endsWith('direct') && !(bits & 4)}; const SHOE_OPEN = ${!!(bits & 8)}; const HAS_BOOT = ${!!(bits & 16)}; const HAS_SEAT = ${!!(bits & 32)};\n`;
    this.variants.set(key, await this.lib.compute(key, [flags, ...this.sources[name]], ['main']));
  }
  /** この設定の着脱に使うシェーダーを用意して待つ(撮影・検証用) */
  async warm(s: State) { if (this.plain) return; const b = this.feature(s); for (const n of ['visible', 'gbuffer', 'direct', 'indirect'] as const) for (const o of b & 1 ? [0, 8] : [0]) for (const l of n.endsWith('direct') ? [b & 51, (b & 51) | 4] : [b & 55]) void this.variant(n, l | o); await this.idle(); }
  /** スカートの現れる度合い(0..1)。脚の切れ口が画面に入る間だけ着せる */
  private worn = -1; private want = false;
  get dressing() { return this.worn >= 0 && this.worn !== (this.want ? 1 : 0); }
  /** 切れ口の輪のどこかが画面の枠に入るか。境目で点滅しないよう、消す時は枠を少し広く取る */
  private cutSeen(s: State, m: number[]) {
    const e = this.want ? 1.02 : 0.99;
    return this.physics.cuts(s).some((ring, f) => { const [x0, z0, yaw, flip, k] = this.footFrame[f]! as number[], c = Math.cos(yaw!), n = Math.sin(yaw!);
      return ring.some(([a, y, b]) => { const u = a * flip! * k!, v = b * k!, X = x0! + u * c + v * n, Y = y * k!, Z = z0! - u * n + v * c, w = m[3]! * X + m[7]! * Y + m[11]! * Z + m[15]!;
        return w > 0.1 && Math.abs(m[0]! * X + m[4]! * Y + m[8]! * Z + m[12]!) < w * e && Math.abs(m[1]! * X + m[5]! * Y + m[9]! * Z + m[13]!) < w * e; }); });
  }
  private dress() { const x = Math.max(0, this.worn); return x * x * (3 - 2 * x); }
  private feature(s: State) {
    const open = s.shoe.some((x, i) => x.type !== 'none' && this.physics.don[i as 0 | 1] < 1);
    return (s.shoe.some((x) => x.type !== 'none') ? 1 : 0) | (s.anklet.some((x) => x.type !== 'none') || s.toeRing.some((x) => x.on) ? 2 : 0) | (s.textile.some((x) => x.type !== 'none') ? 4 : 0) | (open ? 8 : 0) | (s.shoe.some((x) => bootTop(x) > 0) ? 16 : 0) | (this.physics.seat.kind || this.worn > 0 || this.want ? 32 : 0);
  }
  /** 作成中の専用シェーダーが揃うまで待つ(計測用) */
  async idle() { while ([...this.variants.values()].includes(null)) await new Promise((r) => setTimeout(r, 20)); }
  /**
   * Safari(iPhone の全ブラウザーを含む)は、シェーダーを1つずつ準備し、その間は描画も止まる。途中で固まらないよう、
   * 全機能入りの版だけを起動時に用意し、後から専用の版を作らない。照明は静止画でも動作中と同じ版を積み上げる
   */
  readonly plain = navigator.vendor.startsWith('Apple') || new URLSearchParams(location.search).has('plain');
  private choose(name: Heavy, bits: number): Kernel {
    if (this.plain) return this.variants.get(name + (name.endsWith('direct') ? 59 : 63))!;
    const k = this.variants.get(name + bits);
    // 履いている間に着脱用も作っておき、脱ぎ始めに間に合わせる
    if (k && (bits & 1)) void this.variant(name, bits | 8);
    if (k) return k;
    void this.variant(name, bits);
    if (bits & 8) return this.choose(name, bits & 55);
    return this.variants.get(name + (name.endsWith('direct') ? (bits & 4) | 51 : 55))!;
  }

  /** onProgress は 0〜1。まとめて準備するブラウザーでは呼ばない */
  async init(onProgress?: (x: number) => void) {
    const adapter = await navigator.gpu?.requestAdapter({ powerPreference: 'high-performance' });
    if (!adapter) throw new Error('WEBGPU_UNAVAILABLE');
    this.adapterInfo = [adapter.info.vendor, adapter.info.architecture].filter(Boolean).join(' ');
    const tier1 = adapter.features.has('texture-formats-tier1');
    const want = ['timestamp-query', 'texture-formats-tier1'].filter((f) => adapter.features.has(f as GPUFeatureName)) as GPUFeatureName[];
    const lim = adapter.limits;
    if (lim.maxStorageTexturesPerShaderStage < 5 || lim.maxStorageBuffersPerShaderStage < 10) throw new Error('WEBGPU_LIMITS');
    this.device = await adapter.requestDevice({
      requiredFeatures: want,
      requiredLimits: { maxStorageBuffersPerShaderStage: Math.min(10, lim.maxStorageBuffersPerShaderStage), maxStorageTexturesPerShaderStage: Math.min(8, lim.maxStorageTexturesPerShaderStage), maxTextureDimension2D: lim.maxTextureDimension2D },
    });
    const d = this.device;
    d.addEventListener('uncapturederror', (e) => console.error('WebGPU: ' + (e as GPUUncapturedErrorEvent).error.message));
    const volFmt: GPUTextureFormat = tier1 ? 'rg16float' : 'rgba16float';
    const fmt = navigator.gpu.getPreferredCanvasFormat();
    this.ctx = this.canvas.getContext('webgpu')!;
    this.ctx.configure({ device: d, format: fmt, alphaMode: 'opaque' });
    this.timer = new GpuTimer(d);
    const consts = `const CNX = ${VOL.cnx}u; const CNY = ${VOL.cny}u; const CNZ = ${VOL.cnz}u; const VOX = ${VOL.vox};\n// ジュエリーのバッファ配置\nconst LVOX = vec3f(0.25, 0.42, 0.25); const LDIM = vec3u(${LEG.join('u, ')}u); const LEXT = vec3f(LDIM) * LVOX; const LEG0 = vec3f(-12.5, 12.5, -5.8);\nconst LCUT = 13.5; const LTOP = 71.5; const LAPHEM = 64.0; const LEGCLOTH = 0.03;\nconst JN = 64u; const JS = 72u; const JRING = 432u;\n`;
    const heavy = [common, consts, FrameLayout.wgsl, ShapeLayout.wgsl, LookLayout.wgsl, softSampleSrc, footSrc, shoeSampleSrc, shoeGeoSrc]; const head = ['const SHOE_OPEN = true;\n', ...heavy], worn = ['const SHOE_OPEN = false;\n', ...heavy];
    // 靴の木型は、履いて落ち着いた時点の姿勢から取る
    const lastHead = worn.map((x) => (x === footSrc ? x.replaceAll('pose[', 'poseShoe[') : x));
    // 準備にかかる時間の目安(秒)。進み具合の表示に使う
    const COST: [RegExp, number][] = [[/^bake\./, 1.5], [/^bakefine/, 4.2], [/^visible/, 5], [/^gbuffer/, 12], [/^direct/, 6.4], [/^indirect/, 7.8], [/^(sss|dof|shoebake)/, 3.6], [/^physics/, 2.8], [/^jewel/, 2.1], [/^legbake/, 1.5], [/^cloth/, 0.9], [/./, 0.3]]; let spent = 0;
    const step = (n: string) => { spent += COST.find(([r]) => r.test(n))![1]; onProgress?.(Math.min(spent / 74, 1)); };
    const lib = new ShaderLib(d, { VOLFMT: volFmt }, this.plain ? step : undefined);
    this.sources = {
      visible: [...heavy, spaceSrc, sceneSrc, nailSrc, shoeFieldSrc, bootSrc, propsSrc, seatSrc, jewelSampleSrc, cameraSrc, visibleSrc],
      gbuffer: [...heavy, spaceSrc, sceneSrc, clothSampleSrc, textileSrc, skinSrc, nailSrc, nailMatSrc, floorSrc, shoeMatSrc, shoeFieldSrc, bootSrc, propsSrc, seatSrc, jewelSampleSrc, cameraSrc, gbufferSrc],
      direct: [...heavy, spaceSrc, sceneSrc, skinSrc, floorSrc, shoeFieldSrc, bootSrc, propsSrc, seatSrc, jewelSampleSrc, gemSrc, lightSrc, directSrc],
      indirect: [...heavy, spaceSrc, sceneSrc, skinSrc, floorSrc, shoeFieldSrc, bootSrc, propsSrc, seatSrc, jewelSampleSrc, gemSrc, lightSrc, indirectSrc],
    };
    this.lib = lib; const o = this.plain ? 8 : 0;
    const [bakeOpen, bakefineOpen, bake, bakefine, finalize, , , , , , , temporal, atrous, sss, composite, bloom, dof, taau, shoebake, shoeblur, shoecoarse, shoerelax, post] = await Promise.all([
      lib.compute('bake', [...head, clothSampleSrc, shoeFieldSrc, bakeEvalSrc, bakeSrc], ['coarse', 'prep']),
      lib.compute('bakefine', [...head, clothSampleSrc, shoeFieldSrc, bakeEvalSrc, spaceSrc, bakeFineSrc], ['fine', 'fineFast']),
      this.plain ? null : lib.compute('bake', [...worn, clothSampleSrc, shoeFieldSrc, bakeEvalSrc, bakeSrc], ['coarse', 'prep']),
      this.plain ? null : lib.compute('bakefine', [...worn, clothSampleSrc, shoeFieldSrc, bakeEvalSrc, spaceSrc, bakeFineSrc], ['fine', 'fineFast']),
      lib.compute('finalize', [...head, poseSrc, spaceSrc, finalizeSrc], ['main']),
      this.variant('visible', 55 | o), this.variant('gbuffer', 55 | o), // 全機能入り。個別の構成ができるまでの代用にも使う
      this.plain ? null : this.variant('direct', 55), this.variant('direct', 51 | o), this.plain ? null : this.variant('indirect', 55), this.variant('indirect', 51 | o),
      lib.compute('temporal', [common, FrameLayout.wgsl, temporalSrc], ['main']),
      lib.compute('atrous', [common, FrameLayout.wgsl, atrousSrc], ['main']),
      lib.compute('sss', [common, FrameLayout.wgsl, sssSrc], ['main']),
      lib.compute('composite', [common, FrameLayout.wgsl, LookLayout.wgsl, compositeSrc], ['main']),
      lib.compute('bloom', [common, bloomSrc], ['main']),
      lib.compute('dof', [common, FrameLayout.wgsl, dofSrc], ['main']),
      lib.compute('taau', [common, FrameLayout.wgsl, taauSrc], ['main']),
      lib.compute('shoebake', [...lastHead, shoeSrc, shoeBakeSrc], ['main']),
      lib.compute('shoeblur', [...lastHead, shoeBlurSrc], ['main']),
      lib.compute('shoecoarse', [...lastHead, shoeFieldSrc, shoeCoarseSrc], ['main']),
      lib.compute('shoerelax', [...lastHead, shoeRelaxSrc], ['main']),
      lib.render('post', [common, FrameLayout.wgsl, LookLayout.wgsl, postSrc], fmt),
    ]);
    const legbake = await lib.compute('legbake', [common, consts, ShapeLayout.wgsl, softSampleSrc, footSrc, legBakeSrc], ['main']);
    this.k = { legbake, bakeOpen, bakefineOpen, bake: bake ?? bakeOpen, bakefine: bakefine ?? bakefineOpen, finalize, temporal, atrous, sss, composite, bloom, dof, taau, shoebake, shoeblur, shoecoarse, shoerelax };
    this.post = post;
    const mk = (size: number, usage: number) => d.createBuffer({ size, usage: usage | GPUBufferUsage.COPY_DST | GPUBufferUsage.COPY_SRC });
    const S = GPUBufferUsage.STORAGE, U = GPUBufferUsage.UNIFORM;
    this.buf = {
      frame: mk(FrameLayout.size, U), shape: mk(ShapeLayout.size, U), look: mk(LookLayout.size, U),
      tab: mk(TABLE_FLOATS * 4, S), pose: mk(POSE_FLOATS * 8, S), posePrev: mk(POSE_FLOATS * 8, S), poseCloth: mk(POSE_FLOATS * 8, S),
      bricks: mk(4 * 160000, S), args: mk(16, S), ind: mk(16, GPUBufferUsage.INDIRECT),
      skel: mk(SKEL_VEC4 * 16, S), bodies: mk(66 * 64, S), diag: mk(256, S),
      soft0: mk(SOFT_NODES * 16, S), soft1: mk(SOFT_NODES * 16, S), softV: mk(SOFT_NODES * 16, S), softT: mk(SOFT_NODES * 16, S), disp: mk(SOFT_NODES * 16, S),
      cloth0: mk(CLOTH_NODES * 16, S), cloth1: mk(CLOTH_NODES * 16, S), restC: mk(CLOTH_NODES * 16, S), cloth: mk(CLOTH_NODES * 16, S), clothK: mk(CLOTH_NODES * 32, S),
      poseShoe: mk(POSE_FLOATS * 8, S), shoeP: mk(SHOE_FLOATS * 8, S), shoePrev: mk(SHOE_FLOATS * 8, S), shoeV: mk(96, S), jewel: mk(442 * 16, S), jv: mk(390 * 16, S), jc: mk(390 * 16, S), rl0: mk(16, U), rl1: mk(16, U), rl2: mk(16, U), rl3: mk(16, U), sl0: mk(16, U), sl1: mk(16, U), sl2: mk(16, U), sl3: mk(16, U),
      ap0: mk(16, U), ap1: mk(16, U), ap2: mk(16, U), apS: mk(16, U), bp0: mk(16, U), bp1: mk(16, U),
    };
    [1, 2, 4].forEach((v, i) => d.queue.writeBuffer(this.buf[`ap${i}`]!, 0, new Float32Array([v, 2, 0, 0])));
    d.queue.writeBuffer(this.buf.apS!, 0, new Float32Array([1, 1, 0, 0]));
    const T = GPUTextureUsage;
    const v3 = (x: number, y: number, z: number, format: GPUTextureFormat = volFmt) => d.createTexture({ size: [x, y, z], dimension: '3d', format, usage: T.STORAGE_BINDING | T.TEXTURE_BINDING });
    this.vol = { coarse: v3(VOL.cnx * 2, VOL.cny, VOL.cnz), fine: v3(VOL.cnx * 8, VOL.cny * 4, VOL.cnz * 4) };
    this.view.coarseT = this.vol.coarse.createView(); this.view.fineT = this.vol.fine.createView();
    this.vol.shoe = v3(SHOE_DIM[0] * 2, SHOE_DIM[1], SHOE_DIM[2], 'rgba16float'); this.view.shoeT = this.vol.shoe.createView();
    this.vol.shoeC = v3(SHOE_DIM[0] / 2, SHOE_DIM[1] / 4, SHOE_DIM[2] / 4, 'rgba16float'); this.view.shoeC = this.vol.shoeC.createView();
    this.vol.leg = v3(LEG[0], LEG[1], LEG[2]); this.view.legT = this.vol.leg.createView();
    this.lin = d.createSampler({ magFilter: 'linear', minFilter: 'linear' });
    // 骨格の拘束を同時に解ける段に分け、定数としてシェーダーへ渡す(段分けは骨のつながりだけで決まり、寸法に依らない)
    const pairs = buildSkeleton(buildFootShape(defaultState().anatomy)).pairs;
    const table = (n: string, p: number[][]) => { const r = schedule(p); return `const ${n}COL = ${r.count}u;\nvar<private> ${n}C: array<u32, ${p.length}> = array<u32, ${p.length}>(${r.level.map((x) => x + 'u').join()});\n`; };
    const levels = table('J', pairs.joints) + table('T', pairs.cords) + table('C', pairs.contacts);
    this.physics = new Physics(d, {
      bones: await lib.compute('physics', [...head, motionSrc, levels, physicsSrc], ['main']),
      soft: await lib.compute('soft', [...head, motionSrc, poseSrc, softSrc], ['predict', 'solve', 'output']),
      cloth: await lib.compute('cloth', [...head, clothSampleSrc, motionSrc, poseSrc, clothSrc], ['init', 'initRest', 'carry', 'contact', 'solve', 'output']),
      shoe: await lib.compute('shoebody', [...head, motionSrc, poseSrc, shoeFieldSrc, shoeBodySrc], ['main']),
      jewel: await lib.compute('jewel', [...head, motionSrc, poseSrc, shoeFieldSrc, jewelSrc], ['contact', 'solve', 'ring']),
    }, this.buf, this.view, this.lin);
  }

  markDirty() { this.dirty = true; }
  /**
   * 変更があった設定だけを GPU へ送る。defer を付けると、体形だけが変わったときの靴の作り直しを、
   * つまみの動きが止まるまで待つ(作り直しは重く、動かすたびに行うと画面が止まる)
   */
  apply(s: State, defer = false) {
    const ak = JSON.stringify(s.anatomy), fk = JSON.stringify(s.anatomy, (k, v) => (LEG_ONLY.includes(k) ? undefined : v));
    let smooth = false;
    if (ak !== this.shapeKey) {
      const foot = fk !== this.footKey;
      this.lookAge = 0;   // 前の体型の輪郭の光を、履歴に残さない
      this.shapeKey = ak; this.footKey = fk;
      this.shape = buildFootShape(s.anatomy);
      const w = ShapeLayout.writer();
      w.set('tendon', [s.anatomy.tendon * relief(s.anatomy), malleolusShift(s.anatomy), s.anatomy.kneecap * relief(s.anatomy), 4.3 * (thighFlesh(s.anatomy, 48).front - 1)]);
      this.shape.toes.forEach((t, i) => { w.set('nail', [...t.nail, t.nailH[4]], i); w.set('nailH', t.nailH.slice(0, 4), i); w.set('toeRest', [t.rest[1], t.rest[2], t.rest[3], t.rest[0]], i); });
      w.set('leg', [s.anatomy.muscle * relief(s.anatomy), 0, 0, 0]);
      this.shape.legBox.forEach((b, i) => w.set('legBox', b, i));
      w.set('toeLen', this.shape.toes.slice(0, 4).map((t) => t.tip), 0); w.set('toeLen', [this.shape.toes[4]!.tip, 0, 0, 0], 1);
      this.device.queue.writeBuffer(this.buf.shape!, 0, w.data);
      this.device.queue.writeBuffer(this.buf.tab!, 0, this.shape.tables as Float32Array<ArrayBuffer>);
      const enc = this.device.createCommandEncoder(), lp = enc.beginComputePass({ label: 'legbake' });
      lp.setPipeline(this.k.legbake.pipes.main!); lp.setBindGroup(0, this.k.legbake.bind({ ...this.buf, legOut: this.view.legT! }));
      lp.dispatchWorkgroups(LEG[0] / 4, LEG[1] / 4, LEG[2] / 4); lp.end(); this.device.queue.submit([enc.finish()]);
      if (foot) {
        const sk = buildSkeleton(this.shape), old = this.bones;
        this.device.queue.writeBuffer(this.buf.skel!, 0, sk.data); this.bones = sk.rest;
        // 骨の位置がわずかに変わるだけなら、動きを止めずに形だけを入れ替える。離れた形へ移るときは立ち直す
        smooth = !!old && sk.rest.every((p, i) => Math.hypot(p[0] - old[i]![0], p[1] - old[i]![1], p[2] - old[i]![2]) < 0.12);
        const p = restPose(this.shape);
        for (const b of ['pose', 'posePrev']) for (const f of [0, 1]) {
          const at = f * POSE_FLOATS * 4;
          if (!smooth) this.device.queue.writeBuffer(this.buf[b]!, at, p);
          // 趾の付け根・太さと、関節の位置だけを書く。角度は物理が持っている
          else for (let i = 0; i < 5; i++) for (const o of [20 + i * 12, 28 + i * 12]) this.device.queue.writeBuffer(this.buf[b]!, at + o * 4, p, o, 4);
        }
        if (!smooth) { this.physics.reset(); for (const f of [0, 1]) this.device.queue.writeBuffer(this.buf.poseShoe!, f * POSE_FLOATS * 4, p); }
      }
      this.dirty = true;
    }
    const lk = JSON.stringify([s.skin, s.nails, s.nailShape, s.textile, s.shoe, s.anklet, s.toeRing, s.photo, s.stance]) + `${this.canvas.width}x${this.canvas.height}`;
    const sk = JSON.stringify([s.shoe.map(({ type, heel, heelWidth, width, size, toe, strap, ease }) => [type, heel, heelWidth, width, size, toe, strap, ease])]);
    const tk = s.textile.map((t) => t.type).join();
    if (tk !== this.textileKey) { this.textileKey = tk; this.physics.clothInit = true; this.dirty = true; }
    if (lk !== this.lookKey) {
      this.lookKey = lk;
      this.device.queue.writeBuffer(this.buf.look!, 0, packLook(s, this.canvas.width, this.canvas.height) as Float32Array<ArrayBuffer>);
      this.stillFrames = 0; this.lookAge = 0;
    }
    // 木型のベイクは設定(look)の書き込みを終えてから行う
    const jk = JSON.stringify([s.anklet.map((x) => [x.type, x.height, x.thickness, x.slack, x.count, x.charm]), s.toeRing]);
    if (jk !== this.jewelKey || fk !== this.jewelFoot) {
      const same = jk === this.jewelKey; this.jewelKey = jk; this.jewelFoot = fk; this.physics.jewelInit = true; this.dirty = true;
      if (!(same && smooth) || s.motion.paused) this.settle(s, 6);
    }
    if (sk !== this.shoeKey) { this.shoeKey = sk; this.lastFoot = fk; this.refitShoes(s); } else if (fk !== this.lastFoot) {
      if (fk !== this.waitFoot) { this.waitFoot = fk; this.waitFrom = performance.now(); }
      if (!defer || s.shoe.every((x) => x.type === 'none') || performance.now() - this.waitFrom > 250) { this.lastFoot = fk; if (s.shoe.some((x) => x.type !== 'none')) this.refitShoes(s); }
    }
  }
  /** 時刻を進めずに物理だけを落ち着かせる(一時停止中の設定変更にも形が追従する) */
  private settle(s: State, n: number) {
    const t = this.physics.time;
    for (let i = 0; i < n; i++) this.physics.run(s, 4);
    this.physics.time = t;
  }
  /** 靴の形が変わったら、足を中底の上で落ち着かせ、その姿勢を木型として写し取る */
  private refitShoes(s: State) {
    this.dirty = true; this.stillFrames = 0;
    if (s.shoe.every((x) => x.type === 'none')) { this.physics.run(s, 1); return; }
    const calm: State = { ...s, motion: { ...s.motion, mode: 'neutral', timeScale: 1, paused: false } };
    const don = this.physics.don; const t = this.physics.time;
    // 座っている間は、木型を取る前の骨の状態を残しておき、後で同じ姿勢へ戻す
    const seat = { ...this.physics.seat }, keep = seat.kind ? this.device.createBuffer({ size: this.buf.bodies!.size, usage: GPUBufferUsage.COPY_SRC | GPUBufferUsage.COPY_DST }) : null;
    if (keep) { const c = this.device.createCommandEncoder(); c.copyBufferToBuffer(this.buf.bodies!, 0, keep, 0, keep.size); this.device.queue.submit([c.finish()]); }
    this.physics.don = [1, 1]; this.physics.reset(); this.physics.fitting = true;
    for (let i = 0; i < 9; i++) this.physics.run(calm, 4);
    const enc = this.device.createCommandEncoder();
    enc.copyBufferToBuffer(this.buf.pose!, 0, this.buf.poseShoe!, 0, POSE_FLOATS * 8);
    // 平滑化前の距離場は、この場限りのテクスチャに置く
    const raw = this.device.createTexture({ dimension: '3d', size: [SHOE_DIM[0] * 2, SHOE_DIM[1], SHOE_DIM[2]], format: 'rgba16float', usage: GPUTextureUsage.STORAGE_BINDING | GPUTextureUsage.TEXTURE_BINDING });
    const rawV = raw.createView();
    for (const pass of ['shoebake', 'shoeblur'] as const) for (let i = 0; i < 4; i++) {
      this.device.queue.writeBuffer(this.buf[`sl${i}`]!, 0, new Uint32Array([i * SHOE_SLICES, 0, 0, 0]));
      const p = enc.beginComputePass({ label: pass });
      p.setPipeline(this.k[pass].pipes.main!);
      p.setBindGroup(0, this.k[pass].bind({ ...this.buf, sl: this.buf[`sl${i}`]!, rawT: rawV, lin: this.lin, shoeOut: pass === 'shoebake' ? rawV : this.view.shoeT! }));
      p.dispatchWorkgroups((SHOE_DIM[0] * 2) / 8, SHOE_DIM[1] / 8, SHOE_SLICES / 4); p.end();
    }
    const pc = enc.beginComputePass({ label: 'shoecoarse' });
    pc.setPipeline(this.k.shoecoarse.pipes.main!); pc.setBindGroup(0, this.k.shoecoarse.bind({ ...this.buf, shoeT: this.view.shoeT!, lin: this.lin, shoeOut: this.view.shoeC! }));
    pc.dispatchWorkgroups(SHOE_DIM[0] / 8, SHOE_DIM[1] / 16, SHOE_DIM[2] / 16); pc.end();
    // 粗い距離場を実距離以下に直す。離れた面から順に近くへ、2枚を交互に使って4回で行う
    const far = this.device.createTexture({ dimension: '3d', size: [SHOE_DIM[0] / 2, SHOE_DIM[1] / 4, SHOE_DIM[2] / 4], format: 'rgba16float', usage: GPUTextureUsage.STORAGE_BINDING | GPUTextureUsage.TEXTURE_BINDING });
    const farV = far.createView();
    [4, 4, 2, 1].forEach((stride, i) => {
      this.device.queue.writeBuffer(this.buf[`rl${i}`]!, 0, new Uint32Array([stride, 0, 0, 0]));
      const p = enc.beginComputePass({ label: 'shoerelax' });
      p.setPipeline(this.k.shoerelax.pipes.main!);
      p.setBindGroup(0, this.k.shoerelax.bind({ ...this.buf, sl: this.buf[`rl${i}`]!, farT: i % 2 ? farV : this.view.shoeC!, shoeOut: i % 2 ? this.view.shoeC! : farV }));
      p.dispatchWorkgroups(SHOE_DIM[0] / 8, SHOE_DIM[1] / 16, SHOE_DIM[2] / 16); p.end();
    });
    this.device.queue.submit([enc.finish()]); raw.destroy(); far.destroy();
    this.physics.fitting = false; this.physics.don = don; this.physics.time = t;
    if (keep) { const c = this.device.createCommandEncoder(); c.copyBufferToBuffer(keep, 0, this.buf.bodies!, 0, keep.size); this.device.queue.submit([c.finish()]); keep.destroy(); this.physics.seat = seat; this.settle(s, 1); return; }
    this.physics.run(calm, 1);
  }
  resize(w: number, h: number, scale = this.scale) {
    this.canvas.width = w; this.canvas.height = h; this.scale = scale;
    const rw = Math.max(16, Math.round(w * scale)), rh = Math.max(16, Math.round(h * scale));
    this.lookKey = '';
    if (rw === this.rw && rh === this.rh) return;
    this.cancel();
    this.rw = rw; this.rh = rh; this.stillFrames = 0; this.frameIndex = 0;
    for (const t of Object.values(this.tex)) t.destroy();
    const mk = (n: string, format: GPUTextureFormat, x: number, y: number) => {
      this.tex[n] = this.device.createTexture({ label: n, size: [x, y], format, usage: GPUTextureUsage.STORAGE_BINDING | GPUTextureUsage.TEXTURE_BINDING | GPUTextureUsage.COPY_SRC });
      this.view[n] = this.tex[n]!.createView();
    };
    for (const n in TEX) mk(n, TEX[n]!, rw, rh);
    // 積み上げ先は表示解像度。高密度画面では負荷を抑えるため約220万画素を上限にする。大きさが同じなら履歴を引き継ぐ
    const cap = Math.min(1, Math.sqrt(2.2e6 / (w * h))), hw = Math.max(rw, Math.round(w * cap)), hh = Math.max(rh, Math.round(h * cap));
    if (hw !== this.hw || hh !== this.hh) {
      this.hw = hw; this.hh = hh; this.histOk = false; this.prevVP = null;
      this.hi.forEach((t) => t.destroy());
      this.hi = [0, 1].map((i) => { const t = this.device.createTexture({ label: `hi${i}`, size: [hw, hh], format: 'rgba16float', usage: GPUTextureUsage.STORAGE_BINDING | GPUTextureUsage.TEXTURE_BINDING }); this.view[`hi${i}`] = t.createView(); return t; });
    }
    const bx = Math.max(2, rw >> 3), by = Math.max(2, rh >> 3);
    mk('b0', 'rgba16float', bx, by); mk('b1', 'rgba16float', bx, by);
    this.device.queue.writeBuffer(this.buf.bp0!, 0, new Float32Array([1 / bx, 0, 0.9, 0]));
    this.device.queue.writeBuffer(this.buf.bp1!, 0, new Float32Array([0, 1 / by, 0.9, 0]));
  }

  frame(s: State, opt: FrameOptions = {}): boolean {
    this.cancel();
    return this.draw(s, opt, false).next().value as boolean;
  }
  /**
   * 静止画の1枚を分けて GPU へ渡す。前の分が終わってから次を渡すので、途中で動き出しても待ちは1つ分で済む。
   * cancel() や別の描画で中断でき、中断した1枚は画面に出ない
   */
  frameInParts(s: State, opt: FrameOptions, done: (drew: boolean) => void) {
    const g = this.part = this.draw(s, opt, true);
    const step = () => {
      if (this.part !== g) return;
      const r = g.next();
      if (r.done) { this.part = null; done(r.value); } else void this.device.queue.onSubmittedWorkDone().then(step);
    };
    step();
  }
  private part: Generator<void, boolean> | null = null;
  private strips = { direct: 3, indirect: 3 };
  get drawing() { return this.part !== null; }
  cancel() { this.part = null; }
  private *draw(s: State, opt: FrameOptions, split: boolean): Generator<void, boolean> {
    const d = this.device, w = this.rw, h = this.rh;
    const cam = this.camera;
    cam.aspect = this.canvas.width / this.canvas.height; cam.updateProjectionMatrix();
    cam.lookAt(this.target); cam.updateMatrixWorld();
    const vp = cam.projectionMatrix.clone().multiply(cam.matrixWorldInverse);
    const ck = vp.elements.map((v) => v.toFixed(6)).join();
    const camMoved = ck !== this.camKey;
    // 動いている間はなめらかに着せ替え、静止画では着せ終えた姿にそろえる
    const placed = this.footFrame.length > 0; this.want = placed && this.cutSeen(s, vp.elements); const goal = this.want ? 1 : 0, was = this.worn;
    this.worn = !placed ? -1 : was < 0 || !(opt.moving || opt.steps) ? goal : was + Math.max(-1 / 16, Math.min(1 / 16, goal - was));
    if (camMoved || this.worn !== was || opt.moving || opt.steps || this.dirty) { this.stillFrames = 0; this.camKey = ck; }
    const converge = this.stillFrames > 28;
    if (!converge) this.accum = 0;
    else if (this.accum >= (opt.maxAccum ?? 600)) return false;
    const i = this.frameIndex;
    const cur = i & 1, prv = 1 - cur;
    const f = FrameLayout.writer();
    f.set('viewProj', vp.elements); f.set('invViewProj', vp.clone().invert().elements);
    f.set('prevViewProj', this.prevVP ?? vp.elements);
    const e = cam.matrixWorld.elements;
    const tanH = Math.tan((cam.fov * Math.PI) / 360);
    f.set('camPos', [...cam.position.toArray(), (2 * tanH) / h]);
    f.set('camR', [e[0]!, e[1]!, e[2]!, this.histOk ? 1 : 0]); f.set('camU', [e[4]!, e[5]!, e[6]!, 0]); f.set('camF', [-e[8]!, -e[9]!, -e[10]!, 0]);
    f.set('res', [w, h, 1 / w, 1 / h]);
    const n = converge ? this.accum + 1 : (i % (this.hw > w * 1.1 ? 32 : 16)) + 1;
    // 歩行中は足と床を進行方向と逆へ送り、照明とカメラを足に留める
    const travel = this.physics.travel * this.shape.scale, dz = travel - this.travel; this.travel = travel;
    f.set('jitter', [halton(n, 2) - 0.5, halton(n, 3) - 0.5, opt.steps ? 1 : 0, travel]);
    f.set('misc', [i + this.seedBump, performance.now() / 1000, this.accum, converge ? 1 : opt.steps ? 10 : this.lookAge < 12 ? 4 : 48]);
    // 画面中央の深度に合わせるオートフォーカス(手動値があれば優先)
    const focus = s.photo.focus > 0 ? s.photo.focus : this.autoFocus || cam.position.distanceTo(this.target);
    const lens = s.photo.fstop >= 21 ? 0 : Math.min(6.5, 2.4 / (2 * tanH)) / (2 * s.photo.fstop) * Math.min(1, focus / 45);
    f.set('lens', [lens, focus, converge ? 1 : 0, dz]);
    const st = { ...s.stance, gap: s.stance.gap + legRoom(s.anatomy) }, sc = this.shape.scale;
    // 歩くときは足先を進行方向へ揃える。切り替えで向きが飛ばないよう、少しずつ寄せる
    this.toeOut += ((s.motion.mode === 'walk' ? 0 : this.physics.seat.kind ? 0.2 : 1) - this.toeOut) * (opt.steps || opt.moving ? 1 - Math.exp(-(opt.steps ?? 0) / (this.physics.seat.kind ? 26 : 14)) : 1);
    const yaw = (st.yaw * Math.PI * this.toeOut) / 180;

    f.set('foot', [-st.gap / 2, st.stagger, -yaw, 1], 0); f.set('foot', [st.gap / 2, -st.stagger, yaw, -1], 1);
    this.footFrame = [[-st.gap / 2, st.stagger, -yaw, 1, sc], [st.gap / 2, -st.stagger, yaw, -1, sc * (1 + s.anatomy.asymmetry * 0.02)]];
    f.set('footS', [sc, 0, 0, 0], 0);
    const P = this.physics.stool(), stool = P.z * sc; f.set('strip', [0, stool, P.on ? 1 : 0, this.dress()]); f.set('footS', [sc * (1 + s.anatomy.asymmetry * 0.02), 0, 0, stool - this.stoolZ], 1); this.stoolZ = stool;
    d.queue.writeBuffer(this.buf.frame!, 0, f.data);

    let enc = d.createCommandEncoder();
    this.timer.begin();
    // 履歴や番号を書き換えるのは最後の区切りより後だけにして、どこで中断しても次の描画に影響を残さない
    const cut = () => { d.queue.submit([enc.finish()]); this.timer.cut(); enc = d.createCommandEncoder(); };
    enc.copyBufferToBuffer(this.buf.pose!, 0, this.buf.posePrev!, 0, POSE_FLOATS * 8);
    enc.copyBufferToBuffer(this.buf.shoeP!, 0, this.buf.shoePrev!, 0, SHOE_FLOATS * 8);
    if (opt.steps) { this.physics.encode(enc, s, opt.steps, this.timer); this.dirty = true; }
    const V = this.view, B = this.buf;
    const run = (label: string, k: Kernel, entry: string, res: Record<string, Resource>, x: number, y = 1, z = 1) => {
      const p = enc.beginComputePass({ label, ...this.timer.stamp(label) });
      p.setPipeline(k.pipes[entry]!); p.setBindGroup(0, k.bind(res)); p.dispatchWorkgroups(x, y, z); p.end();
    };
    const gx = Math.ceil(w / 8), gy = Math.ceil(h / 8);
    const vols = { coarseT: V.coarseT!, fineT: V.fineT!, shoeT: V.shoeT!, shoeC: V.shoeC!, legT: V.legT!, lin: this.lin };
    // 動作中に粗く更新した距離場は、止まった最初のフレームで描き直す
    if (this.coarseShape && !opt.steps && !opt.moving) { this.coarseShape = false; this.dirty = true; }
    // 見えないブロックは粗いままなので、形が止まっていても視点が動けば更新し直す
    if (this.coarseShape && camMoved) this.dirty = true;
    if (this.dirty) {
      const open = this.feature(s) & 8, bake = open ? this.k.bakeOpen : this.k.bake, fine = open ? this.k.bakefineOpen : this.k.bakefine;
      run('finalize', this.k.finalize, 'main', B, 2);
      d.queue.writeBuffer(B.args!, 0, new Uint32Array([0, 1, 1, 0]));
      const r = { ...B, shoeT: V.shoeT!, lin: this.lin, coarseOut: V.coarseT! };
      run('bake.coarse', bake, 'coarse', r, VOL.cnx / 2, VOL.cny / 4, VOL.cnz / 4);
      run('bake.prep', bake, 'prep', r, 1);
      enc.copyBufferToBuffer(B.args!, 0, B.ind!, 0, 16);
      const p = enc.beginComputePass({ label: 'bake.fine', ...this.timer.stamp('bake.fine') });
      p.setPipeline(fine.pipes[opt.steps || opt.moving ? 'fineFast' : 'fine']!); this.coarseShape = !!(opt.steps || opt.moving); p.setBindGroup(0, fine.bind({ ...B, shoeT: V.shoeT!, lin: this.lin, coarseT: V.coarseT!, fineOut: V.fineT! })); p.dispatchWorkgroupsIndirect(B.ind!, 0); p.end();
      this.dirty = false;
    }
    const gA = V[`gA${cur}`]!, gN = V[`gN${cur}`]!, gAp = V[`gA${prv}`]!, gNp = V[`gN${prv}`]!;
    const G = { gA, gN, gC: V.gC!, gM: V.gM!, gK: V.gK! };
    const vb = this.feature(s), feat = vb & 59;
    run('visible', this.choose('visible', vb), 'main', { ...B, ...vols, visOut: V.vis! }, gx, gy);
    const lit = feat | (opt.moving || opt.steps ? 0 : 4);
    run('gbuffer', this.choose('gbuffer', vb), 'main', { ...B, ...vols, ...G, visT: V.vis! }, gx, gy);
    if (split) { cut(); yield; }
    const histD = V[converge ? 'hD0' : `hD${prv}`]!;
    // 照明は重いので、静止画では横の帯に分け、1つにかかる時間が長ければ次の1枚から細かくする
    const strips = split ? this.strips : { direct: 1, indirect: 1 };
    const lights = function* (name: 'direct' | 'indirect', k: Kernel, res: Record<string, Resource>) {
      const n = strips[name], rows = Math.ceil(gy / n); let longest = 0;
      for (let y = 0; y < gy; y += rows) {
        if (split) d.queue.writeBuffer(B.frame!, FrameLayout.offsets.strip * 4, new Float32Array([y * 8]));
        run(name, k, 'main', res, gx, Math.min(rows, gy - y));
        if (split) { cut(); const t = performance.now(); yield; longest = Math.max(longest, performance.now() - t); }
      }
      if (split) strips[name] = Math.min(6, Math.max(1, Math.ceil((n * longest) / 28)));
    };
    yield* lights('direct', this.choose('direct', lit), { ...B, ...vols, ...G, histD, diffOut: V.dirD!, specOut: V.dirS! });
    yield* lights('indirect', this.choose('indirect', lit), { ...B, ...vols, ...G, histD, dirD: V.dirD!, dirS: V.dirS!, diffOut: V.rawD!, specOut: V.rawS! });
    let D = V.rawD!, S = V.rawS!;
    if (!converge) {
      run('temporal', this.k.temporal, 'main', { ...B, ...G, gAp, gNp, curD: D, curS: S, hisD: V[`hD${prv}`]!, hisS: V[`hS${prv}`]!, outD: V[`hD${cur}`]!, outS: V[`hS${cur}`]! }, gx, gy);
      D = V[`hD${cur}`]!; S = V[`hS${cur}`]!;
      for (let j = 0; j < 3; j++) {
        const o = j & 1;
        run('atrous', this.k.atrous, 'main', { ...B, ap: opt.steps && !j ? B.apS! : B[`ap${j}`]!, ...G, inD: D, inS: S, outD: V[`fD${o}`]!, outS: V[`fS${o}`]! }, gx, gy);
        D = V[`fD${o}`]!; S = V[`fS${o}`]!;
      }
    }
    run('sss', this.k.sss, 'main', { ...B, ...G, inD: D, outD: V.sD! }, gx, gy);
    const a = this.accum & 1;
    run('composite', this.k.composite, 'main', { ...B, ...G, dT: V.sD!, sT: S, outC: V.cur!, outM: V.mv!, accIn: V[`acc${a}`]!, accOut: V[`acc${1 - a}`]! }, gx, gy);
    if (!converge) {
      let src = V.cur!;
      if (lens > 0) { run('dof', this.k.dof, 'main', { ...B, srcT: src, gA, outC: V.dof! }, gx, gy); src = V.dof!; }
      const from = V[`hi${this.hc}`]!; this.hc = 1 - this.hc;
      run('taau', this.k.taau, 'main', { ...B, srcT: src, mvT: V.mv!, hist: from, lin: this.lin, outC: V[`hi${this.hc}`]! }, Math.ceil(this.hw / 8), Math.ceil(this.hh / 8));
      this.histOk = true;
    }
    const last = V[`hi${this.hc}`]!;
    const bx = Math.ceil((w >> 3) / 8), by = Math.ceil((h >> 3) / 8);
    run('bloom', this.k.bloom, 'main', { bp: B.bp0!, srcT: last, lin: this.lin, outB: V.b0! }, bx, by);
    run('bloom', this.k.bloom, 'main', { bp: B.bp1!, srcT: V.b0!, lin: this.lin, outB: V.b1! }, bx, by);
    const r = enc.beginRenderPass({ colorAttachments: [{ view: this.ctx.getCurrentTexture().createView(), loadOp: 'clear', storeOp: 'store' }], ...this.timer.stamp('post') });
    r.setPipeline(this.post.pipeline);
    r.setBindGroup(0, this.post.kernel.bind({ ...B, srcT: last, accT: V[`acc${1 - a}`]!, bloomT: V.b1!, lin: this.lin })); r.draw(3); r.end();
    this.timer.resolve(enc);
    const af = converge ? () => {} : this.readFocus(enc, this.tex[`gA${cur}`]!);
    d.queue.submit([enc.finish()]);
    af();
    this.timer.read(); this.physics.read();
    this.prevVP = new Float32Array(vp.elements);
    if (converge) this.accum++; else this.frameIndex++;
    if (converge) this.seedBump++;
    this.stillFrames++; this.lookAge++;
    return true;
  }
  private seedBump = 0;
  /** 表示解像度の履歴。hc = 最後に書いた面 */
  private hi: GPUTexture[] = [];
  private hw = 0; private hh = 0; private hc = 0; private histOk = false;
  /** 直近に読み戻した画面中央の距離(cm) */
  autoFocus = 0;
  private afBuf: GPUBuffer | null = null;
  private afBusy = false;
  /** 画面上の点にある足の表面を調べる。x, y は 0〜1 */
  async pick(x: number, y: number): Promise<{ foot: number; local: [number, number, number]; dist: number } | null> {
    const px = Math.min(this.rw - 1, Math.max(0, Math.floor(x * this.rw))), py = Math.min(this.rh - 1, Math.max(0, Math.floor(y * this.rh)));
    const b = this.device.createBuffer({ size: 256, usage: GPUBufferUsage.MAP_READ | GPUBufferUsage.COPY_DST });
    const e = this.device.createCommandEncoder();
    e.copyTextureToBuffer({ texture: this.tex[`gA${1 - (this.frameIndex & 1)}`]!, origin: [px, py] }, { buffer: b, bytesPerRow: 256 }, [1, 1]);
    this.device.queue.submit([e.finish()]);
    await b.mapAsync(GPUMapMode.READ);
    const [t, id, f] = new Float32Array(b.getMappedRange()); b.destroy();
    if (!id || id < 2) return null;
    const cam = this.camera;
    const p = new Vector3(x * 2 - 1, 1 - y * 2, 0.5).unproject(cam).sub(cam.position).normalize().multiplyScalar(t!).add(cam.position);
    return { foot: f!, dist: t!, local: this.toFoot(f!, p, true) };
  }
  /** ワールド座標(または方向)を足ローカルへ移す。シェーダーの toFoot と同じ式 */
  toFoot(f: number, p: Vector3, point: boolean): [number, number, number] {
    const [fx, fz, yaw, mir, sc] = this.footFrame[f]!;
    const c = Math.cos(yaw!), s = Math.sin(yaw!), x = point ? p.x - fx! : p.x, z = point ? p.z - fz! : p.z, k = point ? sc! : 1;
    return [((x * c - z * s) * mir!) / k, p.y / k, (x * s + z * c) / k];
  }
  private footFrame: number[][] = [];
  private readFocus(enc: GPUCommandEncoder, tex: GPUTexture) {
    if (this.afBusy) return () => {};
    const b = this.afBuf ??= this.device.createBuffer({ size: 256, usage: GPUBufferUsage.MAP_READ | GPUBufferUsage.COPY_DST });
    enc.copyTextureToBuffer({ texture: tex, origin: [this.rw >> 1, this.rh >> 1] }, { buffer: b, bytesPerRow: 256 }, [1, 1]);
    this.afBusy = true;
    return () => {
      b.mapAsync(GPUMapMode.READ).then(() => {
        const z = new Float32Array(b.getMappedRange())[0]!;
        b.unmap(); this.afBusy = false;
        // 収束中にピントを動かすと積分が濁るため、静止画へ入る前だけ更新する
        if (z > 1 && z < 400 && this.accum === 0) this.autoFocus = Math.abs(z / (this.autoFocus || 1) - 1) < 0.15 ? this.autoFocus * 0.6 + z * 0.4 : z;
      }).catch(() => { this.afBusy = false; });
    };
  }
}
