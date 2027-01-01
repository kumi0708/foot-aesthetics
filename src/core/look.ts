import { StructLayout } from '../gpu/layout.ts';
import { ANKLET_TYPE, CHARM, FLOOR, METAL, NAIL_ART, NAIL_FINISH, SHOE_MATERIAL, SHOE_TYPE, TEXTILE_BACK, TEXTILE_PATTERN, TEXTILE_TOE, TEXTILE_TYPE, type LightDef, type Shoe, type State } from './state.ts';

export const LookLayout = new StructLayout('Look', {
  skinA: ['vec4f', 2], skinB: ['vec4f', 2], skinC: ['vec4f', 2],
  nailA: ['vec4f', 10], nailB: ['vec4f', 10], nailC: ['vec4f', 10], nailShape: ['vec4f', 2],
  texA: ['vec4f', 2], texB: ['vec4f', 2], texC: ['vec4f', 2], texD: ['vec4f', 2],
  shoeA: ['vec4f', 2], shoeB: ['vec4f', 2], shoeC: ['vec4f', 2], shoeD: ['vec4f', 2],
  ankA: ['vec4f', 2], ankB: ['vec4f', 2], ringA: ['vec4f', 2], ringB: ['vec4f', 2],
  lights: ['vec4f', 16], envTop: 'vec4f', envMid: 'vec4f', envBot: 'vec4f',
  bgA: 'vec4f', bgB: 'vec4f', floorA: 'vec4f', floorB: 'vec4f', expo: 'vec4f', grade: 'vec4f', outRes: 'vec4f',
});

export function hexToLinear(hex: string): [number, number, number] {
  const v = parseInt(hex.slice(1), 16);
  return [16, 8, 0].map((s) => {
    const c = ((v >> s) & 255) / 255;
    return c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4;
  }) as [number, number, number];
}
/** 黒体の色(6500K を白とする相対値)。Tanner Helland の近似を線形化して使う。 */
export function kelvinToRgb(k: number): [number, number, number] {
  const f = (kk: number) => {
    const t = kk / 100;
    const r = t <= 66 ? 255 : 329.7 * (t - 60) ** -0.1332;
    const g = t <= 66 ? 99.47 * Math.log(t) - 161.12 : 288.12 * (t - 60) ** -0.0755;
    const b = t >= 66 ? 255 : t <= 19 ? 0 : 138.52 * Math.log(t - 10) - 305.04;
    return [r, g, b].map((v) => (Math.min(255, Math.max(0, v)) / 255) ** 2.2);
  };
  const a = f(k), w = f(6500);
  return a.map((v, i) => v / w[i]!) as [number, number, number];
}

/** 靴種ごとの妥当な範囲へヒール高を制限し、前底の厚みを決める。heel は踵と前足部の高低差 */
export const HEEL_RANGE: Record<Shoe['type'], [number, number]> = {
  none: [0, 0], stiletto: [6, 12], pumps: [3, 10], heelSandal: [5, 12], openToe: [4, 11], ballet: [0, 1], sneaker: [0, 1.2], bootie: [2, 9], wedge: [3, 9], clearHeel: [6, 12], flatSandal: [0, 1.5],
  midBoot: [2, 9], kneeBoot: [3, 10], ridingBoot: [1.5, 4], laceBoot: [2, 5], westernBoot: [3, 5.5], slouchBoot: [2, 9], overKnee: [2, 10], thighBoot: [4, 10], heelBoot: [6, 10],
};
/** 長いブーツの履き口の高さ(足裏から, cm)。ここに無い靴は、足首までの形だけで作る */
export const BOOT_TOP: Partial<Record<Shoe['type'], number>> = { midBoot: 24, kneeBoot: 39.5, ridingBoot: 39, laceBoot: 25, westernBoot: 31, slouchBoot: 33, overKnee: 54, thighBoot: 62.5, heelBoot: 18 };
export function bootTop(s: Shoe): number {
  const t = BOOT_TOP[s.type]; return t ? Math.min(65, Math.max(16.5, t + s.shaft)) : 0;
}
export function shoeGeometry(s: Shoe): { heel: number; platform: number } {
  const [lo, hi] = HEEL_RANGE[s.type];
  const heel = Math.min(hi, Math.max(lo, s.heel));
  const platform = { none: 0, stiletto: 0.4, pumps: 0.45, heelSandal: 0.45, openToe: 0.5, ballet: 0.4, sneaker: 1.0, bootie: 0.7, wedge: 1.4, clearHeel: 1.0, flatSandal: 0.8, midBoot: 0.7, kneeBoot: 0.5, ridingBoot: 0.7, laceBoot: 2.2, westernBoot: 0.6, slouchBoot: 0.6, overKnee: 0.5, thighBoot: 0.6, heelBoot: 0.45 }[s.type];
  return { heel, platform };
}

const TARGET = [0, 4, 11];
function rectLight(l: LightDef): number[][] {
  const D = Math.PI / 180, ce = Math.cos(l.el * D), se = Math.sin(l.el * D);
  const dir = [Math.sin(l.az * D) * ce, se, Math.cos(l.az * D) * ce];
  const c = dir.map((v, i) => TARGET[i]! + v * l.dist);
  // u は水平、v は u と視線に直交。cross(u, v) が被写体を向く
  const u = [dir[2]!, 0, -dir[0]!];
  const n = Math.hypot(u[0]!, u[2]!) || 1;
  const uh = [u[0]! / n, 0, u[2]! / n];
  const f = dir.map((v) => -v);
  const v = [f[1]! * uh[2]! - f[2]! * uh[1]!, f[2]! * uh[0]! - f[0]! * uh[2]!, f[0]! * uh[1]! - f[1]! * uh[0]!];
  const col = kelvinToRgb(l.kelvin).map((x) => x * l.power);
  return [[...c, 0], [...uh.map((x) => x * (l.power > 0 ? l.w / 2 : 0)), 0], [...v.map((x) => (x * l.h) / 2), 0], [...col, 0]];
}

export function packLook(s: State, outW: number, outH: number): Float32Array {
  const w = LookLayout.writer();
  const k = s.skin;
  for (const f of [0, 1]) {
    w.set('skinA', [0, 0, 0, k.melanin], f);
    w.set('skinB', [k.hemoglobin, k.sss, k.rough, k.oil], f);
    w.set('skinC', [k.pore, k.wrinkle, k.vein, k.blush], f);
    w.set('nailShape', [s.nailShape.length, s.nailShape.round, s.nailShape.thickness, s.nailShape.cuticle], f);
  }
  s.textile.forEach((x, f) => {
    w.set('texA', [...hexToLinear(x.color), x.denier], f);
    w.set('texB', [x.transmission, x.fiber, x.stretch, x.friction], f);
    w.set('texC', [x.density, x.gloss, TEXTILE_PATTERN.indexOf(x.pattern), TEXTILE_TYPE.indexOf(x.type)], f);
    w.set('texD', [TEXTILE_BACK.indexOf(x.back), TEXTILE_TOE.indexOf(x.toe), 0, 0], f);
  });
  s.shoe.forEach((x, f) => {
    const g = shoeGeometry(x);
    w.set('shoeA', [...hexToLinear(x.color), SHOE_MATERIAL.indexOf(x.material)], f);
    w.set('shoeB', [SHOE_TYPE.indexOf(x.type), g.heel, g.platform, x.heelWidth], f);
    w.set('shoeC', [x.width, x.toe, x.strap, x.size], f); w.set('shoeD', [bootTop(x), x.ease, 0, 0], f);
  });
  s.anklet.forEach((x, f) => {
    // 長いブーツの筒の中では、鎖の通るすき間がないので外す
    // 石と真珠は、形が読める最小の太さを保つ
    const min = { none: 0.5, slim: 0.5, double: 0.5, rope: 0.8, diamond: 1.6, pearl: 2, bangle: 1.5 }[x.type];
    w.set('ankA', [bootTop(s.shoe[f as 0 | 1]) ? 0 : ANKLET_TYPE.indexOf(x.type), METAL.indexOf(x.metal), x.type === 'bangle' ? 0 : CHARM.indexOf(x.charm), x.height], f);
    w.set('ankB', [Math.max(min, x.thickness), x.type === 'bangle' ? Math.max(12, x.slack) : x.slack, x.count, 0], f);
  });
  s.toeRing.forEach((x, f) => {
    w.set('ringA', [...hexToLinear(x.color), x.on ? x.toe + 1 : 0], f);
    w.set('ringB', [METAL.indexOf(x.metal), x.thickness, x.position, x.gem ? 1 : 0], f);
  });
  s.nails.forEach((n, i) => {
    w.set('nailA', [...hexToLinear(n.color), n.opacity], i);
    w.set('nailB', [NAIL_FINISH.indexOf(n.finish), 0, n.rough, n.film], i);
    w.set('nailC', [...hexToLinear(n.color2), NAIL_ART.indexOf(n.art)], i);
  });
  const p = s.photo;
  p.lights.slice(0, 4).forEach((l, i) => rectLight(l).forEach((v, j) => w.set('lights', v, i * 4 + j)));
  const env = (h: string) => [...hexToLinear(h).map((v) => v * p.envPower), 0];
  w.set('envTop', env(p.envTop)); w.set('envMid', env(p.envMid)); w.set('envBot', env(p.envBot));
  w.set('bgA', [...hexToLinear(p.bg), 170]); w.set('bgB', [...hexToLinear(p.bg2), 0.5]);
  w.set('floorA', [...hexToLinear(p.floorColor), FLOOR.indexOf(p.floor)]);
  w.set('floorB', [0.02 + 0.45 * (1 - p.floorGloss) ** 1.5, 0, 0, 0]);
  const wb = kelvinToRgb(p.kelvin);
  w.set('expo', [p.exposure, 1 / wb[0], 1 / wb[1], 1 / wb[2]]);
  w.set('grade', [0, p.contrast, p.saturation, p.bloom]);
  w.set('outRes', [outW, outH, p.vignette, p.grain]);
  return w.data;
}
