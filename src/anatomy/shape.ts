/**
 * 足の静止形状。単位は cm。右足を基準とし、x+ が内側(母趾側)、y+ が上、z+ がつま先。
 * 解剖学的な横断面を足軸に沿って並べ、周方向・軸方向とも C2 連続の曲面として WGSL 側で評価する。
 */
import { naturalSpline, prefilter } from './spline.ts';
import { footFlesh, legFlesh, thighFlesh, toeFlesh, type Flesh } from './body.ts';

export interface AnatomyParams extends Flesh {
  /** 足長 (cm) */ length: number;
  /** 足幅の倍率 */ width: number;
  /** 足首の太さの倍率 */ ankle: number;
  /** アーチ高の倍率 */ arch: number;
  /** 足指の長さの倍率 */ toeLength: number;
  /** 第2趾の相対長 */ secondToe: number;
  /** かかとの丸み */ heelRound: number;
  /** 足指の開き(度) */ toeSpread: number;
  /** 腱の浮き上がり */ tendon: number;
}

export const THETA = 24;
export const ROW_STRIDE = THETA + 4;
export const LOFTS = 8;
export const HEADER = 8;
export const MAX_ROWS = 40;
export const TABLE_FLOATS = LOFTS * (HEADER + MAX_ROWS * ROW_STRIDE);

/**
 * 断面1枚の記述。
 * [s, cx, cy, 内側幅, 外側幅, 上高, 下高, 指数(上内), 指数(上外), 指数(下外), 指数(下内)]
 * 指数2で楕円、1に近いほど面取り(土踏まず等)、大きいほど角張る。
 */
type Section = [number, number, number, number, number, number, number, number, number, number, number];

interface Loft {
  sections: Section[];
  step: number;
  /** 始端・終端の球状キャップ: [開始位置, 軸方向半径, 角張り]。無い場合は null */
  cap0: [number, number, number] | null;
  cap1: [number, number, number] | null;
}

function sampleSection(p: number[], theta: number): number {
  const [, , wm, wl, ht, hb, tm, tl, bl, bm] = p as [number, number, number, number, number, number, number, number, number, number];
  const a = (wm + wl) / 2;
  const b = (ht + hb) / 2;
  const c = Math.cos(theta) * a;
  const s = Math.sin(theta) * b;
  const W = c >= 0 ? wm : wl;
  const H = s >= 0 ? ht : hb;
  // 象限の境目で指数が跳ばないよう、角度で滑らかに混ぜる
  const fx = 0.5 + 0.5 * Math.tanh(Math.cos(theta) * 4);
  const fy = 0.5 + 0.5 * Math.tanh(Math.sin(theta) * 4);
  const n = fy * (fx * tm + (1 - fx) * tl) + (1 - fy) * (fx * bm + (1 - fx) * bl);
  return 1 / Math.pow(Math.pow(Math.abs(c) / W, n) + Math.pow(Math.abs(s) / H, n), 1 / n);
}

function bakeLoft(loft: Loft): { header: number[]; rows: number[][] } {
  const xs = loft.sections.map((r) => r[0]);
  const fns = Array.from({ length: 10 }, (_, k) => naturalSpline(xs, loft.sections.map((r) => r[k + 1]!)));
  const at = (s: number) => fns.map((f) => f(s));
  const first = loft.cap0 ? loft.cap0[0] - (loft.cap0[1] * Math.PI) / 2 : xs[0]!;
  const last = loft.cap1 ? loft.cap1[0] + (loft.cap1[1] * Math.PI) / 2 : xs[xs.length - 1]!;
  const n = Math.min(MAX_ROWS, Math.ceil((last - first) / loft.step) + 1);
  const ds = (last - first) / (n - 1);
  const raw: number[][] = [];
  for (let i = 0; i < n; i++) {
    const s = first + i * ds;
    const cap = loft.cap0 && s < loft.cap0[0] ? loft.cap0 : loft.cap1 && s > loft.cap1[0] ? loft.cap1 : null;
    const p = at(cap ? cap[0] : s);
    const phi = cap ? Math.min(Math.PI / 2, Math.abs(s - cap[0]) / cap[1]) : 0;
    const row = [p[0]!, p[1]!, (p[2]! + p[3]!) / 2, (p[4]! + p[5]!) / 2];
    for (let j = 0; j < THETA; j++) {
      const r = sampleSection(p, (j / THETA) * Math.PI * 2);
      const m = cap ? cap[2] : 2;
      row.push(1 / Math.pow(Math.pow(Math.cos(phi) / r, m) + Math.pow(Math.sin(phi), m), 1 / m));
    }
    raw.push(row);
  }
  // 周方向(周期)→軸方向の順に B-spline 係数へ変換する
  const ring = raw.map((r) => [...r.slice(0, 4), ...prefilter(r.slice(4), true)]);
  const rows = ring.map((r) => r.slice());
  for (let c = 0; c < ROW_STRIDE; c++) {
    prefilter(ring.map((r) => r[c]!), false).forEach((v, i) => (rows[i]![c] = v));
  }
  const header = [n, first, ds, loft.cap0?.[0] ?? -1e3, loft.cap0?.[1] ?? 1, loft.cap1?.[0] ?? 1e3, loft.cap1?.[1] ?? 1, 0];
  return { header, rows };
}

export interface ToeDef {
  mtp: [number, number, number];
  /** 静止時の向き: ヨー(+で内側), MTP傾斜, PIP, DIP, ロール (rad) */
  rest: [number, number, number, number, number];
  /** 基節骨・中節骨までの距離と全長 */
  pip: number;
  dip: number;
  tip: number;
  /** 爪: 中心 s, 半長, 半幅 */
  nail: [number, number, number];
  /** 爪甲の高さ: 中心高, 傾き, 曲率, 厚み / 横断面の曲率半径 */
  nailH: [number, number, number, number, number];
  scale: number;
}

const D = Math.PI / 180;

export interface FootShape {
  tables: Float32Array;
  toes: ToeDef[];
  /** すね側・太もも側を囲む範囲 [x最小, x最大, z最小, z最大](下腿の座標) */
  legBox: [number, number, number, number][];
  scale: number;
  params: AnatomyParams;
}

/** 解剖学的に同じ標識点を保ちながら、個人差パラメーターから形状係数を組み立てる。 */
export function buildFootShape(a: AnatomyParams): FootShape {
  const w = a.width;
  const ar = a.arch * (1 - (a.volume - 1) * 0.6);   // 肉が付くと土踏まずの抉れは浅くなる
  const hr = a.heelRound;
  // 土踏まず: 下内側の指数を小さくすると斜めに抉れ、内側縁の下面が上がる
  const e = (base: number) => Math.max(0.3, 2 + (base - 2) * ar);   // 0 に近づくと断面が壊れるので下限を置く
  const body: Loft = {
    step: 0.75,
    cap0: [3.05, 3.05 * hr * (1 + (footFlesh(a, 3.05).inner - 1) * 0.5), 2.12],
    cap1: null,
    //  z     cx    cy    Wm    Wl    Ht    Hb   n上内 n上外 n下外 n下内
    sections: [
      [3.05, 0.0, 2.45, 2.5, 2.5, 2.65, 2.52, 1.84, 1.84, 2.55, 2.55],
      [4.5, 0.0, 2.5, 2.48, 2.54, 3.2, 2.57, 1.86, 1.86, 2.5, 2.25],
      [6.0, 0.05, 2.6, 2.54, 2.66, 4.1, 2.64, 1.95, 1.9, 2.3, e(1.45)],
      [7.5, 0.1, 2.72, 2.6, 2.78, 4.6, 2.72, 1.88, 1.75, 2.2, e(0.9)],
      [9.0, 0.15, 2.72, 2.68, 2.98, 4.3, 2.7, 1.84, 1.62, 2.1, e(0.64)],
      [10.5, 0.2, 2.5, 2.8, 3.2, 3.78, 2.48, 1.84, 1.56, 2.1, e(0.6)],
      [12.0, 0.25, 2.2, 3.0, 3.45, 3.2, 2.2, 1.86, 1.54, 2.15, e(0.72)],
      [13.5, 0.3, 1.92, 3.24, 3.7, 2.66, 1.95, 1.9, 1.56, 2.2, e(1.12)],
      [15.0, 0.28, 1.68, 3.5, 3.88, 2.2, 1.74, 1.98, 1.6, 2.3, 1.85],
      [16.5, 0.22, 1.52, 3.7, 3.94, 1.8, 1.6, 2.1, 1.72, 2.35, 2.35],
      [17.8, 0.18, 1.44, 3.7, 3.82, 1.5, 1.5, 2.2, 1.85, 2.35, 2.45],
      [19.2, 0.14, 1.36, 3.66, 3.74, 1.2, 1.32, 2.3, 2.0, 2.3, 2.4],
      [21.0, 0.1, 1.28, 3.4, 3.4, 0.95, 1.12, 2.3, 2.1, 2.3, 2.3],
    ].map((r) => {
      const f = footFlesh(a, r[0]!);
      return [r[0]!, r[1]! * w, r[2]!, r[3]! * w * f.inner, r[4]! * w * f.outer, r[5]! * f.top, ...r.slice(6, 10), Math.max(0.3, r[10]! + f.innerExp)];
    }) as Section[],
  };
  // 下腿: 断面は (内外, 前後)。後方の指数を小さくしてアキレス腱の稜線と両脇の窪みを作る
  const leg: Loft = {
    step: 1.15,
    cap0: [4.8, 2.6, 2.1],
    cap1: null,
    //  y    cx    cz    内    外    前    後
    sections: [
      [3.0, 0.0, 5.1, 2.6, 2.6, 2.6, 3.7, 2.0, 2.0, 1.9, 1.9],
      [5.0, 0.0, 5.1, 2.66, 2.66, 3.0, 3.85, 2.0, 2.0, 1.7, 1.7],
      [6.5, 0.0, 5.15, 2.5, 2.48, 3.1, 3.7, 2.05, 2.0, 1.48, 1.48],
      [8.0, 0.0, 5.2, 2.34, 2.3, 2.82, 3.38, 2.1, 2.05, 1.36, 1.36],
      [10.0, 0.0, 5.2, 2.04, 2.0, 2.46, 3.04, 2.1, 2.05, 1.36, 1.4],
      [12.5, 0.0, 5.12, 1.94, 1.91, 2.3, 2.88, 2.08, 2.0, 1.5, 1.52],
      [15.5, 0.02, 4.98, 2.06, 2.04, 2.38, 3.06, 2.02, 1.98, 1.7, 1.7],
      [19.0, 0.06, 4.78, 2.52, 2.4, 2.6, 3.74, 1.98, 1.95, 1.86, 1.86],
      [23.0, 0.12, 4.56, 3.34, 2.94, 2.86, 4.84, 1.95, 1.95, 1.98, 1.98],
      [27.0, 0.16, 4.4, 4.06, 3.5, 3.1, 5.84, 1.95, 1.95, 2.0, 2.0],
      [30.5, 0.16, 4.32, 4.12, 3.88, 3.3, 5.98, 1.95, 1.95, 2.0, 2.0],
      [34.0, 0.12, 4.34, 3.72, 3.76, 3.46, 5.2, 1.95, 1.95, 2.0, 2.0],
      [38.0, 0.06, 4.5, 3.42, 3.5, 3.66, 4.3, 1.98, 1.95, 1.95, 1.95],
      [42.0, 0.0, 4.7, 3.42, 3.5, 3.92, 3.75, 2.0, 2.0, 1.95, 1.95],
      [48.0, -0.04, 4.94, 4.06, 3.98, 4.22, 4.16, 2.0, 2.0, 2.0, 2.0],
    ].map((r) => {
      // 太さの倍率は足関節より上だけに効かせ、足部との接続を保つ
      const f = legFlesh(a, r[0]!);
      return [f.y, r[1]!, r[2]!, r[3]! * f.inner, r[4]! * f.outer, r[5]! * f.front, r[6]! * f.back, r[7]!, r[8]!, f.backExp(r[9]!), f.backExp(r[10]!)];
    }) as Section[],
  };
  // ひざから太もも。すねの座標のまま真っすぐ上へ延ばした形で、ひざの曲げは描く時に加える。股関節へ向かって外へ開く
  const thigh: Loft = {
    step: 1,
    cap0: null,
    cap1: null,
    //  y    cx    cz    内    外    前    後
    sections: [
      [34.0, 0.12, 4.34, 3.72, 3.76, 3.46, 5.2, 1.95, 1.95, 2.0, 2.0],
      [38.0, 0.06, 4.5, 3.5, 3.56, 3.72, 4.42, 1.98, 1.95, 1.97, 1.97],
      [41.5, 0.02, 4.72, 3.72, 3.78, 4.0, 4.06, 2.05, 2.02, 2.04, 2.04],
      [45.0, 0.0, 4.88, 4.02, 3.98, 4.14, 4.06, 2.12, 2.08, 2.14, 2.14],
      [48.0, -0.04, 4.94, 4.06, 3.98, 4.22, 4.16, 2.1, 2.06, 2.12, 2.12],
      [51.5, -0.2, 5.0, 4.22, 4.2, 4.52, 4.46, 2.03, 2.0, 2.05, 2.05],
      [55.5, -0.56, 5.12, 4.74, 4.74, 5.04, 5.06, 1.99, 1.98, 2.0, 2.0],
      [60.0, -1.1, 5.28, 5.46, 5.44, 5.56, 5.78, 1.98, 1.98, 1.99, 1.99],
      [64.5, -1.66, 5.42, 6.08, 6.02, 5.94, 6.42, 1.98, 1.98, 1.98, 1.98],
      [69.0, -2.16, 5.5, 6.52, 6.48, 6.18, 6.94, 1.98, 1.98, 1.98, 1.98],
      [73.0, -2.5, 5.55, 6.8, 6.76, 6.3, 7.3, 1.98, 1.98, 1.98, 1.98],
    ].map((r) => {
      const f = thighFlesh(a, r[0]!);
      return [r[0]!, r[1]!, r[2]!, r[3]! * f.inner, r[4]! * f.outer, r[5]! * f.front, r[6]! * f.back, ...r.slice(7)];
    }) as Section[],
  };
  // 足指: 全体の太さと、指先の腹のふくらみ
  const toe = toeFlesh(a);
  const thick = (r: number[], k: number, s0: number, s1: number) => {
    const p = 1 + (toe.pad - 1) * Math.min(1, Math.max(0, (r[0]! - s0) / (s1 - s0)));
    return [r[3]! * k * p, r[4]! * k * p, r[5]! * k, r[6]! * k * (1 + (p - 1) * 0.6)];
  };
  const hallux: Loft = {
    step: 0.42,
    cap0: null,
    cap1: [5.62, 0.98, 2.25],
    //  s     cx    cy    内    外    上    下
    sections: [
      [-2.2, 0.0, 0.0, 0.7, 0.7, 0.6, 0.7, 2.1, 2.1, 2.2, 2.2],
      [0.0, 0.0, 0.0, 1.08, 1.08, 0.98, 1.06, 2.1, 2.1, 2.2, 2.2],
      [1.3, 0.0, 0.0, 1.06, 1.02, 0.94, 0.94, 2.1, 2.1, 2.15, 2.15],
      [2.4, 0.0, 0.0, 0.99, 0.98, 0.88, 0.84, 2.15, 2.15, 2.1, 2.1],
      [3.4, 0.0, 0.0, 1.06, 1.05, 0.9, 0.9, 2.2, 2.2, 2.1, 2.1],
      [4.3, 0.0, 0.0, 1.13, 1.1, 0.8, 1.0, 2.35, 2.35, 2.1, 2.1],
      [5.1, 0.0, 0.0, 1.12, 1.08, 0.7, 1.02, 2.4, 2.4, 2.1, 2.1],
      [5.62, 0.0, 0.0, 1.05, 1.0, 0.62, 0.98, 2.4, 2.4, 2.1, 2.1],
    ],
  };
  const lesser = (k: number, tip: number): Loft => {
    // 長さは関節位置に、太さは k に従う。基準は全長 6.0cm の第2趾
    const l = tip / 6.0;
    const rows: number[][] = [
      [-1.8, 0, 0, 0.45, 0.45, 0.45, 0.5, 2.1, 2.1, 2.2, 2.2],
      [0.0, 0, 0, 0.72, 0.72, 0.74, 0.76, 2.1, 2.1, 2.2, 2.2],
      [1.5, 0, 0, 0.68, 0.68, 0.69, 0.66, 2.1, 2.1, 2.1, 2.1],
      [2.75, 0, 0, 0.71, 0.71, 0.71, 0.64, 2.15, 2.15, 2.1, 2.1],
      [3.6, 0, 0, 0.65, 0.65, 0.61, 0.63, 2.15, 2.15, 2.1, 2.1],
      [4.4, 0, 0, 0.68, 0.68, 0.59, 0.72, 2.2, 2.2, 2.1, 2.1],
      [5.05, 0, 0, 0.69, 0.69, 0.51, 0.77, 2.3, 2.3, 2.1, 2.1],
      [5.35, 0, 0, 0.66, 0.66, 0.47, 0.75, 2.3, 2.3, 2.1, 2.1],
    ];
    const cap = 0.68 * k;
    const sections = rows.map((r) => {
      const s = r[0]! * l;
      return [s, 0, 0, ...thick(r, k, 3.6, 5.05), ...r.slice(7)];
    }) as Section[];
    const c = tip - cap;
    sections[sections.length - 1]![0] = Math.max(c, sections[sections.length - 2]![0] + 0.15);
    return { step: 0.38, cap0: null, cap1: [c, cap, 2.2], sections };
  };

  const tl = a.toeLength;
  const sp = a.toeSpread * D;
  const tips = [6.6 * tl, 6.05 * tl * a.secondToe, 5.55 * tl, 5.1 * tl, 4.72 * tl];
  const kLesser = [1.0, 0.94, 0.9, 0.9].map((k) => k * toe.width);
  hallux.sections = hallux.sections.map((r) => [r[0] * tl, r[1], r[2], ...thick(r, toe.width, 3.4, 5.1), ...r.slice(7)]) as Section[];
  hallux.cap1 = [5.62 * tl, 0.98, 2.25];

  const lofts = [body, leg, hallux, ...kLesser.map((k, i) => lesser(k, tips[i + 1]!)), thigh];
  // 光線が脚の外を無駄に進まないよう、体型ごとの実寸で囲む。前側はひざ頭のぶんを足す
  const legBox = [[12, 52], [47, 74]].map(([y0, y1]) => {
    const r = [...leg.sections, ...thigh.sections].filter((s) => s[0] >= y0! && s[0] <= y1!), m = 0.35;
    return [Math.min(...r.map((s) => s[1] - s[4])) - m, Math.max(...r.map((s) => s[1] + s[3])) + m, Math.min(...r.map((s) => s[2] - s[6])) - m, Math.max(...r.map((s) => s[2] + s[5])) + m + 0.7] as [number, number, number, number];
  });
  const tables = new Float32Array(TABLE_FLOATS);
  lofts.forEach((l, i) => {
    const { header, rows } = bakeLoft(l);
    const base = i * (HEADER + MAX_ROWS * ROW_STRIDE);
    tables.set(header, base);
    rows.forEach((r, j) => tables.set(r, base + HEADER + j * ROW_STRIDE));
  });

  const toes: ToeDef[] = [
    { mtp: [2.62 * w, 1.72, 17.4], rest: [-2 * D + sp, -5 * D, -3 * D, 0, 4 * D], pip: 3.4 * tl, dip: 99, tip: tips[0]!, nail: [5.36 * tl, 0.9, 0.74], nailH: [0, 0, 0, 0, 0], scale: 1 },
    { mtp: [0.86 * w, 1.78, 17.75], rest: [-2.5 * D + sp * 0.5, -1 * D, -19 * D, -3 * D, 0], pip: 0, dip: 0, tip: tips[1]!, nail: [0, 0.54, 0.44], nailH: [0, 0, 0, 0, 0], scale: 1 },
    { mtp: [-0.66 * w, 1.66, 17.25], rest: [-0.5 * D, -2 * D, -20 * D, -4 * D, -4 * D], pip: 0, dip: 0, tip: tips[2]!, nail: [0, 0.49, 0.405], nailH: [0, 0, 0, 0, 0], scale: 0.94 },
    { mtp: [-2.08 * w, 1.52, 16.45], rest: [2 * D - sp * 0.5, -3 * D, -20 * D, -6 * D, -9 * D], pip: 0, dip: 0, tip: tips[3]!, nail: [0, 0.45, 0.375], nailH: [0, 0, 0, 0, 0], scale: 0.9 },
    { mtp: [-3.36 * w, 1.36, 15.4], rest: [5 * D - sp, -4 * D, -17 * D, -8 * D, -17 * D], pip: 0, dip: 0, tip: tips[4]!, nail: [0, 0.39, 0.335], nailH: [0, 0, 0, 0, 0], scale: 0.9 },
  ];
  // 爪と関節まわりの大きさも指の太さに合わせる
  // 前足部の幅が変わったら、両端の指の付け根も一緒に動かして段差を作らない
  const ff = footFlesh(a, 16.5);
  toes[0]!.mtp[0] *= ff.inner; toes[4]!.mtp[0] *= ff.outer; toes[3]!.mtp[0] *= 1 + (ff.outer - 1) * 0.6;
  toes.forEach((t) => { t.scale *= toe.width; t.nail[1] *= toe.width; t.nail[2] *= toe.width; });
  toes.forEach((t, i) => {
    if (i === 0) return;
    const l = t.tip / 6.0;
    t.pip = 2.75 * l;
    t.dip = 4.4 * l;
    t.nail[0] = t.tip - 0.74 * t.scale;
  });
  // 爪甲は趾背の曲面に沿わせる: ロフトの上面高を3点で標本化して二次式に当てはめる
  toes.forEach((t, i) => {
    const l = lofts[i + 2]!;
    const xs = l.sections.map((r) => r[0]);
    const fh = naturalSpline(xs, l.sections.map((r) => r[5]));
    const fw = naturalSpline(xs, l.sections.map((r) => r[3]));
    const [cs, cr, cm] = l.cap1!;
    const top = (s: number) => {
      if (s <= cs) return fh(s);
      const ph = Math.min(0.98, (s - cs) / cr);
      return fh(cs) * Math.pow(1 - ph ** cm, 1 / cm);
    };
    const [c, h] = t.nail;
    const a0 = top(c - h), a1 = top(c), a2 = top(c + h * 0.5);
    const slope = (a1 - a0) / h;
    const curv = Math.max(0.02, Math.min(0.12 / t.scale, (a1 + slope * h * 0.5 - a2) / (h * h * 0.25) * 0.4));
    t.nailH = [a1 + 0.03 * t.scale, slope * 0.9, curv, 0.05 * t.scale, 0];
    // 縁で趾の断面に接する円弧。実際の爪は皮膚より強く巻くので少し小さめにする
    const W = fw(c), H = a1, half = t.nail[2];
    const ex = naturalSpline(xs, l.sections.map((r) => r[7]))(c);
    const drop = H - H * Math.pow(1 - Math.pow(half / W, ex), 1 / ex);
    t.nailH[4] = Math.max(half * 1.12, ((half * half) / (2 * drop) + drop / 2) * 0.8);
  });
  return { legBox, tables, toes, scale: a.length / 24, params: a };
}
