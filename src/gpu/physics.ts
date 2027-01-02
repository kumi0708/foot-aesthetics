import { legRoom } from '../anatomy/body.ts';
import { StructLayout } from './layout.ts';
import type { Kernel } from './kernel.ts';
import type { GpuTimer } from './timer.ts';
import { shoeMisfit } from '../core/fit.ts';
import { bootTop, shoeGeometry } from '../core/look.ts';
import { BARE, cutRing, isSeat, seatPose, soleOf, type Sole, seatTime, type Seat } from '../core/sit.ts';
import { MOTION, type State } from '../core/state.ts';

export const MotionLayout = new StructLayout('Motion', {
  mode: 'f32', time: 'f32', amount: 'f32', gait: 'f32', dt: 'f32', substeps: 'f32', gravity: 'f32', load: 'f32',
  muscle: 'f32', damping: 'f32', friction: 'f32', tissue: 'f32',
  man: 'vec4f', man2: 'vec4f', grab: 'vec4f', grabF: 'vec4f', shoe: ['vec4f', 2], step: 'vec4f', seatA: ['vec4f', 2], seatB: ['vec4f', 2], seatC: 'vec4f', plant: 'vec4f',
});
const MAX_STEPS = 4;
export const DT = 1 / 60;
export const SOFT_NODES = 1284 * 2;
const SOFT_ITER = 8;
export const CLOTH_NODES = 78 * 40 * 2;
const CLOTH_ITER = 8;

export interface FootDiag { jointError: number; penetration: number; speed: number; loadKg: number; achilles: number; tibialis: number; fascia: number; motorError: number; pressure: number[]; tibiaY: number; calcaneusY: number; ankle: number; shoeError: number; shoeState: number; shoeViolation: number }

/** 固定時間刻みの GPU 物理。CPU は目標の種類と時刻だけを渡し、骨の状態には触れない。 */
/** 片足を靴から抜いて一歩引く(または踏み出して履く)のに掛ける時間(秒)。動き始めと着地はこれより遅くなる */
export const DON_TIME = 2.2;
/** 支える足へ体重を移す速さ。差が半分になる時間(秒) */
const SHIFT_HL = 0.12;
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
  /** 着脱の姿勢の度合い 0〜1 と、右足が受け持つ体重 0〜1 (値, 速さ) */
  private step = 0;
  private split = false;
  private soles(s: State) { return s.shoe.map((x, f) => { if (x.type === 'none' || this.don[f as 0 | 1] < 1) return BARE; const g = shoeGeometry(x); return soleOf(g.heel, g.platform); }) as [Sole, Sole]; }
  /** 両脚の太ももの切れ口。足の座標の [左右, 上, 前] */
  cuts(s: State) { const S = this.seat; if (!S.kind) return [cutRing(null), cutRing(null)]; const P = seatPose(S.kind, S.t, this.time, s.motion.amount, this.soles(s)); return P.legs.map((l) => cutRing(l, P.shift)); }
  /** 座る動作。t = 座り始めてからの秒(立つ時は戻る), shift = 画面の中央へ寄せた距離 */
  seat: { kind: Seat | null; t: number; shift: number } = { kind: null, t: 0, shift: 0 };
  private plant = [0, 0]; private lifted = [0, 0]; private hop = [0, 0]; private rise = [0, 0]; private reach = 0; private halting = false;   // 床に着いた足のずれ, 床を離れた時のずれ, 踏み直す高さの最大, 今の高さ, 今の歩幅
  private aim = 0.5;   // 体重の行き先。急に切り替えず、一定の速さまでで動かす
  private carry: [number, number] = [0.5, 0];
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
  reset() { this.resetPending = true; this.clothInit = true; this.jewelInit = true; this.gait = 0; this.belt = 0; this.plant = [0, 0]; this.lifted = [0, 0]; this.hop = [0, 0]; this.rise = [0, 0]; this.reach = 0; this.halting = false; this.step = 0; this.split = false; this.aim = 0.5; this.carry = [0.5, 0]; this.seat = { kind: null, t: 0, shift: 0 }; }

  /** 着脱の動きの最中か。体重が両足へ戻るまでを含む。片方だけ脱いだ姿で立ち止まっている間は含まない */
  busy(s: State) { return this.seating(s) || this.calm(s) || (this.step > 0 && !this.split); }
  /** 靴を脱いで後ろへ下がった距離(cm, 0〜33)。カメラが付いていくための目安 */
  retreat(s: State) {
    const of = (f: 0 | 1) => { const x = s.shoe[f].type === 'none' ? 0 : Math.min(1, Math.max(0, (0.6 - this.don[f]) / 0.6)); return 33 * x * x * (3 - 2 * x); };
    return of(0) * this.carry[0] + of(1) * (1 - this.carry[0]);
  }
  /** 座る、または立ち上がる途中か */
  seating(s: State) { const S = this.seat; return S.kind !== null ? S.kind !== s.motion.mode || S.t < seatTime(S.kind) : isSeat(s.motion.mode); }
  private needs(s: State, f: 0 | 1) { return s.shoe[f].type !== 'none' && Math.abs(this.donTarget[f] - this.don[f]) > 1e-6; }
  /** 着脱の段取り。支える足へ体重を移し終えてから、反対の足を1本ずつ動かす */
  private choreograph(s: State, dt: number) {
    const mid = (f: 0 | 1) => s.shoe[f].type !== 'none' && this.don[f] > 0 && this.don[f] < 1, both = mid(0) && mid(1);
    const cur = ([0, 1] as const).find((f) => mid(f)) ?? ([0, 1] as const).find((f) => this.needs(s, f));
    this.split = s.shoe.every((x) => x.type !== 'none') && this.don[0] !== this.don[1] && ['stand', 'neutral'].includes(s.motion.mode);
    this.step = Math.min(1, Math.max(0, this.step + (cur !== undefined || this.split ? (this.gait > 0 ? 0 : dt / 0.5) : -dt / 0.8)));
    let want = 0.5;
    if (cur !== undefined && !both) {
      // 着地する直前から、次に支える足へ体重を移し始める
      const other = (1 - cur) as 0 | 1, left = Math.abs(this.donTarget[cur] - this.don[cur]), free = (f: number) => (f ? 0.92 : 0.08);
      want = mid(cur) && left < 0.07 ? (this.needs(s, other) ? free(other) : 0.5) : free(cur);
    }
    this.aim += Math.max(-1.7 * dt, Math.min(1.7 * dt, want - this.aim));
    const y = 1.678 / SHIFT_HL, e = Math.exp(-y * dt), x = this.carry[0] - this.aim, j = this.carry[1] + x * y;
    this.carry = [this.aim + (x + j * dt) * e, (this.carry[1] - j * y * dt) * e];
    for (const f of [0, 1] as const) {
      if (!this.needs(s, f) || (f !== cur && !both)) continue;
      const on = this.don[f], d = this.donTarget[f] - on, start = on === 0 || on === 1;
      // モデル立ちの足をそろえ、体重を移し終えるまで待つ
      if (start && (this.seat.kind !== null || (this.posed(s) && this.pose > 0) || this.gait > 0 || Math.abs(this.plant[f]!) > 0.15 || Math.abs(this.carry[0] - want) > 0.12)) continue;
      const tall = bootTop(s.shoe[f]) > 0, shaft = tall && (on > SHAFT_DOWN || (on === SHAFT_DOWN && d > 0)), x = Math.min(on / (tall ? SHAFT_DOWN : 1), 1), ends = Math.min(1, 0.24 + 3.4 * x, 0.28 + 5 * (1 - x));   // 床に触れる側ほどゆっくり
      this.don[f] = on + Math.sign(d) * Math.min(Math.abs(d), (dt / DON_TIME) * (shaft ? 0.18 : ends));
    }
  }

  /** モデル立ちの姿勢を使う動作。pose で出入りをなめらかにする */
  private posed(s: State) { return s.motion.mode === 'stand' || s.motion.mode === 'weightShift'; }
  private get smoothGait() { return this.gait * this.gait * (3 - 2 * this.gait); }
  /** 着脱の間は選んだ動作を休み、静かに立つ */
  private calm(s: State) { return this.needs(s, 0) || this.needs(s, 1); }
  /** 位相と、歩行で流れる床を進める */
  private advance(s: State, dt: number) {
    const m = s.motion, rest = this.calm(s) || this.step > 0 || (this.seat.kind !== null && !isSeat(m.mode)), walk = m.mode === 'walk' && (!rest || this.gait > 0);
    if (m.mode !== this.mode) { this.mode = m.mode; this.time = 0; if (walk) this.gait = 0; }
    // 着脱の前は急に止まらず、歩幅を縮めながら数歩で立ち止まる
    this.gait = walk ? Math.min(1, Math.max(0, this.gait + ((rest ? -1 : 1) * dt) / (this.halting ? 2.6 : rest ? 1.2 : GAIT.ramp))) : Math.max(0, this.gait - dt / 0.7);
    // 着脱の姿勢から戻りきってから、動作をはじめから始める
    if (rest && this.gait === 0 && (!this.posed(s) || this.pose === 0)) this.time = 0;
    // 止まるのは両足が床に着いた時。ずれの残る足があれば、その足を踏み直すまで足踏みを続ける
    const phase = (f: number) => (this.time / GAIT.period + 0.5 * f + 0.28) % 1;
    const halt = walk && rest && this.gait < 0.12 && (this.halting || ([0, 1].every((f) => phase(f) > 0.05 && phase(f) < 0.58) && this.plant.every((x) => Math.abs(x) < 0.7))); this.halting = halt;
    if (walk && rest && !halt) this.gait = Math.max(this.gait, 0.12);
    const g = this.smoothGait, rate = m.speed * (walk ? (halt ? 0 : rest ? 1 : 0.6 + 0.4 * g) : 1);
    this.time += dt * rate;
    // 歩幅が変わっても、着いている足は床と一緒に動かす。ずれは足が浮いている間か、体重が抜けてから解消する
    const reach = walk ? GAIT.stride * (0.45 + 0.55 * m.amount) * g : 0;
    for (const f of [0, 1] as const) {
      const ph = phase(f), bear = f ? 1 - this.carry[0] : this.carry[0];
      if (!walk) this.plant[f] = this.plant[f]! * Math.exp(-dt / (this.step > 0 ? (bear < 0.3 ? 0.1 : 1e3) : 0.15));
      else if (ph < 0.62) { this.plant[f] = this.plant[f]! - (reach - this.reach) * (0.3 - ph); this.lifted[f] = this.plant[f]!; this.hop[f] = rest ? Math.min(1.6, 0.9 + 0.3 * Math.abs(this.plant[f]!)) : 0; this.rise[f] = 0; }
      else { const u = Math.min(1, (ph - 0.62) / 0.34); this.plant[f] = this.lifted[f]! * (1 - u * u * (3 - 2 * u)); this.rise[f] = this.hop[f]! * 16 * u * u * (1 - u) * (1 - u); }
    }
    if (!walk) this.rise = this.rise.map((x) => x * Math.exp(-dt / 0.1));
    this.reach = reach;
    // 立ち止まるときは、足のつなぎに合わせて床もなめらかに止める
    this.sit(s, dt);
    this.belt = walk ? (GAIT.stride * (0.45 + 0.55 * m.amount) * g * rate) / GAIT.period : this.belt * Math.exp(-dt / 0.12);
    if (this.belt < 0.01) this.belt = 0;
    this.travelled += this.belt * dt - this.slide;
  }

  private slide = 0;
  /** 腰かけ。座り始めに後ろから静かに寄せる。z は足の座標 */
  stool() { const S = this.seat, e = 1 - Math.min(1, S.t / 1.15); return { on: S.kind === 'sit', z: -33 + S.shift - 190 * e * e * e }; }
  /** 座る動作を進める。別の動作や靴の着脱を選ぶと、来た道を戻って立ち上がる */
  private sit(s: State, dt: number) {
    const m = s.motion, want = isSeat(m.mode) && !this.calm(s) && this.step === 0 && this.gait === 0 ? m.mode : null, S = this.seat;
    if (S.kind === null && want) { S.kind = want; S.t = 0; this.time = 0; }
    if (S.kind === null) { this.slide = 0; return; }
    if (S.kind === want) S.t = Math.min(seatTime(want), S.t + dt); else S.t = Math.max(0, S.t - dt * 1.05);
    const x = seatPose(S.kind, S.t).shift; this.slide = x - S.shift; S.shift = x;
    if (S.t === 0 && S.kind !== want) S.kind = null;
  }

  encode(enc: GPUCommandEncoder, s: State, steps: number, timer?: GpuTimer) {
    const p = s.physics, m = s.motion;
    // 前の靴の位置が、初期化直後の接地計算へ混ざらないようにする
    if (this.resetPending) this.device.queue.writeBuffer(this.buf.shoeP!, 0, Float32Array.from({ length: 80 }, (_, i) => (i % 40 === 3 ? 1 : 0)));
    for (let k = 0; k < Math.min(steps, MAX_STEPS); k++) {
      const dt = DT * m.timeScale; if (!this.fitting) this.advance(s, dt);
      // モデル立ちの足は前後にずれているので、着脱はそろえて立ってから始める
      const calm = !this.fitting && this.calm(s), apart = calm || this.step > 0;
      if (!this.fitting) this.pose = Math.min(1, Math.max(0, this.pose + (apart ? -dt / 0.7 : dt / 1.1)));
      const w = MotionLayout.writer();
      const put = (key: Parameters<typeof w.set>[0], v: number | number[], i = 0) => w.set(key, v, i);
      if (!this.fitting) this.choreograph(s, dt);
      const seat = this.fitting ? null : this.seat.kind;
      if (seat) {
        const soles = this.soles(s);
        const P = seatPose(seat, this.seat.t, this.time, m.amount, soles), e = Math.min(1, this.seat.t / 0.45);
        P.legs.forEach((l, f) => { put('seatA', [l[0]! + P.shift, l[1]! - soles[f]!.plat, l[2]! - soles[f]!.flat, l[3]!], f); put('seatB', [l[4]!, l[5]!, l[6]!, l[7]!], f); });
        put('seatC', [P.legs[0][8]!, P.legs[1][8]!, e * e * (3 - 2 * e), 1]);
      }
      const still = (calm || this.step > 0) && !this.posed(s) && !(m.mode === 'walk' && this.gait > 0), easePose = this.pose * this.pose * (3 - 2 * this.pose);
      put('mode', MOTION.indexOf(seat ?? (still || isSeat(m.mode) ? 'neutral' : m.mode))); put('time', this.time); put('amount', m.mode === 'stand' ? easePose : m.amount); put('gait', this.smoothGait);
      put('dt', dt); put('substeps', p.substeps + 4); put('gravity', p.gravity); put('load', p.load);
      put('muscle', p.muscle); put('damping', p.damping); put('friction', p.friction); put('tissue', p.tissue);
      put('man', [m.ankle, m.toeFlex, m.toeSpread, m.heel]); put('step', this.fitting ? [0, 0.5, 1, 0] : [this.step * this.step * (3 - 2 * this.step), this.carry[0], easePose, 0]); put('plant', this.fitting ? [0, 0, 0, 0] : [...this.plant, ...this.rise]); put('man2', [m.shift, this.resetPending ? 1 : 0, this.fitting ? 1 : 0, this.fitting ? 0 : this.belt - this.slide / dt]);
      put('grab', this.grab ? [...this.grab.p, this.grab.foot] : [0, 0, 0, -1]);
      put('grabF', [...(this.grab?.f ?? [0, 0, 0]), (s.stance.gap + legRoom(s.anatomy)) / 2]); // w = 両足の中心線までの距離
      s.shoe.forEach((x, f) => {
        const g = shoeGeometry(x);
        const i = f as 0 | 1;
        // 合わない靴は途中まで入って止まり、足を抜く動きへ戻る
        if (!this.fitting) {
          const bad = shoeMisfit(x) !== null;
          if (bad && this.don[i] >= 0.8) { this.don[i] = 0.8; this.donTarget[i] = 0; this.misfit[i] = true; }
          else if (!bad && this.misfit[i]) { this.misfit[i] = false; this.donTarget[i] = 1; }
        }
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
