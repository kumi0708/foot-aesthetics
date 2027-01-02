/**
 * 座る・正座・体育座りの姿勢。節目ごとに、両足(母趾球の前後・高さ・足底の傾き)と骨盤の位置を決め、
 * すねと太ももの傾きは、足首と股関節がつながるように逆算する。単位は cm と度、座標は足の座標(上, 前)
 */
export const SEATS = ['sit', 'seiza', 'hugKnees'] as const;
export type Seat = (typeof SEATS)[number];
export const isSeat = (m: string): m is Seat => (SEATS as readonly string[]).includes(m);

const D = Math.PI / 180, ANKLE = [6.6, 5.6] as const, BALL = [1, 16.4] as const, SHIN = [39.9, -0.7] as const, THIGH = 39.5;
/** 床についたひざの、関節の中心の高さ */
const KNEEL = 4.4;
/** 片足の節目。z = 前後, up = 母趾球の高さ, tilt = 足底の傾き(踵が上がる向き), toe = 趾の反り, load = 受ける体重 */
interface Foot { z?: number; up?: number; tilt?: number; toe?: number; load?: number; x?: number; lean?: number; pitch?: number; thigh?: number }
/** hip = 骨盤の (高さ, 前後)。pitch と thigh を直に決めた足では使わない。shift = 画面の中央へ寄せるために床ごと動かす距離 */
interface Key { t: number; hip: [number, number]; r?: Foot; l?: Foot; both?: Foot; shift?: number }

const STAND: Key = { t: 0, hip: [85.9, 5.6] };
const KEYS: Record<Seat, Key[]> = {
  // 腰かけへ静かに腰を下ろし、ひざをそろえて両すねを斜めに流す
  sit: [STAND,
    { t: 0.9, hip: [66, -15], both: { load: 1 }, shift: 5 },
    { t: 1.7, hip: [48.5, -29], r: { load: 0.4 }, l: { load: 0.3, tilt: 6, z: -1 }, shift: 11 },
    { t: 2.7, hip: [48, -30], r: { z: 4, x: 8.6, lean: 9, load: 0.15, tilt: 3 }, l: { z: -4, x: -7.4, lean: -13, load: 0.1, tilt: 24 }, shift: 12 }],
  // 右足、左足の順に引いてひざをつき、つま先を寝かせてから、踵の上へ腰を下ろす
  seiza: [STAND,
    { t: 0.55, hip: [80, 0], r: { z: -24, up: 4, tilt: 30, toe: 10, load: 0 }, l: { load: 1.4 }, shift: 8 },
    { t: 1.3, hip: [50, -14], r: { z: -64, tilt: 62, toe: 58, load: 0.3 }, l: { load: 1.2 }, shift: 24 },
    { t: 1.75, hip: [43.4, -13.5], r: { z: -69, tilt: 72, toe: 68, load: 0.1 }, l: { load: 0.8 }, shift: 30 },
    { t: 2.4, hip: [43.8, -12.5], r: { z: -69, tilt: 72, toe: 68, load: 0 }, l: { z: -44, up: 4, tilt: 62, toe: 22, load: 0 }, shift: 35 },
    { t: 2.95, hip: [43.6, -12.4], r: { z: -69, tilt: 74, toe: 68, load: 0 }, l: { z: -69, tilt: 72, toe: 66, load: 0 }, shift: 38 },
    { t: 3.3, hip: [42, -20], both: { z: -73, up: 8.5, tilt: 92, toe: 16, load: 0, pitch: 96, thigh: 16 }, shift: 40 },
    { t: 3.75, hip: [37, -28], both: { z: -79, up: 7, tilt: 124, toe: -14, load: 0, pitch: 92, thigh: 40 }, shift: 42 },
    { t: 4.8, hip: [19, -50], both: { z: -81, up: 1.3, tilt: 154, toe: -24, load: 0, pitch: 90.5, thigh: 76 }, shift: 42 }],
  // しゃがんでから後ろへ腰を下ろし、ひざを抱える形にそろえる
  hugKnees: [STAND,
    { t: 0.7, hip: [62, -12], both: { tilt: 2 }, shift: 2 },
    { t: 1.5, hip: [24, -11], both: { tilt: 16, toe: 15, load: 0.7 }, shift: 5 },
    { t: 2.4, hip: [7.5, -28.5], both: { load: 0.2, x: -0.6 }, shift: 10 },
    { t: 3.1, hip: [6, -29], both: { load: 0.1, x: -0.9 }, shift: 10 }],
};
export const seatTime = (k: Seat) => KEYS[k].at(-1)!.t;

const rot = (y: number, z: number, a: number) => [y * Math.cos(a) - z * Math.sin(a), y * Math.sin(a) + z * Math.cos(a)] as const;
/** 足首の位置。足底が傾くと、母趾球を中心に動く */
export function ankleAt(z: number, up: number, tilt: number): [number, number] {
  const r = rot(ANKLE[0] - BALL[0], ANKLE[1] - BALL[1], tilt); return [BALL[0] + up + r[0], BALL[1] + z + r[1]];
}
export const kneeAt = (a: readonly [number, number], pitch: number): [number, number] => { const r = rot(SHIN[0], SHIN[1], pitch); return [a[0] + r[0], a[1] + r[1]]; };
/** 足首と股関節をつなぐ、すねの前への傾きと、太ももの後ろへの傾き(どちらも鉛直から) */
export function solve(a: readonly [number, number], hip: readonly [number, number]): [number, number] {
  const L = Math.hypot(...SHIN), dy = hip[0] - a[0], dz = hip[1] - a[1], d = Math.min(Math.hypot(dy, dz), (L + THIGH) * 0.9995);
  const p = Math.atan2(dz, dy) + Math.acos(Math.min(1, Math.max(-1, (L * L + d * d - THIGH * THIGH) / (2 * L * d)))) - Math.atan2(SHIN[1], SHIN[0]);
  const k = kneeAt(a, p); return [p, Math.atan2(k[1] - hip[1], hip[0] - k[0])];
}
/** 履いている靴。flat = ヒールによる足底の傾き(ラジアン), plat = 前底の厚み。素足は BARE */
export interface Sole { flat: number; plat: number; on: boolean }
/** 脚の描画の切れ口(太ももの途中)。ひざの関節の中心からの距離と、太さの半径 */
const CUT = [23.2, 25] as const, CUTR = 7.5;
/** 切れ口の輪の上の点。足の座標の [左右, 上, 前]。leg が無ければ立っている脚として扱う */
export function cutRing(leg: number[] | null, shift = 0): [number, number, number][] {
  const k = leg ? kneeAt(ankleAt(leg[0]! + shift, leg[1]!, leg[2]!), leg[3]!) : ([46.5, 5] as const), a = leg ? leg[8]! : 0, x = leg ? leg[6]! - Math.sin(leg[7]!) * 40 : 0;
  return CUT.flatMap((c) => Array.from({ length: 8 }, (_, i): [number, number, number] => { const u = (i * Math.PI) / 4, w = Math.sin(u) * CUTR; return [x + Math.cos(u) * CUTR, k[0] + c * Math.cos(a) + w * Math.sin(a), k[1] - c * Math.sin(a) + w * Math.cos(a)]; }));
}
export const BARE: Sole = { flat: 0, plat: 0, on: false };
export const soleOf = (heel: number, plat: number): Sole => ({ flat: Math.asin(Math.min(1, heel / 13.4)), plat, on: true });
/** 1本の脚の値: 前後, 高さ, 足底の傾き, すねの傾き, 趾の反り, 体重, 左右, すねの横の傾き, 太ももの傾き */
export const CH = 9;
function legRow(k: Key, f: 0 | 1, sole: Sole): number[] {
  const o: Foot = { ...k.both, ...(f ? k.l : k.r) }, z = o.z ?? 0, deg = o.tilt ?? 0;
  // 床に立つ間はヒールの分だけ足底が傾く。ひざをついて足を寝かせる間は、素足と同じ傾きにする
  const lie = Math.min(1, Math.max(0, (deg - 15) / 45)), tilt = deg * D + sole.flat * (1 - lie), up = (o.up ?? 0) + sole.plat * (1 - lie) + (sole.on ? 1.3 * lie : 0);
  const s = o.pitch !== undefined && o.thigh !== undefined ? [o.pitch * D, (o.thigh - (o.thigh > 60 ? 1.7 * 13.4 * Math.sin(sole.flat) : 0)) * D]   // 高いヒールでは、踵の先に当たらない高さまで腰を浮かせる
    : solve(ankleAt(z, up, tilt), k.hip);
  const toe = (o.toe ?? 0) * D; return [z, up, tilt, s[0]!, toe > 0 ? Math.max(0, toe - sole.flat) : toe, o.load ?? 1, o.x ?? 0, (o.lean ?? 0) * D, s[1]!];
}
/** 行き過ぎのない滑らかな補間(単調な三次)。両端の速さは 0 */
function track(ts: number[], v: number[], t: number): number {
  const n = ts.length - 1; if (t <= ts[0]!) return v[0]!; if (t >= ts[n]!) return v[n]!;
  const i = ts.findIndex((x) => x > t) - 1, h = (j: number) => ts[j + 1]! - ts[j]!, s = (j: number) => (v[j + 1]! - v[j]!) / h(j);
  const m = (j: number) => { if (j === 0 || j === n) return 0; const a = s(j - 1), b = s(j); return a * b <= 0 ? 0 : (3 * (h(j - 1) + h(j))) / ((2 * h(j) + h(j - 1)) / a + (h(j) + 2 * h(j - 1)) / b); };
  const u = (t - ts[i]!) / h(i), u2 = u * u, u3 = u2 * u;
  return (2 * u3 - 3 * u2 + 1) * v[i]! + (u3 - 2 * u2 + u) * h(i) * m(i) + (3 * u2 - 2 * u3) * v[i + 1]! + (u3 - u2) * h(i) * m(i + 1);
}
interface Table { ts: number[]; shift: number[]; legs: number[][][] }
const memo = new Map<string, Table>();
function table(s: Seat, soles: readonly [Sole, Sole]): Table {
  const key = s + JSON.stringify(soles), old = memo.get(key); if (old) return old; if (memo.size > 24) memo.clear();
  const t = { ts: KEYS[s].map((k) => k.t), shift: KEYS[s].map((k) => k.shift ?? 0), legs: ([0, 1] as const).map((f) => { const r = KEYS[s].map((k) => legRow(k, f, soles[f])); return Array.from({ length: CH }, (_, c) => r.map((x) => x[c]!)); }) };
  memo.set(key, t); return t;
}
export interface SeatPose { legs: [number[], number[]]; shift: number }
/** 座り始めてから t 秒の姿勢。足底の傾きと高さは、靴の分も含む。idle = 座ってからの時刻, amount = 座ったままの小さな動きの大きさ */
export function seatPose(k: Seat, t: number, idle = 0, amount = 0, soles: readonly [Sole, Sole] = [BARE, BARE]): SeatPose {
  const T = table(k, soles), legs = T.legs.map((c) => c.map((v) => track(T.ts, v, t))) as [number[], number[]];
  const on = Math.min(1, Math.max(0, (t - T.ts.at(-1)! + 0.3) / 0.3)) * amount, w = (p: number, s = 0) => Math.sin((idle / p + s) * 2 * Math.PI);
  if (on > 0) {
    if (k === 'sit') { legs[1]![2]! += on * 0.13 * (1 - Math.cos((idle / 5.2) * 2 * Math.PI)); legs[0]![4]! += on * 0.10 * (1 - Math.cos((idle / 6.4) * 2 * Math.PI)); }
    else if (k === 'hugKnees') for (const f of [0, 1]) legs[f]![4]! += on * 0.13 * (1 - Math.cos((idle / 4.6 + 0.5 * f) * 2 * Math.PI));
    else for (const f of [0, 1]) { legs[f]![8]! += on * 0.008 * w(4.2); legs[f]![4]! += on * 0.05 * w(5.1, 0.3 * f); }
  }
  // 正座でひざをついた脚は、足首の高さが変わっても、ひざを床から離さない
  if (k === 'seiza') for (const f of [0, 1]) {
    const l = legs[f]!, at = f ? 2.95 : 1.75, a = ankleAt(l[0]!, l[1]!, l[2]!), L = Math.hypot(...SHIN), p = Math.acos((KNEEL - a[0]) / L) - Math.atan2(SHIN[1], SHIN[0]);
    const e = Math.min(1, Math.max(0, (t - at + 0.25) / 0.25)); l[3]! += (p - l[3]!) * e * e * (3 - 2 * e);
  }
  return { legs, shift: track(T.ts, T.shift, t) };
}
