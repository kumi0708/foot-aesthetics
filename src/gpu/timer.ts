/** timestamp-query による GPU パス時間の計測。非対応環境では何もしない。 */
export class GpuTimer {
  readonly enabled: boolean;
  /** パス名ごとの指数移動平均 (ms) */
  readonly ms: Record<string, number> = {};
  total = 0;
  private labels: string[] = [];
  /** 分けて渡した描画の区切り(パスの番号)。区切りの間の待ちを合計に含めない */
  private cuts: number[] = [];
  private qs?: GPUQuerySet;
  private res?: GPUBuffer;
  private pool: GPUBuffer[] = [];
  private pending: { b: GPUBuffer; labels: string[]; cuts: number[] } | null = null;
  constructor(private device: GPUDevice) {
    this.enabled = device.features.has('timestamp-query');
    if (!this.enabled) return;
    this.qs = device.createQuerySet({ type: 'timestamp', count: 64 });
    this.res = device.createBuffer({ size: 512, usage: GPUBufferUsage.QUERY_RESOLVE | GPUBufferUsage.COPY_SRC });
  }
  clear() { this.total = 0; for (const k in this.ms) delete this.ms[k]; }
  begin() { this.labels = []; this.cuts = []; this.pending = null; }
  cut() { this.cuts.push(this.labels.length); }
  stamp(label: string): { timestampWrites?: GPUComputePassTimestampWrites } {
    if (!this.qs || this.labels.length >= 32) return {};
    const i = this.labels.push(label) - 1;
    return { timestampWrites: { querySet: this.qs, beginningOfPassWriteIndex: i * 2, endOfPassWriteIndex: i * 2 + 1 } };
  }
  resolve(e: GPUCommandEncoder) {
    if (!this.qs || !this.labels.length) return;
    const b = this.pool.pop() ?? this.device.createBuffer({ size: 512, usage: GPUBufferUsage.MAP_READ | GPUBufferUsage.COPY_DST });
    e.resolveQuerySet(this.qs, 0, this.labels.length * 2, this.res!, 0);
    e.copyBufferToBuffer(this.res!, 0, b, 0, 512);
    this.pending = { b, labels: this.labels, cuts: this.cuts };
  }
  read() {
    const p = this.pending;
    if (!p) return;
    p.b.mapAsync(GPUMapMode.READ).then(() => {
      const t = new BigUint64Array(p.b.getMappedRange());
      const sum: Record<string, number> = {};
      let lo = t[0]!, hi = t[0]!, tot = 0;
      p.labels.forEach((l, i) => {
        const a = t[i * 2]!, c = t[i * 2 + 1]!;
        if (p.cuts.includes(i)) { tot += Number(hi - lo) / 1e6; lo = a; hi = c; }
        if (a < lo) lo = a; if (c > hi) hi = c;
        sum[l] = (sum[l] ?? 0) + Number(c - a) / 1e6;
      });
      for (const k in this.ms) if (!(k in sum)) this.ms[k]! *= 0.9;
      for (const k in sum) this.ms[k] = this.ms[k] === undefined ? sum[k]! : this.ms[k]! * 0.9 + sum[k]! * 0.1;
      tot += Number(hi - lo) / 1e6;
      if (tot > 0 && tot < 2000) this.total = this.total ? this.total * 0.9 + tot * 0.1 : tot;
      p.b.unmap(); this.pool.push(p.b);
    }).catch(() => { /* デバイス破棄時 */ });
  }
}
