import { legRoom } from '../anatomy/body.ts';
import { StructLayout } from './layout.ts';
import type { Kernel } from './kernel.ts';
import type { GpuTimer } from './timer.ts';
import { shoeMisfit } from '../core/fit.ts';
import { bootTop, shoeGeometry } from '../core/look.ts';
import { MOTION, type State } from '../core/state.ts';

export const MotionLayout = new StructLayout('Motion', {
  mode: 'f32', time: 'f32', amount: 'f32', gait: 'f32', dt: 'f32', substeps: 'f32', gravity: 'f32', load: 'f32',
  muscle: 'f32', damping: 'f32', friction: 'f32', tissue: 'f32',
  man: 'vec4f', man2: 'vec4f', grab: 'vec4f', grabF: 'vec4f', shoe: ['vec4f', 2],
});
const MAX_STEPS = 4;
export const DT = 1 / 60;
export const SOFT_NODES = 1284 * 2;
const SOFT_ITER = 8;
export const CLOTH_NODES = 78 * 40 * 2;
const CLOTH_ITER = 8;

export interface FootDiag { jointError: number; penetration: number; speed: number; loadKg: number; achilles: number; tibialis: number; fascia: number; motorError: number; pressure: number[]; tibiaY: number; calcaneusY: number; ankle: number; shoeError: number; shoeState: number; shoeViolation: number }

/** 固定時間刻みの GPU 物理。CPU は目標の種類と時刻だけを渡し、骨の状態には触れない。 */
/** 靴の着脱に掛ける時間(秒) */
export const DON_TIME = 3.4;
/** 長いブーツは、装着率がここへ下がるまでの間に筒を足首まで下ろし、それから足を抜く */
const SHAFT_DOWN = 0.9;
/** 歩行の周期(秒)・1周期で進む距離(cm)・歩き始めに掛ける時間(秒)。周期と距離は physics.wgsl と同じ値 */
const GAIT = { period: 1.25, stride: 80, ramp: 1.5 };
export class Physics {
  /** 動作の位相(秒)。速さを掛けて積み上げるので、途中で速さを変えても姿勢が飛ばない */
  time = 0;
  /** 歩き始めてからの度合い 0〜1 と、床の速さ・進んだ距離(足の座標, cm) */
  gait = 0;
  private belt = 0;
  private travelled = 0;
  private mode = '';
  /** モデル立ちの度合い。着脱の前に 0 へ戻して両足をそろえる */
  private pose = 1;
  /** 靴の装着率 (右, 左)。1 = 装着、0 = 脱いだ状態 */
  don: [number, number] = [1, 1];
  /** 木型を取るための静定中 */
  fitting = false;
  /** サイズ不適合で履けなかった靴 */
  misfit: [boolean, boolean] = [false, false];
  donTarget: [number, number] = [1, 1];
  grab: { foot: number; p: [number, number, number]; f: [number, number, number] } | null = null;
  /** 直近に読み戻した診断値 */
  diag: FootDiag[] = [];
  private resetPending = true;
  /** 布の再装着が必要(種類の変更・リセット時) */
  clothInit = true;
  /** ジュエリーの再装着が必要 */
  jewelInit = true;
  private uni: GPUBuffer[];
  private pool: GPUBuffer[] = [];
  private pending: GPUBuffer | null = null;
  constructor(private device: GPUDevice, private k: { bones: Kernel; soft: Kernel; cloth: Kernel; shoe: Kernel; jewel: Kernel }, private buf: Record<string, GPUBuffer>, private view: Record<string, GPUTextureView>, private lin: GPUSampler) {
    this.uni = Array.from({ length: MAX_STEPS }, () => device.createBuffer({ size: MotionLayout.size, usage: GPUBufferUsage.UNIFORM | GPUBufferUsage.COPY_DST }));
  }
  /** 歩行で進んだ距離(cm)。描画側はこの分だけ床を後ろへ送る */
  get travel() { return this.travelled; }
  reset() { this.resetPending = true; this.clothInit = true; this.jewelInit = true; this.gait = 0; this.belt = 0; }

  private get smoothGait() { return this.gait * this.gait * (3 - 2 * this.gait); }
  /** 位相と、歩行で流れる床を進める */
  private advance(s: State, dt: number) {
    const m = s.motion, walk = m.mode === 'walk';
    if (m.mode !== this.mode) { this.mode = m.mode; this.time = 0; if (walk) this.gait = 0; }
    this.gait = walk ? Math.min(1, this.gait + dt / GAIT.ramp) : Math.max(0, this.gait - dt / 0.7);
    const g = this.smoothGait, rate = m.speed * (walk ? 0.6 + 0.4 * g : 1);
    this.time += dt * rate;
    // 立ち止まるときは、足のつなぎに合わせて床もなめらかに止める
    this.belt = walk ? (GAIT.stride * (0.45 + 0.55 * m.amount) * g * rate) / GAIT.period : this.belt * Math.exp(-dt / 0.12);
    if (this.belt < 0.01) this.belt = 0;
    this.travelled += this.belt * dt;
  }

  encode(enc: GPUCommandEncoder, s: State, steps: number, timer?: GpuTimer) {
    const p = s.physics, m = s.motion;
    // 前の靴の位置が、初期化直後の接地計算へ混ざらないようにする
    if (this.resetPending) this.device.queue.writeBuffer(this.buf.shoeP!, 0, Float32Array.from({ length: 56 }, (_, i) => (i % 28 === 3 ? 1 : 0)));
    for (let k = 0; k < Math.min(steps, MAX_STEPS); k++) {
      const dt = DT * m.timeScale; if (!this.fitting) this.advance(s, dt);
      // モデル立ちの足は前後にずれているので、着脱はそろえて立ってから始める
      const apart = s.shoe.some((x, i) => x.type !== 'none' && (this.don[i as 0 | 1] < 1 || this.donTarget[i as 0 | 1] < 1));
      if (!this.fitting) this.pose = Math.min(1, Math.max(0, this.pose + (apart ? -dt / 0.7 : dt / 1.1)));
      const w = MotionLayout.writer();
      const put = (key: Parameters<typeof w.set>[0], v: number | number[], i = 0) => w.set(key, v, i);
      put('mode', MOTION.indexOf(m.mode)); put('time', this.time); put('amount', m.mode === 'stand' ? this.pose * this.pose * (3 - 2 * this.pose) : m.amount); put('gait', this.smoothGait);
      put('dt', dt); put('substeps', p.substeps + 4); put('gravity', p.gravity); put('load', p.load);
      put('muscle', p.muscle); put('damping', p.damping); put('friction', p.friction); put('tissue', p.tissue);
      put('man', [m.ankle, m.toeFlex, m.toeSpread, m.heel]); put('man2', [m.shift, this.resetPending ? 1 : 0, this.fitting ? 1 : 0, this.fitting ? 0 : this.belt]);
      put('grab', this.grab ? [...this.grab.p, this.grab.foot] : [0, 0, 0, -1]);
      put('grabF', [...(this.grab?.f ?? [0, 0, 0]), (s.stance.gap + legRoom(s.anatomy)) / 2]); // w = 両足の中心線までの距離
      s.shoe.forEach((x, f) => {
        const g = shoeGeometry(x);
        // 着脱は約3.4秒かけて進める。実際の靴の動きは接触計算が決める
        const i = f as 0 | 1;
        // 合わない靴は途中まで入って止まり、足を抜く動きへ戻る
        if (!this.fitting) {
          const bad = shoeMisfit(x) !== null;
          if (bad && this.don[i] >= 0.8) { this.don[i] = 0.8; this.donTarget[i] = 0; this.misfit[i] = true; }
          else if (!bad && this.misfit[i]) { this.misfit[i] = false; this.donTarget[i] = 1; }
        }
        const d = m.mode === 'stand' && this.pose > 0 && this.don[i] === 1 ? 0 : this.donTarget[i] - this.don[i];
        this.don[f as 0 | 1] += Math.sign(d) * Math.min(Math.abs(d), ((DT * m.timeScale) / DON_TIME) * (bootTop(x) && this.don[i] > SHAFT_DOWN ? 0.16 : 1));
        // 最後の値: 0 = 裸足, 1 = 趾が自由な靴, 2 = 甲革や鼻緒が趾の付け根を押さえる靴
        put('shoe', [g.heel, g.platform, this.don[f as 0 | 1], x.type === 'none' ? 0 : x.type === 'heelSandal' ? 1 : 2], f);
      });
      this.resetPending = false;
      this.device.queue.writeBuffer(this.uni[k]!, 0, w.data);
      const mo = this.uni[k]!;
      // 対象ごとにパスを分け、内訳を計測できるようにする
      let pass!: GPUComputePassEncoder;
      const part = (name: string) => { pass?.end(); pass = enc.beginComputePass({ label: name, ...(timer?.stamp(name) ?? {}) }); };
      // 布を運ぶために、このステップで動かす前の姿勢を残す。1フレームに複数ステップ進んでも移動を重ねて足さない
      if (s.textile.some((t) => t.type !== 'none')) enc.copyBufferToBuffer(this.buf.pose!, 0, this.buf.poseCloth!, 0, this.buf.pose!.size);
      part('physics.bones');
      pass.setPipeline(this.k.bones.pipes.main!);
      pass.setBindGroup(0, this.k.bones.bind({ ...this.buf, mo }));
      pass.dispatchWorkgroups(2);
      pass.setPipeline(this.k.shoe.pipes.main!);
      pass.setBindGroup(0, this.k.shoe.bind({ ...this.buf, mo, shoeT: this.view.shoeT!, lin: this.lin }));
      pass.dispatchWorkgroups(2);
      part('physics.soft');
      // 軟組織: 予測 → ヤコビ反復(2面を交互に読む) → 変位の書き出し
      const B = this.buf, kk = this.k.soft, n = Math.ceil(SOFT_NODES / 64);
      const g = [0, 1].map((i) => kk.bind({ ...B, mo, srcP: B[`soft${i}`]!, dstP: B[`soft${1 - i}`]!, vel: B.softV!, tgt: B.softT! }));
      pass.setPipeline(kk.pipes.predict!); pass.setBindGroup(0, g[0]!); pass.dispatchWorkgroups(n);
      pass.setPipeline(kk.pipes.solve!);
      for (let i = 0; i < SOFT_ITER + 1; i++) { pass.setBindGroup(0, g[1 - (i & 1)]!); pass.dispatchWorkgroups(n); }
      pass.setPipeline(kk.pipes.output!); pass.setBindGroup(0, g[0]!); pass.dispatchWorkgroups(n);
      if (this.jewelInit) { this.jewelInit = false; this.device.queue.writeBuffer(this.buf.jewel!, 0, new Float32Array(442 * 4)); }
      if (s.anklet.some((x) => x.type !== 'none') || s.toeRing.some((x) => x.on)) {
        part('physics.jewel');
        const kj = this.k.jewel;
        pass.setBindGroup(0, kj.bind({ ...B, mo, shoeT: this.view.shoeT!, lin: this.lin }));
        pass.setPipeline(kj.pipes.contact!); pass.dispatchWorkgroups(6);
        pass.setPipeline(kj.pipes.solve!); pass.dispatchWorkgroups(6);
        pass.setPipeline(kj.pipes.ring!); pass.dispatchWorkgroups(2);
      }
      if (s.textile.some((t) => t.type !== 'none')) {
        part('physics.cloth');
        const kc = this.k.cloth, nc = Math.ceil(CLOTH_NODES / 64);
        const c = [0, 1].map((i) => kc.bind({ ...B, mo, srcC: B[`cloth${i}`]!, dstC: B[`cloth${1 - i}`]! }));
        const go = (e: string, i: number) => { pass.setPipeline(kc.pipes[e]!); pass.setBindGroup(0, c[i]!); pass.dispatchWorkgroups(nc); };
        // 奇数回の反復で面0→1→…と交互に読み、最後は必ず面0へ戻す
        if (this.clothInit) { go('init', 1); go('initRest', 0); this.clothInit = false; }
        go('carry', 0); go('contact', 1);
        for (let i = 0; i < CLOTH_ITER + 1; i++) go('solve', 1 - (i & 1));
        go('output', 0);
      }
      pass.end();
    }
    if (this.pool.length || !this.pending) {
      const b = this.pool.pop() ?? this.device.createBuffer({ size: 256, usage: GPUBufferUsage.MAP_READ | GPUBufferUsage.COPY_DST });
      enc.copyBufferToBuffer(this.buf.diag!, 0, b, 0, 256);
      this.pending = b;
    }
  }
  /** 描画を伴わずに進める(初期化・検証用) */
  run(s: State, steps: number) {
    const enc = this.device.createCommandEncoder();
    this.encode(enc, s, steps);
    this.device.queue.submit([enc.finish()]);
    this.read();
  }
  read() {
    const b = this.pending;
    if (!b) return;
    this.pending = null;
    b.mapAsync(GPUMapMode.READ).then(() => {
      this.diag = this.decode(new Float32Array(b.getMappedRange().slice(0)));
      b.unmap(); this.pool.push(b);
    }).catch(() => { /* デバイス破棄時 */ });
  }
  async diagnose(): Promise<FootDiag[]> {
    const b = this.device.createBuffer({ size: 256, usage: GPUBufferUsage.MAP_READ | GPUBufferUsage.COPY_DST });
    const e = this.device.createCommandEncoder();
    e.copyBufferToBuffer(this.buf.diag!, 0, b, 0, 256);
    this.device.queue.submit([e.finish()]);
    await b.mapAsync(GPUMapMode.READ);
    const r = this.decode(new Float32Array(b.getMappedRange().slice(0)));
    b.destroy();
    return r;
  }
  private decode(d: Float32Array): FootDiag[] {
    return [0, 1].map((f) => {
      const o = f * 32;
      return {
        jointError: d[o]!, penetration: d[o + 1]!, speed: d[o + 2]!, loadKg: d[o + 3]!,
        achilles: d[o + 4]!, tibialis: d[o + 5]!, fascia: d[o + 6]!, motorError: d[o + 7]!,
        pressure: Array.from(d.slice(o + 8, o + 21)), tibiaY: d[o + 21]!, calcaneusY: d[o + 22]!, ankle: d[o + 23]!,
        shoeError: d[o + 25]!, shoeState: d[o + 26]!, shoeViolation: d[o + 27]!,
      };
    });
  }
}
