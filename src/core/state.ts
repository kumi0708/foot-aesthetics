import type { AnatomyParams } from '../anatomy/shape.ts';
import { FLESH } from '../anatomy/body.ts';

/** 足の添字は 0 = 右足, 1 = 左足。色はすべて #rrggbb。 */
export type Pair<T> = [T, T];

export const NAIL_FINISH = ['none', 'clear', 'gloss', 'matte', 'gel', 'pearl', 'metallic', 'glitter', 'french'] as const;
export const NAIL_ART = ['none', 'gradient', 'stripe', 'dots', 'marble', 'flower'] as const;
export const TEXTILE_TYPE = ['none', 'stocking', 'tights'] as const;
export const TEXTILE_BACK = ['none', 'seam', 'cuban'] as const;
export const TEXTILE_TOE = ['sheer', 'reinforced'] as const;
export const TEXTILE_PATTERN = ['plain', 'fishnet', 'dots', 'lace'] as const;
export const SHOE_TYPE = ['none', 'stiletto', 'pumps', 'heelSandal', 'openToe', 'ballet', 'sneaker', 'bootie', 'wedge', 'clearHeel', 'flatSandal', 'midBoot', 'kneeBoot', 'ridingBoot', 'laceBoot', 'westernBoot', 'slouchBoot', 'overKnee', 'thighBoot', 'heelBoot'] as const;
export const SHOE_MATERIAL = ['enamel', 'leather', 'suede', 'satin', 'resin', 'metallic', 'rubber'] as const;
export const ANKLET_TYPE = ['none', 'slim', 'double', 'rope', 'diamond', 'pearl', 'bangle'] as const;
export const METAL = ['gold', 'silver', 'rose', 'platinum', 'black'] as const;
export const CHARM = ['none', 'heart', 'star', 'moon', 'gem', 'butterfly'] as const;
export const FLOOR = ['marble', 'wood', 'glass', 'cloth', 'paper'] as const;
export const MOTION = ['stand', 'tiptoe', 'heelRaise', 'ankleCircle', 'toeCurl', 'toeSpread', 'walk', 'weightShift', 'pointe', 'manual', 'neutral', 'sit', 'seiza', 'hugKnees'] as const;

export interface Nail { finish: (typeof NAIL_FINISH)[number]; color: string; color2: string; art: (typeof NAIL_ART)[number]; opacity: number; film: number; rough: number }
export interface Textile {
  type: (typeof TEXTILE_TYPE)[number]; pattern: (typeof TEXTILE_PATTERN)[number]; color: string;
  /** 後ろの縫い目とかかとの当て布 */
  back: (typeof TEXTILE_BACK)[number];
  toe: (typeof TEXTILE_TOE)[number];
  denier: number; transmission: number; fiber: number; density: number; gloss: number; stretch: number; friction: number;
}
export interface Shoe {
  type: (typeof SHOE_TYPE)[number]; material: (typeof SHOE_MATERIAL)[number]; color: string;
  heel: number; heelWidth: number; width: number; size: number; toe: number; strap: number;
  /** 長いブーツの丈の調整(cm)と、筒のゆとり */
  shaft: number; ease: number;
}
export interface Anklet {
  type: (typeof ANKLET_TYPE)[number]; metal: (typeof METAL)[number]; charm: (typeof CHARM)[number];
  height: number; thickness: number; slack: number; count: number;
}
export interface ToeRing { on: boolean; toe: number; metal: (typeof METAL)[number]; color: string; gem: boolean; thickness: number; position: number }

export interface LightDef { az: number; el: number; dist: number; w: number; h: number; power: number; kelvin: number }

export interface State {
  anatomy: AnatomyParams & { asymmetry: number };
  skin: { melanin: number; hemoglobin: number; blush: number; sss: number; rough: number; oil: number; pore: number; wrinkle: number; vein: number };
  nails: Nail[];
  nailShape: { length: number; round: number; thickness: number; cuticle: number };
  textile: Pair<Textile>;
  shoe: Pair<Shoe>;
  anklet: Pair<Anklet>;
  toeRing: Pair<ToeRing>;
  physics: { gravity: number; load: number; tissue: number; muscle: number; damping: number; friction: number; substeps: number; iterations: number };
  motion: { mode: (typeof MOTION)[number]; amount: number; speed: number; timeScale: number; paused: boolean; ankle: number; toeFlex: number; toeSpread: number; heel: number; shift: number };
  photo: {
    lights: LightDef[]; envTop: string; envMid: string; envBot: string; envPower: number;
    bg: string; bg2: string; floor: (typeof FLOOR)[number]; floorColor: string; floorGloss: number;
    exposure: number; kelvin: number; fstop: number; focus: number; bloom: number; contrast: number; saturation: number; vignette: number; grain: number;
  };
  stance: { gap: number; yaw: number; stagger: number };
  /** 太ももの上を覆う服 */
  wear: { skirt: boolean };
}

const nail = (): Nail => ({ finish: 'gel', color: '#b3202e', color2: '#f3d9c8', art: 'none', opacity: 0.95, film: 1, rough: 0.1 });
const textile = (): Textile => ({ type: 'none', pattern: 'plain', back: 'none', toe: 'sheer', color: '#0d0c0e', denier: 20, transmission: 0.6, fiber: 0.5, density: 0.6, gloss: 0.42, stretch: 0.6, friction: 0.4 });
const shoe = (): Shoe => ({ type: 'none', material: 'enamel', color: '#0c0b0d', heel: 9, heelWidth: 1, width: 1, size: 1, toe: 0.6, strap: 0.5, shaft: 0, ease: 0.3 });
const anklet = (): Anklet => ({ type: 'none', metal: 'gold', charm: 'none', height: 10.6, thickness: 1.2, slack: 10, count: 1 });
const ring = (): ToeRing => ({ on: false, toe: 1, metal: 'gold', color: '#dfe9ff', gem: false, thickness: 1.4, position: 0.45 });

export function defaultState(): State {
  return {
    anatomy: { length: 23.5, width: 1, ankle: 1, arch: 1, toeLength: 1, secondToe: 1, heelRound: 1, toeSpread: 0, tendon: 1.3, asymmetry: 0, ...FLESH },
    skin: { melanin: 0.27, hemoglobin: 0.42, blush: 1, sss: 1, rough: 0.42, oil: 0.68, pore: 1, wrinkle: 1, vein: 0.6 },
    nails: Array.from({ length: 10 }, nail),
    nailShape: { length: 0.12, round: 0.5, thickness: 1, cuticle: 0.5 },
    textile: [textile(), textile()], shoe: [shoe(), shoe()], anklet: [anklet(), anklet()], toeRing: [ring(), ring()],
    physics: { gravity: 9.81, load: 0.5, tissue: 0.5, muscle: 0.6, damping: 0.5, friction: 0.6, substeps: 6, iterations: 4 },
    motion: { mode: 'stand', amount: 0.7, speed: 1, timeScale: 1, paused: false, ankle: 0, toeFlex: 0, toeSpread: 0, heel: 0, shift: 0 },
    photo: {
      lights: [
        { az: 16, el: 34, dist: 110, w: 44, h: 80, power: 28, kelvin: 4900 },
        { az: -92, el: 16, dist: 120, w: 40, h: 80, power: 5.5, kelvin: 5600 },
        { az: -165, el: 36, dist: 110, w: 50, h: 60, power: 31, kelvin: 6000 },
        { az: 138, el: 46, dist: 120, w: 84, h: 52, power: 9, kelvin: 5700 },
      ],
      envTop: '#cfd6e2', envMid: '#9a9a9c', envBot: '#8f8078', envPower: 0.1,
      bg: '#86858a', bg2: '#201f23', floor: 'marble', floorColor: '#a39e9a', floorGloss: 0.4,
      exposure: 1.95, kelvin: 6500, fstop: 11, focus: 0, bloom: 0.05, contrast: 1.95, saturation: 1.15, vignette: 0.25, grain: 0.008,
    },
    stance: { gap: 9.4, yaw: 8, stagger: 0 },
    wear: { skirt: false },
  };
}
