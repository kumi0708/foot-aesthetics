import { merge } from './store.ts';
import { defaultState, type State } from './state.ts';

/** 位置, 注視点, 画角, 被写体を収めるのに要る画面の横÷縦(省くと 1.42) */
export type View = [px: number, py: number, pz: number, tx: number, ty: number, tz: number, fov: number, wide?: number];
/** 脚の線が最もきれいに見える基本の構図。つま先から太ももまでを収め、脚の上端は画面の外へ出す */
export const HERO: View = [-107.5, 25, 118.4, 2, 29, 9.4, 24, 0.6];
/** ひざから下に寄る構図 */
export const SHIN: View = [-78, 15, 74, 0.5, 15.8, 10, 25.5, 0.9];
/** 縦長の画面での歩行。斜め前から見ると、横幅が狭くても脚を大きく見せられる */
export const WALK_TALL: View = [-67, 25, 157, 0, 26, 10, 24.5, 0.6];
/** 動作を選んだ時に移る、その動きが映える構図 */
export const MOTION_VIEW: Record<string, View> = {
  walk: [-134, 23, 110, 0, 26.3, 11, 25, 0.95], heelRaise: [-107.5, 21.4, 118.4, 1, 29.3, 9.4, 24.5, 0.56], tiptoe: [-107.5, 20, 118.4, 1, 29.6, 9.4, 24.5, 0.56], weightShift: [-50, 26, 160, 0.5, 29, 9, 24, 0.56],
  pointe: [-107.5, 24, 118.4, 2, 29, 11, 24.5, 0.66], ankleCircle: [-66, 17, 72, -1, 13, 11, 25, 0.8], toeCurl: [-22, 17, 52, -1, 3.2, 16, 22, 1.1], toeSpread: [-8, 24, 50, 0, 2.2, 16, 22, 1.1],
  sit: [-88, 37, 131, 0, 25.5, 9, 24.5, 1.04], seiza: [-78, 30, 112, 0, 11.5, 2, 20, 1.6], hugKnees: [-76, 30, 130, 0, 19.5, 3, 22.5, 0.95],
};
/** 自分視点。自分の目の高さから、ひざと足もとを見下ろす。動作を替えると、その姿勢の目の位置へ移る */
export const SELF = '自分視点';
const SELF_STAND: View = [0, 142, 35, 0, 2, 46, 27, 0.46];
export const SELF_VIEW: Record<string, View> = { stand: SELF_STAND, sit: [0, 108, 5, 0, 30, 37, 38, 0.46], seiza: [0, 80, 26, 0, 4, 46, 40, 0.46], hugKnees: [0, 92, -6, 0, 12, 18, 36, 0.55] };
/** 横長の画面の、立ち姿の自分視点。真下を向くと画面の上下が定まらないので、わずかに前を見る */
const SELF_WIDE: View = [0, 142, 35, 0, 2, 40.6, 25, 0.46];
/** スカートを着ている時の自分視点。裾まで入るように、少し後ろから見る */
const SELF_DRESSED: Record<string, View> = { stand: [0, 142, 24, 0, 2, 31, 28, 0.5], sit: [0, 108, -5, 0, 30, 25, 41, 0.6], seiza: [0, 80, 1, 0, 4, 18, 41, 0.6], hugKnees: [0, 92, -6, 0, 12, 18, 36, 0.55] };
/** 横長の画面では、画面の下端をそのままに、脚が大きく写るまで画角を狭める */
function closer(v: View, k = 0.68): View {
  const dy = v[4] - v[1], dz = v[5] - v[2], a = (v[6] * (1 - k) * Math.PI) / 360, c = Math.cos(a), s = Math.sin(a);
  return [v[0], v[1], v[2], v[3], v[1] + dy * c - dz * s, v[2] + dz * c + dy * s, v[6] * k, v[7]];
}
/** 動作を選んだ時の構図。own = 自分視点のまま替えるか, tall = 縦長の画面か */
export function viewFor(mode: string, own: boolean, tall: boolean, skirt = false): View {
  if (!own) return mode === 'walk' && tall ? WALK_TALL : MOTION_VIEW[mode] ?? HERO;
  const t = skirt ? SELF_DRESSED : SELF_VIEW, v = t[mode] ?? t.stand!; return tall || skirt || mode === 'hugKnees' ? v : v === SELF_STAND ? SELF_WIDE : closer(v);
}
export interface LookPreset { id: string; name: string; ja: string; view: View; patch: object }
const both = <T>(x: T) => [x, structuredClone(x)];
const nails = (x: object) => Array.from({ length: 10 }, () => ({ ...x }));

/** 撮影の世界観。体形と肌の設定は保ち、装いと光だけを入れ替える */
export const LOOKS: LookPreset[] = [
  { id: 'natural', name: 'Natural Beauty', ja: '自然光と素肌', view: [-72, 27, 146, 0.5, 29, 9, 24, 0.6], patch: {
    nails: nails({ finish: 'clear', color: '#f1c9bd', opacity: 0.4 }), 
    photo: { floor: 'marble', floorColor: '#efe9e2', bg: '#cfc3b6', bg2: '#8d7f72', fstop: 8, envPower: 0.26, lights: [{ az: 24, el: 38, power: 16, kelvin: 5300, w: 80, h: 90 }, { power: 5.5 }, { power: 20 }, { power: 6 }] } } },
  { id: 'silk', name: 'Silk Elegance', ja: '薄絹と逆光', view: [-98, 25, 124, 1.5, 29, 9, 24, 0.6], patch: {
    textile: both({ type: 'stocking', color: '#120f10', denier: 20, gloss: 0.5, back: 'seam' }), nails: nails({ finish: 'gel', color: '#7d1022' }),
    photo: { floor: 'cloth', floorColor: '#5a4a52', bg: '#7a6d70', bg2: '#2a2427', fstop: 5.6, envPower: 0.16, lights: [{ az: -26, el: 30, power: 30, kelvin: 5000 }, { az: 96, el: 20, power: 9 }, { az: 168, el: 34, power: 31, kelvin: 5900 }, { power: 7 }] } } },
  { id: 'motion', name: 'Motion Beauty', ja: 'バレエのように', view: [-107.5, 24, 118.4, 2, 29, 11, 24.5, 0.66], patch: {
    motion: { mode: 'pointe', amount: 0.85, speed: 1 }, nails: nails({ finish: 'gloss', color: '#d9a3a0' }), anklet: both({ type: 'slim', metal: 'rose', charm: 'none', thickness: 1.2, slack: 12 }),
    photo: { floor: 'wood', floorColor: '#b98c62', floorGloss: 0.4, bg: '#d9c7b2', bg2: '#8a7360', fstop: 9, kelvin: 6200, envPower: 0.28, lights: [{ az: 20, el: 32, power: 23, kelvin: 4700 }, { power: 3 }, { az: -165, el: 30, power: 26, kelvin: 5400 }, { power: 6 }] } } },
  { id: 'sculpture', name: 'Sculptural Beauty', ja: '彫刻の陰影', view: [-142, 21, 78, 0.5, 32, 8, 24.5, 0.6], patch: {
    motion: { mode: 'tiptoe', amount: 0.75 }, nails: nails({ finish: 'none', color: '#e9c9bd' }), 
    photo: { floor: 'glass', floorColor: '#8a8a90', floorGloss: 0.85, bg: '#3c3a3b', bg2: '#0d0c0d', fstop: 11, saturation: 0.95, contrast: 2.1, envPower: 0.05, lights: [{ az: -96, el: 46, power: 34, kelvin: 5600, w: 36, h: 50 }, { power: 0 }, { az: 132, el: 50, power: 34, kelvin: 6400, w: 30, h: 48 }, { power: 4 }] } } },
  { id: 'luxury', name: 'Luxury Fashion', ja: '夜会の装い', view: [-90, 25, 138, 1, 31.5, 9, 24.5, 0.58], patch: {
    shoe: both({ type: 'stiletto', material: 'enamel', color: '#9d0b18', heel: 9.5 }), nails: nails({ finish: 'gel', color: '#8a0d1c' }), anklet: both({ type: 'diamond', metal: 'platinum', charm: 'none', thickness: 2.2, slack: 12, height: 11.5 }),
    photo: { floor: 'marble', floorColor: '#3b3638', floorGloss: 0.75, bg: '#4a4144', bg2: '#141113', fstop: 7, envPower: 0.12, lights: [{ az: 18, el: 36, power: 21, kelvin: 5200 }, { az: -100, el: 20, power: 5 }, { az: -168, el: 36, power: 40, kelvin: 5800 }, { power: 12 }] } } },
];
/** 体形・肌・爪の形・物理は現在のまま、それ以外を世界観に合わせて作り直す */
export function applyLook(s: State, id: string): State {
  const p = LOOKS.find((x) => x.id === id);
  if (!p) return s;
  const o = defaultState();
  o.anatomy = structuredClone(s.anatomy); o.skin = structuredClone(s.skin); o.nailShape = structuredClone(s.nailShape); o.physics = structuredClone(s.physics); o.wear = structuredClone(s.wear);
  return merge(o, structuredClone(p.patch));
}

export const CAMERAS: { name: string; view: View }[] = [
  { name: '全体', view: HERO }, { name: '横顔', view: [-160, 24, 36, 0.5, 29, 9, 24, 0.7] }, { name: '正面', view: [6, 27, 168, 0, 29, 8, 24, 0.5] },
  { name: '足もと', view: [-34, 22, 60, 0, 4.5, 11, 22] }, { name: '背面', view: [-68, 27, -142, 0, 29, 5, 24, 0.6] }, { name: 'ひざ下', view: SHIN }, { name: 'ひざ', view: [-50, 45, 74, 2, 46, 9, 21, 1.1] }, { name: 'つま先', view: [-15, 15, 45, -3.8, 1.2, 19, 16] },
  { name: '足首', view: [-36, 17, 34, -2, 9, 7, 22, 1.1] }, { name: 'かかと', view: [-22, 4, -44, 1, 5, 9, 22, 1.1] }, { name: '俯瞰', view: [0, 64, 40, 0, 0, 12, 25] }, { name: SELF, view: SELF_STAND },
];
/** 自動撮影の道筋。各点を滑らかにつなぐ */
export const PATH: View[] = [
  [-76, 26, 144, 0.5, 29, 9, 24], [-158, 22, 40, 0.5, 29, 9, 24], [-84, 24, -128, 0, 28, 6, 24], [-38, 17, 32, -2, 9, 7, 21], [-14, 14, 46, -2.5, 1.6, 19, 17], [72, 22, 138, 0.5, 28, 9, 24], [8, 44, 158, 0, 27, 9, 24], [-76, 26, 144, 0.5, 29, 9, 24],
];
export function pathAt(t: number): View {
  const n = PATH.length - 1; const x = ((t % 1) + 1) % 1 * n; const i = Math.floor(x); const f = x - i;
  const p = (k: number) => PATH[((i + k) % n + n) % n]!;
  // 区間の端で緩め、見せ場に少し留まる
  const u = f * f * (3 - 2 * f) * 0.6 + f * 0.4;
  const [a, b, c, d] = [p(-1), p(0), p(1), p(2)];
  return b.map((_, k) => { const [A, B, C, D] = [a[k]!, b[k]!, c[k]!, d[k]!]; return 0.5 * (2 * B + (C - A) * u + (2 * A - 5 * B + 4 * C - D) * u * u + (3 * B - A - 3 * C + D) * u * u * u); }) as View;
}
