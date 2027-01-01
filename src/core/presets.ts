import { merge } from './store.ts';
import { defaultState, type State } from './state.ts';

export type View = [px: number, py: number, pz: number, tx: number, ty: number, tz: number, fov: number];
export interface LookPreset { id: string; name: string; ja: string; view: View; patch: object }
const both = <T>(x: T) => [x, structuredClone(x)];
const nails = (x: object) => Array.from({ length: 10 }, () => ({ ...x }));

/** 撮影の世界観。体形と肌の設定は保ち、装いと光だけを入れ替える */
export const LOOKS: LookPreset[] = [
  { id: 'natural', name: 'Natural Beauty', ja: '自然光と素肌', view: [-34, 26, 62, 0, 4.5, 11, 22], patch: {
    nails: nails({ finish: 'clear', color: '#f1c9bd', opacity: 0.4 }), 
    photo: { floor: 'marble', floorColor: '#efe9e2', bg: '#e9e2d9', bg2: '#b9ada1', fstop: 8, envPower: 0.42, lights: [{ az: -58, el: 44, power: 22, kelvin: 5600, w: 70, h: 60 }, { power: 5 }, { power: 12 }, { power: 8 }] } } },
  { id: 'silk', name: 'Silk Elegance', ja: '薄絹と逆光', view: [-48, 18, 48, -1, 6, 11, 21], patch: {
    textile: both({ type: 'stocking', color: '#120f10', denier: 20, gloss: 0.7 }), nails: nails({ finish: 'gel', color: '#7d1022' }),
    photo: { floor: 'cloth', floorColor: '#6d5a62', bg: '#7a6d70', bg2: '#2a2427', fstop: 5.6, envPower: 0.16, lights: [{ az: -74, el: 28, power: 17, kelvin: 5000 }, { az: 80, el: 22, power: 5 }, { az: 152, el: 34, power: 34, kelvin: 5900 }, { power: 6 }] } } },
  { id: 'motion', name: 'Motion Beauty', ja: 'バレエのように', view: [-66, 17, 34, 0, 8, 11, 25], patch: {
    motion: { mode: 'pointe', amount: 0.85, speed: 1 }, nails: nails({ finish: 'gloss', color: '#d9a3a0' }), anklet: both({ type: 'slim', metal: 'rose', charm: 'none', thickness: 1.2, slack: 12 }),
    photo: { floor: 'wood', floorColor: '#b98c62', floorGloss: 0.4, bg: '#d9c7b2', bg2: '#8a7360', fstop: 9, kelvin: 6200, envPower: 0.28, lights: [{ az: -50, el: 32, power: 26, kelvin: 4700 }, { power: 3 }, { az: 150, el: 30, power: 26, kelvin: 5400 }, { power: 6 }] } } },
  { id: 'sculpture', name: 'Sculptural Beauty', ja: '彫刻の陰影', view: [-62, 9, 30, -1, 7.5, 9, 24], patch: {
    motion: { mode: 'tiptoe', amount: 0.75 }, nails: nails({ finish: 'none', color: '#e9c9bd' }), 
    photo: { floor: 'glass', floorColor: '#8a8a90', floorGloss: 0.85, bg: '#3c3a3b', bg2: '#0d0c0d', fstop: 11, saturation: 0.95, contrast: 2.1, envPower: 0.05, lights: [{ az: -96, el: 46, power: 34, kelvin: 5600, w: 36, h: 50 }, { power: 0 }, { az: 132, el: 50, power: 34, kelvin: 6400, w: 30, h: 48 }, { power: 4 }] } } },
  { id: 'luxury', name: 'Luxury Fashion', ja: '夜会の装い', view: [-60, 17, 38, -1, 6.5, 11, 23], patch: {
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
  { name: '全体', view: [-34, 26, 62, 0, 4.5, 11, 22] }, { name: '横顔', view: [-68, 9, 12, -5, 7, 10, 23] }, { name: '正面', view: [0, 14, 66, 0, 5, 12, 22] },
  { name: '俯瞰', view: [0, 64, 40, 0, 0, 12, 25] }, { name: '背面', view: [-26, 14, -50, 0, 7, 5, 23] }, { name: 'つま先', view: [-15, 15, 45, -5.5, 1.2, 20, 16] },
  { name: '足首', view: [-32, 17, 28, -6.2, 9, 6, 19] }, { name: '足裏', view: [-10, -56, 14, -4, 0, 12, 24] }, { name: 'マクロ', view: [-9, 12, 38, -4.4, 1.3, 21.5, 12] },
];
/** 自動撮影の道筋。各点を滑らかにつなぐ */
export const PATH: View[] = [
  [-46, 14, 52, 0, 5, 12, 22], [-64, 10, 18, -2, 6.5, 11, 21], [-40, 9, -30, -2, 7, 7, 22], [-26, 20, 34, -5.8, 8.6, 7, 16], [-12, 13, 42, -4.6, 1.4, 20.5, 15], [16, 22, 58, 1, 4, 12, 21], [0, 50, 46, 0, 1, 12, 23], [-46, 14, 52, 0, 5, 12, 22],
];
export function pathAt(t: number): View {
  const n = PATH.length - 1; const x = ((t % 1) + 1) % 1 * n; const i = Math.floor(x); const f = x - i;
  const p = (k: number) => PATH[((i + k) % n + n) % n]!;
  // 区間の端で緩め、見せ場に少し留まる
  const u = f * f * (3 - 2 * f) * 0.6 + f * 0.4;
  const [a, b, c, d] = [p(-1), p(0), p(1), p(2)];
  return b.map((_, k) => { const [A, B, C, D] = [a[k]!, b[k]!, c[k]!, d[k]!]; return 0.5 * (2 * B + (C - A) * u + (2 * A - 5 * B + 4 * C - D) * u * u + (3 * B - A - 3 * C + D) * u * u * u); }) as View;
}
