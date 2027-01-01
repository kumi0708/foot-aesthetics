import { bootTop } from './look.ts';
import type { Anklet, Shoe, State, ToeRing } from './state.ts';

/** 靴のサイズが足に合わないときの理由。合っていれば null */
export function shoeMisfit(s: Shoe): string | null {
  if (s.type === 'none') return null;
  if (s.size < 0.95) return '靴が小さく、踵が収まりません';
  if (s.size > 1.07) return '靴が大きく、足が固定されません';
  if (s.width < 0.93) return '靴幅が狭く、前足部が収まりません';
  return null;
}
/** トゥリングの不適合。合っていれば null */
export function ringMisfit(r: ToeRing): string | null {
  if (!r.on) return null;
  if (r.position > 0.72) return '関節に掛かる位置です。付け根側へ寄せてください';
  if (r.toe > 0 && r.thickness > 2.4) return 'この指には太すぎ、隣の指に当たります';
  return null;
}
export function ankletNote(a: Anklet, s?: Shoe): string | null {
  if (a.type === 'none') return null;
  if (s && bootTop(s)) return '長いブーツを履いている間は、筒の中に隠れるため外しています';
  if (a.type === 'bangle' && a.slack < 12) return 'バングルは足を通すため、ゆとりを12mm以上に補正しています';
  const min = { slim: 0.5, double: 0.5, rope: 0.8, diamond: 1.6, pearl: 2, bangle: 1.5 }[a.type];
  if (a.thickness < min) return `この形では太さを${min}mm以上に補正しています`;
  return null;
}
export function warnings(s: State): string[] {
  const side = ['右足', '左足'];
  return [0, 1].flatMap((f) => [shoeMisfit(s.shoe[f as 0 | 1]), ringMisfit(s.toeRing[f as 0 | 1])].filter((x): x is string => !!x).map((x) => `${side[f]}: ${x}`));
}
