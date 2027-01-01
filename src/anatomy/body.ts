import type { AnatomyParams } from './shape.ts';

/** 肉付きの項目。1 が標準で、calfPos だけは上下のずれ(cm) */
export const FLESH = {
  volume: 1, calf: 1, calfBack: 1, calfIn: 1, calfOut: 1, calfPos: 0, knee: 1,
  kneeSize: 1, kneecap: 1, muscle: 1, thigh: 1, thighFront: 1, thighBack: 1, thighIn: 1, thighOut: 1, achilles: 1, malleolus: 1,
  instep: 1, heelPad: 1, ball: 1, outer: 1, toeWidth: 1, toePad: 1,
};
export type Flesh = typeof FLESH;

/** 足首より上だけに効く項目。骨格・靴・布・宝飾には影響しない */
export const LEG_ONLY: readonly string[] = ['calf', 'calfBack', 'calfIn', 'calfOut', 'calfPos', 'knee', 'kneeSize', 'kneecap', 'muscle', 'thigh', 'thighFront', 'thighBack', 'thighIn', 'thighOut'] satisfies (keyof Flesh)[];

type Body = Partial<Flesh & Pick<AnatomyParams, 'ankle' | 'tendon' | 'arch' | 'width'>>;
/** 体型のひな形。足の長さ・足指の形・左右差には触れない */
export const BODIES: { id: string; name: string; patch: Body }[] = [
  { id: 'standard', name: '標準', patch: {} },
  { id: 'slender', name: 'ほっそり', patch: { volume: 0.92, calf: 0.94, calfPos: 0.8, knee: 0.96, kneeSize: 0.97, thigh: 0.96, ankle: 0.95, achilles: 1.2, malleolus: 1.1, toeWidth: 0.97, width: 0.97, tendon: 1.45 } },
  { id: 'model', name: 'すらり', patch: { volume: 0.96, calf: 0.93, calfBack: 1.05, calfPos: 1.8, knee: 0.94, kneeSize: 0.95, kneecap: 0.9, thigh: 0.95, ankle: 0.92, achilles: 1.25, arch: 1.12, width: 0.96 } },
  { id: 'toned', name: '引き締め', patch: { volume: 0.98, calf: 1.03, calfBack: 1.1, calfIn: 1.05, calfOut: 1.04, calfPos: 1.2, kneeSize: 0.97, kneecap: 1.25, muscle: 1.6, thigh: 1.02, thighFront: 1.05, thighIn: 0.97, ankle: 0.94, achilles: 1.45, malleolus: 1.25, tendon: 1.7, arch: 1.12 } },
  { id: 'soft', name: 'やわらか', patch: { volume: 1.07, calf: 1.03, calfIn: 1.02, knee: 1.03, kneecap: 0.75, muscle: 0.7, thigh: 1.03, thighIn: 1.02, achilles: 0.8, malleolus: 0.75, ball: 1.02, toePad: 1.04, tendon: 0.85 } },
  { id: 'full', name: 'ふっくら', patch: { volume: 1.15, calf: 1.05, calfPos: -0.5, knee: 1.06, kneecap: 0.5, muscle: 0.5, thigh: 1.05, thighIn: 1.03, achilles: 0.6, malleolus: 0.5, instep: 1.03, heelPad: 1.03, toePad: 1.05, tendon: 0.5, arch: 0.92 } },
];
const BASE = { ...FLESH, ankle: 1, tendon: 1.3, arch: 1, width: 1 };
export const bodyPatch = (id: string) => ({ ...BASE, ...BODIES.find((b) => b.id === id)?.patch });
/** 今の設定と一致するひな形。手で変えた後は undefined */
export const bodyOf = (a: AnatomyParams) => BODIES.find((b) => Object.entries(bodyPatch(b.id)).every(([k, v]) => Math.abs(a[k as keyof AnatomyParams] - v) < 1e-6))?.id;

const ramp = (a: number, b: number, x: number) => { const t = Math.min(1, Math.max(0, (x - a) / (b - a))); return t * t * (3 - 2 * t); };
/** 1 の近くではそのまま、大きい側は上限へ滑らかに寄せる。項目を重ねても左右の脚や描画範囲からはみ出さない */
const cap = (x: number, room: number) => (x > 1 ? 1 + room * Math.tanh((x - 1) / room) : x);

export interface LegFlesh { y: number; inner: number; outer: number; front: number; back: number; backExp: (n: number) => number }
/** 下腿の高さ y(cm)での太さの倍率 */
export function legFlesh(a: AnatomyParams, y: number): LegFlesh {
  const dv = a.volume - 1;
  const knee = ramp(32, 42, y), calf = ramp(12, 23, y) * (1 - knee);
  const ankle = Math.min(1, Math.max(0, (y - 4) / 4)) * (1 - ramp(12, 23, y));
  const k = 1 + (a.ankle - 1 + dv * 0.6) * ankle + (a.calf * a.volume - 1) * calf + (a.knee - 1 + dv * 0.9) * knee;
  const side = (x: number) => Math.max(0.7, cap(k + (x - 1) * calf, 0.3));
  const sharp = a.achilles * Math.min(1.3, Math.max(0.4, 1 - dv * 2.5)), near = 1 - ramp(13, 20, y);
  return {
    y: y + a.calfPos * ramp(15, 22, y) * (1 - ramp(32, 41, y)),
    inner: side(a.calfIn), outer: side(a.calfOut), front: Math.max(0.7, cap(k, 0.3)),
    // 踵につながる足首の後ろは控えめに、ふくらはぎはそのまま効かせる
    back: Math.max(0.7, cap(1 + (k - 1) * (0.65 + 0.35 * calf) + (a.calfBack - 1) * calf, 0.36)),
    backExp: (n) => (n < 2 ? n + (Math.max(1.02, 2 + (n - 2) * sharp) - n) * near : n),
  };
}
/** ひざから太ももの高さ y(cm)での太さの倍率 */
export function thighFlesh(a: AnatomyParams, y: number): Omit<LegFlesh, 'y' | 'backExp'> {
  const dv = a.volume - 1, w = ramp(46, 58, y), joint = ramp(38, 43, y) * (1 - w), below = ramp(32, 42, y) * (1 - ramp(41, 47, y));
  const k = 1 + (a.thigh * (1 + dv * 1.1) - 1) * w + (a.kneeSize - 1 + dv * 0.7) * joint + (a.knee - 1 + dv * 0.2) * below;
  const side = (x: number) => Math.max(0.75, cap(k + (x - 1) * w, 0.27));
  return { inner: side(a.thighIn), outer: side(a.thighOut), front: side(a.thighFront), back: side(a.thighBack) };
}
/** ふくらはぎや太ももが太いぶん、立ち幅を広げて左右の脚が重ならないようにする(cm) */
export const legRoom = (a: AnatomyParams) => Math.max(0, 3.98 * (legFlesh(a, 30.5).inner - 1) * 1.6, 6.2 * (thighFlesh(a, 66).inner - 1) * 1.5);

export interface FootFlesh { inner: number; outer: number; top: number; innerExp: number }
/** 足部の前後位置 z(cm)での倍率 */
export function footFlesh(a: AnatomyParams, z: number): FootFlesh {
  const dv = a.volume - 1;
  const heel = (a.heelPad - 1 + dv * 0.35) * (1 - ramp(4, 8.5, z));
  const ball = (a.ball - 1 + dv * 0.3) * ramp(11, 16, z) * (1 - ramp(18, 20.5, z));
  const outer = (a.outer - 1 + dv * 0.3) * ramp(5, 10, z) * (1 - ramp(17, 20.5, z));
  const top = (a.instep - 1 + dv * 0.5) * ramp(2.5, 7.5, z) * (1 - ramp(12, 17.5, z));
  return { inner: 1 + heel + ball, outer: 1 + heel + outer, top: 1 + top, innerExp: ball * 2 };
}
export const toeFlesh = (a: AnatomyParams) => ({ width: Math.max(0.86, cap(a.toeWidth * (1 + (a.volume - 1) * 0.35), 0.1)), pad: Math.max(0.88, cap(a.toePad * (1 + (a.volume - 1) * 0.3), 0.12)) });
/** 肉付きが増すと、腱や骨の出っ張りは埋もれる */
/** くるぶしを横へ出す量(cm)。足首の太さが変わっても、皮膚からの出っ張りを同じに保つ */
export const malleolusShift = (a: AnatomyParams) => (a.malleolus * relief(a) - 1) * 0.3 + (legFlesh(a, 7.5).inner - 1) * 2.4;
export const relief = (a: AnatomyParams) => Math.min(1.25, Math.max(0.3, 1 - (a.volume - 1) * 2));
