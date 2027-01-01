/** 自然3次スプライン補間。断面パラメーターを足軸方向へ滑らかに再標本化するために使う。 */
export function naturalSpline(xs: number[], ys: number[]): (x: number) => number {
  const n = xs.length;
  const m = new Array<number>(n).fill(0);
  const u = new Array<number>(n).fill(0);
  for (let i = 1; i < n - 1; i++) {
    const h0 = xs[i]! - xs[i - 1]!;
    const h1 = xs[i + 1]! - xs[i]!;
    const sig = h0 / (h0 + h1);
    const p = sig * m[i - 1]! + 2;
    m[i] = (sig - 1) / p;
    const dd = (ys[i + 1]! - ys[i]!) / h1 - (ys[i]! - ys[i - 1]!) / h0;
    u[i] = ((6 * dd) / (h0 + h1) - sig * u[i - 1]!) / p;
  }
  m[n - 1] = 0;
  for (let k = n - 2; k >= 0; k--) m[k] = m[k]! * m[k + 1]! + u[k]!;
  return (x: number) => {
    // 範囲外は端点で固定し、外挿による破綻を避ける
    if (x <= xs[0]!) return ys[0]!;
    if (x >= xs[n - 1]!) return ys[n - 1]!;
    let lo = 0;
    while (lo < n - 2 && xs[lo + 1]! < x) lo++;
    const h = xs[lo + 1]! - xs[lo]!;
    const a = (xs[lo + 1]! - x) / h;
    const b = 1 - a;
    return a * ys[lo]! + b * ys[lo + 1]! + (((a ** 3 - a) * m[lo]! + (b ** 3 - b) * m[lo + 1]!) * h * h) / 6;
  };
}

/** 一様3次B-splineが標本点を通るように制御点を逆算する(反復解法)。 */
export function prefilter(values: number[], cyclic: boolean): number[] {
  const n = values.length;
  let c = values.slice();
  for (let it = 0; it < 40; it++) {
    const next = new Array<number>(n);
    for (let i = 0; i < n; i++) {
      const l = cyclic ? c[(i + n - 1) % n]! : c[Math.max(0, i - 1)]!;
      const r = cyclic ? c[(i + 1) % n]! : c[Math.min(n - 1, i + 1)]!;
      next[i] = values[i]! * 1.5 - (l + r) * 0.25;
    }
    c = next;
  }
  return c;
}
