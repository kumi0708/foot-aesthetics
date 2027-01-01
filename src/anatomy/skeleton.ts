/**
 * 足部26骨+脛骨の剛体モデル。静止立位を基準姿勢とし、全骨の基準回転を単位元とする。
 * 単位は cm, kg, s。右足基準(x+ 内側)。
 */
import type { FootShape, ToeDef } from './shape.ts';

type V3 = [number, number, number];
export const BONES = [
  'tibia', 'talus', 'calcaneus', 'navicular', 'cuboid', 'cuneiformMedial', 'cuneiformIntermediate', 'cuneiformLateral',
  'metatarsal1', 'metatarsal2', 'metatarsal3', 'metatarsal4', 'metatarsal5',
  'proximal1', 'proximal2', 'proximal3', 'proximal4', 'proximal5',
  'middle2', 'middle3', 'middle4', 'middle5',
  'distal1', 'distal2', 'distal3', 'distal4', 'distal5',
] as const;
export const NB = BONES.length;
export const NJ = 40;
export const NC = 13;
export const NK = 12;
export const SKEL_VEC4 = 4 + NB + NJ * 2 + NC * 2 + NK * 3;

/** 関節の種類。目標角の選択に使う */
export const JT = { ligament: 0, ankle: 1, subtalar: 2, mtp: 3, pip: 4, dip: 5 } as const;

function bend(x: number, y: number, s0: number, len: number, ang: number): [number, number] {
  if (Math.abs(ang) < 1e-3 || x <= s0) return [x, y];
  const sg = Math.sign(ang), a = Math.abs(ang), R = len / a, v = y * sg, d = x - s0;
  const phi = Math.min(d / R, a), rest = Math.max(d - len, 0), c = Math.cos(phi), s = Math.sin(phi);
  return [s0 + (R - v) * s + rest * c, (R - (R - v) * c + rest * s) * sg];
}
export function toeForward(t: ToeDef, q: V3): V3 {
  const [yaw, mtp, pip, dip] = t.rest;
  let sv: [number, number] = [q[2], q[1]];
  sv = bend(sv[0], sv[1], t.dip - 0.35, 0.7, dip);
  sv = bend(sv[0], sv[1], t.pip - 0.5, 1.0, pip);
  sv = bend(sv[0], sv[1], -0.75, 1.9, mtp);
  const c = Math.cos(yaw), s = Math.sin(yaw);
  return [t.mtp[0] + q[0] * c + sv[0] * s, t.mtp[1] + sv[1], t.mtp[2] - q[0] * s + sv[0] * c];
}

/**
 * 拘束を並列に解くための段分け。同じ骨に触れる拘束は必ず後の段に置くので、
 * 段ごとに同時に解いても、並び順に1つずつ解いた場合と同じ結果になる。
 */
export function schedule(pairs: number[][]): { level: number[]; count: number } {
  const last = new Map<number, number>();
  const level = pairs.map((p) => { const l = Math.max(...p.map((b) => (last.get(b) ?? -1) + 1)); p.forEach((b) => last.set(b, l)); return l; });
  return { level, count: Math.max(...level) + 1 };
}
export interface Skeleton { pairs: { joints: number[][]; cords: number[][]; contacts: number[][] }; data: Float32Array<ArrayBuffer>; counts: { joints: number; contacts: number; cords: number }; rest: V3[] }

export function buildSkeleton(shape: FootShape): Skeleton {
  const T = shape.toes;
  const mt = (i: number): V3 => {
    const b: V3[] = [[1.55, 3.0, 12.2], [0.55, 3.35, 11.9], [-0.35, 3.05, 11.7], [-1.25, 2.45, 11.3], [-2.2, 1.75, 10.9]];
    const h = T[i]!.mtp;
    return [(b[i]![0] + h[0]) / 2, (b[i]![1] + h[1]) / 2, (b[i]![2] + h[2]) / 2];
  };
  const P: V3[] = [
    [0, 16, 5.2], [0.1, 5.5, 5.9], [-0.1, 3.0, 3.6], [1.1, 4.3, 8.9], [-1.4, 2.6, 8.9],
    [1.75, 3.5, 10.7], [0.65, 3.9, 10.6], [-0.35, 3.6, 10.5],
  ];
  for (let i = 0; i < 5; i++) P.push(mt(i));
  for (let i = 0; i < 5; i++) P.push(toeForward(T[i]!, [0, 0, T[i]!.pip * 0.5]));
  for (let i = 1; i < 5; i++) P.push(toeForward(T[i]!, [0, 0, (T[i]!.pip + T[i]!.dip) * 0.5]));
  for (let i = 0; i < 5; i++) P.push(toeForward(T[i]!, [0, 0, i === 0 ? (T[0]!.pip + T[0]!.tip) * 0.5 : (T[i]!.dip + T[i]!.tip) * 0.5]));

  const mass = P.map((_, i) => (i === 0 ? 2.5 : i < 3 ? 0.35 : i < 8 ? 0.2 : i < 13 ? 0.16 : i < 18 ? 0.07 : 0.05));

  const joints: { a: number; b: number; type: number; toe: number; at: V3; lin: number; ang: number }[] = [];
  const J = (a: number, b: number, at: V3, ang: number, type: number = JT.ligament, toe = 0, lin = 0) => joints.push({ a, b, type, toe, at, lin, ang });
  J(0, 1, [0, 6.6, 5.6], 4e-7, JT.ankle);
  J(1, 2, [0, 4.6, 4.6], 6e-7, JT.subtalar);
  J(1, 3, [0.7, 4.9, 7.8], 4e-7);
  J(2, 4, [-1.2, 2.7, 7.0], 4e-7);
  J(3, 4, [-0.2, 3.5, 8.9], 4e-7);
  J(3, 5, [1.6, 4.0, 9.8], 3e-7); J(3, 6, [0.8, 4.3, 9.7], 3e-7); J(3, 7, [0.0, 4.0, 9.7], 3e-7);
  J(5, 6, [1.2, 3.8, 10.6], 3e-7); J(6, 7, [0.15, 3.8, 10.5], 3e-7); J(7, 4, [-0.9, 3.1, 9.9], 3e-7);
  const parent = [5, 6, 7, 4, 4];
  const base: V3[] = [[1.55, 3.0, 12.0], [0.55, 3.35, 11.8], [-0.35, 3.05, 11.6], [-1.25, 2.45, 11.0], [-2.2, 1.75, 10.6]];
  for (let i = 0; i < 5; i++) J(parent[i]!, 8 + i, base[i]!, i < 3 ? 3e-7 : 5e-7);
  for (let i = 0; i < 4; i++) J(8 + i, 9 + i, [(T[i]!.mtp[0] + T[i + 1]!.mtp[0]) / 2, 1.7, (T[i]!.mtp[2] + T[i + 1]!.mtp[2]) / 2 - 0.8], 2e-6, JT.ligament, 0, 2e-6);
  for (let i = 0; i < 5; i++) J(8 + i, 13 + i, T[i]!.mtp, 2.2e-5, JT.mtp, i);
  J(13, 22, toeForward(T[0]!, [0, 0, T[0]!.pip]), 2.5e-5, JT.pip, 0);
  for (let i = 1; i < 5; i++) {
    J(13 + i, 17 + i, toeForward(T[i]!, [0, 0, T[i]!.pip]), 3e-5, JT.pip, i);
    J(17 + i, 22 + i, toeForward(T[i]!, [0, 0, T[i]!.dip]), 3e-5, JT.dip, i);
  }

  // 接触点: 骨の下面から足底皮膚までの軟組織を、半径と柔らかさで表す
  const contacts: { b: number; p: V3; r: number; c: number }[] = [
    { b: 2, p: [1.1, 1.0, 2.7], r: 1.0, c: 5e-5 }, { b: 2, p: [-1.1, 1.0, 2.7], r: 1.0, c: 5e-5 },
    { b: 4, p: [-2.3, 0.9, 9.6], r: 0.9, c: 1.6e-4 },
  ];
  for (let i = 0; i < 5; i++) contacts.push({ b: 8 + i, p: [T[i]!.mtp[0], 0.85, T[i]!.mtp[2]], r: 0.85, c: i === 0 ? 7e-5 : 1.1e-4 });
  for (let i = 0; i < 5; i++) {
    const q = toeForward(T[i]!, [0, 0, T[i]!.tip - 0.95 * T[i]!.scale]);
    contacts.push({ b: 22 + i, p: q, r: 0.93 * T[i]!.scale, c: i === 0 ? 1.4e-4 : 3e-4 });
  }

  // 腱と足底腱膜: 引張だけに効く距離拘束。0=アキレス腱 1=前脛骨筋 2=足底腱膜 3=趾伸筋
  const cords: { a: number; b: number; pa: V3; pb: V3; type: number; c: number }[] = [
    { a: 0, b: 2, pa: [0, 20, 2.0], pb: [0, 4.0, 1.0], type: 0, c: 6e-7 },
    { a: 0, b: 5, pa: [0.4, 20, 7.2], pb: [1.7, 4.0, 11.2], type: 1, c: 2e-6 },
  ];
  for (let i = 0; i < 5; i++) cords.push({ a: 2, b: 13 + i, pa: [0.2 - 0.25 * i, 1.2, 4.2], pb: [T[i]!.mtp[0], T[i]!.mtp[1] - 1.0, T[i]!.mtp[2] + 1.0], type: 2, c: 4e-6 });

  const d = new Float32Array(SKEL_VEC4 * 4);
  let o = 0;
  const put = (...v: number[]) => { d.set(v, o); o += 4; };
  put(NB, joints.length, contacts.length, cords.length); put(...[0, 6.6, 5.6], 0); put(0, 0, 0, 0); put(0, 0, 0, 0);
  P.forEach((p, i) => put(...p, 1 / mass[i]!));
  for (let i = 0; i < NJ; i++) {
    const j = joints[i];
    if (j) { put(j.a, j.b, j.type * 8 + j.toe, j.lin); put(...j.at, j.ang); } else { put(0, 0, 0, 0); put(0, 0, 0, 0); }
  }
  for (const c of contacts) { put(c.b, c.r, c.c, 0); put(...c.p, 0); }
  for (let i = 0; i < NK; i++) {
    const c = cords[i];
    if (c) { put(c.a, c.b, c.type, c.c); put(...c.pa, 0); put(...c.pb, Math.hypot(...c.pa.map((v, k) => v - c.pb[k]!))); } else { put(0, 0, 0, 0); put(0, 0, 0, 0); put(0, 0, 0, 0); }
  }
  return { pairs: { joints: joints.map((j) => [j.a, j.b]), cords: cords.map((c) => [c.a, c.b]), contacts: contacts.map((c) => [c.b]) }, data: d, counts: { joints: joints.length, contacts: contacts.length, cords: cords.length }, rest: P };
}
