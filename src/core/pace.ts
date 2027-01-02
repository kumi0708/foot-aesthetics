/** 物理の1歩の標準の長さ(秒) */
export const DT = 1 / 60;
const LEVELS = [0.36, 0.38, 0.4, 0.45, 0.5, 0.6, 0.72, 0.86, 1, 1.25, 1.5, 2];
/** 動作中の解像度の倍率を選ぶ。切り替わるたびに画がわずかに揺れるので、下げる時は必要な所まで一度で下げ、上げるのは余裕が続いた時だけにする。
 * 上げてすぐ下げ直した倍率へは、しばらく戻さない。ms = 1枚の GPU 時間, now = 秒 */
export class Scaler {
  private slow = 0; private fast = 0; private raised = -1e3; private cap = Infinity; private capUntil = 0;
  value: number;
  constructor(value: number) { this.value = value; }
  /** 倍率を変えたら true */
  feed(ms: number, now: number): boolean {
    this.slow = ms > 14.6 ? this.slow + 1 : 0; this.fast = ms < 10.5 ? this.fast + 1 : 0;
    const i = Math.max(0, LEVELS.findIndex((x) => x >= this.value - 1e-3)), cost = (x: number) => ms * (x / LEVELS[i]!) ** 1.4;
    if (this.slow > 1 && i > 0) {
      let j = i - 1; while (j > 0 && cost(LEVELS[j]!) > 13.4) j--;
      if (now - this.raised < 8) { this.cap = LEVELS[i]!; this.capUntil = now + 40; }
      this.value = LEVELS[j]!; this.slow = 0; return true;
    }
    const up = LEVELS[i + 1];
    if (this.fast > 5 && up && cost(up) < 13.2 && (now > this.capUntil || up < this.cap)) { this.value = up; this.fast = 0; this.raised = now; return true; }
    return false;
  }
}
/** 画面に出た間隔 dt(秒) を、何歩で、標準の何倍の長さで進めるか。合計は dt と等しく、1歩は標準の 1.25 倍まで */
export function stride(dt: number): { steps: number; pace: number } {
  const t = Math.abs(dt - DT) < 0.003 ? DT : Math.min(Math.max(dt, 1e-3), 3.75 * DT), steps = Math.ceil(t / (1.25 * DT) - 1e-6); return { steps, pace: t / steps / DT };
}
