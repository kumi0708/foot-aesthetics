import { merge } from './store.ts';
import { defaultState, type State } from './state.ts';

/** 位置, 注視点, 画角, 被写体を収めるのに要る画面の横÷縦(省くと 1.42) */
export type View = [px: number, py: number, pz: number, tx: number, ty: number, tz: number, fov: number, wide?: number];
/** 脚の線が最もきれいに見える基本の構図 */
export const HERO: View = [-78, 15, 74, 0.5, 15.8, 10, 25.5, 0.9];
/** 動作を選んだ時に移る、その動きが映える構図 */
/** 縦長の画面での歩行。斜め前から見ると、横幅が狭くても脚を大きく見せられる */
export const WALK_TALL: View = [-50, 20, 120, 0, 12.4, 10, 26, 0.76];
export const MOTION_VIEW: Record<string, View> = {
  walk: [-108, 17, 80, 0, 12.5, 11, 27.5, 1.06], heelRaise: [-78, 14, 70, 0, 15.5, 9, 26, 0.74], tiptoe: [-78, 12, 70, 0, 15.5, 9, 26, 0.74], weightShift: [-34, 17, 104, 0.5, 15.8, 9, 25.5, 0.7],
  pointe: [-76, 15, 76, 0, 15.5, 11, 26, 0.78], ankleCircle: [-66, 17, 72, -1, 13, 11, 25, 0.8], toeCurl: [-22, 17, 52, -1, 3.2, 16, 22, 1.1], toeSpread: [-8, 24, 50, 0, 2.2, 16, 22, 1.1],
};
export interface LookPreset { id: string; name: string; ja: string; view: View; patch: object }
const both = <T>(x: T) => [x, structuredClone(x)];
const nails = (x: object) => Array.from({ length: 10 }, () => ({ ...x }));

/** 撮影の世界観。体形と肌の設定は保ち、装いと光だけを入れ替える */
export const LOOKS: LookPreset[] = [
  { id: 'natural', name: 'Natural Beauty', ja: '自然光と素肌', view: [-50, 19, 97, 0.5, 15.8, 9, 25.5, 0.92], patch: {
    nails: nails({ finish: 'clear', color: '#f1c9bd', opacity: 0.4 }), 
    photo: { floor: 'marble', floorColor: '#efe9e2', bg: '#cfc3b6', bg2: '#8d7f72', fstop: 8, envPower: 0.26, lights: [{ az: -58, el: 40, power: 17, kelvin: 5300, w: 70, h: 60 }, { power: 3 }, { power: 20 }, { power: 5 }] } } },
  { id: 'silk', name: 'Silk Elegance', ja: '薄絹と逆光', view: [54, 17, 94, 0.5, 16, 8, 26, 0.9], patch: {
    textile: both({ type: 'stocking', color: '#120f10', denier: 20, gloss: 0.7 }), nails: nails({ finish: 'gel', color: '#7d1022' }),
    photo: { floor: 'cloth', floorColor: '#6d5a62', bg: '#7a6d70', bg2: '#2a2427', fstop: 5.6, envPower: 0.16, lights: [{ az: -74, el: 28, power: 17, kelvin: 5000 }, { az: 80, el: 22, power: 5 }, { az: 152, el: 34, power: 34, kelvin: 5900 }, { power: 6 }] } } },
  { id: 'motion', name: 'Motion Beauty', ja: 'バレエのように', view: [-76, 15, 76, 0, 15.5, 11, 26, 0.95], patch: {
    motion: { mode: 'pointe', amount: 0.85, speed: 1 }, nails: nails({ finish: 'gloss', color: '#d9a3a0' }), anklet: both({ type: 'slim', metal: 'rose', charm: 'none', thickness: 1.2, slack: 12 }),
    photo: { floor: 'wood', floorColor: '#b98c62', floorGloss: 0.4, bg: '#d9c7b2', bg2: '#8a7360', fstop: 9, kelvin: 6200, envPower: 0.28, lights: [{ az: -50, el: 32, power: 26, kelvin: 4700 }, { power: 3 }, { az: 150, el: 30, power: 26, kelvin: 5400 }, { power: 6 }] } } },
  { id: 'sculpture', name: 'Sculptural Beauty', ja: '彫刻の陰影', view: [-88, 11, 48, 0, 16, 8, 26, 0.9], patch: {
    motion: { mode: 'tiptoe', amount: 0.75 }, nails: nails({ finish: 'none', color: '#e9c9bd' }), 
    photo: { floor: 'glass', floorColor: '#8a8a90', floorGloss: 0.85, bg: '#3c3a3b', bg2: '#0d0c0d', fstop: 11, saturation: 0.95, contrast: 2.1, envPower: 0.05, lights: [{ az: -96, el: 46, power: 34, kelvin: 5600, w: 36, h: 50 }, { power: 0 }, { az: 132, el: 50, power: 34, kelvin: 6400, w: 30, h: 48 }, { power: 4 }] } } },
  { id: 'luxury', name: 'Luxury Fashion', ja: '夜会の装い', view: [-60, 16, 88, 0.5, 16.2, 9, 26, 0.92], patch: {
    shoe: both({ type: 'stiletto', material: 'enamel', color: '#9d0b18', heel: 9.5 }), nails: nails({ finish: 'gel', color: '#8a0d1c' }), anklet: both({ type: 'diamond', metal: 'platinum', charm: 'none', thickness: 2.2, slack: 12, height: 11.5 }),
    photo: { floor: 'marble', floorColor: '#3b3638', floorGloss: 0.75, bg: '#4a4144', bg2: '#141113', fstop: 7, envPower: 0.12, lights: [{ az: -62, el: 38, power: 26, kelvin: 5200 }, { az: 74, el: 20, power: 6 }, { az: 156, el: 36, power: 34, kelvin: 5800 }, { power: 11 }] } } },
];
/** 体形・肌・爪の形・物理は現在のまま、それ以外を世界観に合わせて作り直す */
export function applyLook(s: State, id: string): State {
  const p = LOOKS.find((x) => x.id === id);
  if (!p) return s;
  const o = defaultState();
  o.anatomy = structuredClone(s.anatomy); o.skin = structuredClone(s.skin); o.nailShape = structuredClone(s.nailShape); o.physics = structuredClone(s.physics);
  return merge(o, structuredClone(p.patch));
}

export const CAMERAS: { name: string; view: View }[] = [
  { name: '全体', view: HERO }, { name: '横顔', view: [-104, 13, 28, 0.5, 15.8, 9, 25, 0.9] }, { name: '正面', view: [4, 17, 110, 0, 15.8, 8, 25, 0.8] },
  { name: '足もと', view: [-34, 22, 60, 0, 4.5, 11, 22] }, { name: '背面', view: [-44, 20, -86, 0, 16, 5, 25.5, 0.85] }, { name: 'つま先', view: [-15, 15, 45, -3.8, 1.2, 19, 16] },
  { name: '足首', view: [-36, 17, 34, -2, 9, 7, 22, 1.1] }, { name: 'かかと', view: [-22, 4, -44, 1, 5, 9, 22, 1.1] }, { name: '俯瞰', view: [0, 64, 40, 0, 0, 12, 25] },
];
/** 自動撮影の道筋。各点を滑らかにつなぐ */
export const PATH: View[] = [
  [-50, 17, 96, 0.5, 15.8, 9, 25.5], [-98, 12, 30, 0.5, 15, 9, 25], [-56, 16, -74, 0, 15.5, 6, 25], [-38, 17, 32, -2, 9, 7, 21], [-14, 14, 46, -2.5, 1.6, 19, 17], [44, 15, 84, 0.5, 14.5, 9, 25], [6, 30, 92, 0, 12, 9, 25], [-50, 17, 96, 0.5, 15.8, 9, 25.5],
];
export function pathAt(t: number): View {
  const n = PATH.length - 1; const x = ((t % 1) + 1) % 1 * n; const i = Math.floor(x); const f = x - i;
  const p = (k: number) => PATH[((i + k) % n + n) % n]!;
  // 区間の端で緩め、見せ場に少し留まる
  const u = f * f * (3 - 2 * f) * 0.6 + f * 0.4;
  const [a, b, c, d] = [p(-1), p(0), p(1), p(2)];
  return b.map((_, k) => { const [A, B, C, D] = [a[k]!, b[k]!, c[k]!, d[k]!]; return 0.5 * (2 * B + (C - A) * u + (2 * A - 5 * B + 4 * C - D) * u * u + (3 * B - A - 3 * C + D) * u * u * u); }) as View;
}
