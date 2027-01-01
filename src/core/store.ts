import { RULES, ruleKey } from './controls.ts';
import { defaultState, FLOOR, type State } from './state.ts';

type Json = Record<string, unknown> | unknown[];
export const getPath = (o: unknown, p: string): any => p.split('.').reduce<any>((a, k) => a?.[k], o);
export function setPath(o: unknown, p: string, v: unknown) {
  const ks = p.split('.'); const last = ks.pop()!;
  const t = ks.reduce<any>((a, k) => a[k], o);
  t[last] = v;
}
/** 部分的な設定を重ねる。配列は要素ごとに合成する */
export function merge<T>(a: T, b: unknown): T {
  for (const k in b as object) {
    const x = (b as any)[k];
    if (x && typeof x === 'object' && (a as any)[k]) merge((a as any)[k], x); else (a as any)[k] = x;
  }
  return a;
}
/**
 * 外部から読み込んだ設定を検査する。未知の項目は捨て、型違い・範囲外・選択肢外は既定値か端の値へ直す。
 */
export function sanitize(input: unknown): State {
  // 以前の版では「足首の太さ」がひざ下全体に効いていた。同じ見た目になるよう、ふくらはぎとひざ下へ写す
  const old = (input as any)?.anatomy;
  if (old && typeof old.ankle === 'number' && old.calf === undefined) input = { ...(input as object), anatomy: { ...old, calf: old.ankle, knee: old.ankle } };
  const walk = (d: any, v: any, path: string): any => {
    if (Array.isArray(d)) return d.map((x, i) => walk(x, Array.isArray(v) ? v[i] : undefined, `${path}.${i}`));
    if (d && typeof d === 'object') return Object.fromEntries(Object.keys(d).map((k) => [k, walk(d[k], v && typeof v === 'object' && Object.hasOwn(v, k) ? v[k] : undefined, path ? `${path}.${k}` : k)]));
    if (typeof v !== typeof d) return d;
    const c = RULES.get(ruleKey(path));
    if (typeof d === 'number') {
      if (!Number.isFinite(v)) return d;
      if (c?.k === 'range') return Math.min(c.max, Math.max(c.min, v));
      if (c?.k === 'select') return c.options.some(([o]) => o === String(v)) ? v : d;
      return Math.min(1e4, Math.max(-1e4, v));
    }
    if (typeof d === 'string') {
      if (d.startsWith('#')) return /^#[0-9a-f]{6}$/i.test(v) ? v.toLowerCase() : d;
      if (c?.k === 'select') return c.options.some(([o]) => o === v) ? v : d;
      return path === 'photo.floor' ? (FLOOR.includes(v) ? v : d) : d;
    }
    return v;
  };
  return walk(defaultState(), input, '');
}

/** 設定の保持と取り消し履歴。連続した同じ項目の変更は1手にまとめる */
export class Store {
  state: State = defaultState();
  private past: string[] = [];
  private future: string[] = [];
  private lastKey = '';
  private lastTime = 0;
  private subs: ((s: State) => void)[] = [];
  subscribe(f: (s: State) => void) { this.subs.push(f); }
  private emit() { for (const f of this.subs) f(this.state); }
  private push(key: string) {
    const now = Date.now();
    if (key !== this.lastKey || now - this.lastTime > 900) { this.past.push(JSON.stringify(this.state)); if (this.past.length > 200) this.past.shift(); }
    this.future = []; this.lastKey = key; this.lastTime = now;
  }
  set(paths: string | string[], v: unknown) {
    const ps = Array.isArray(paths) ? paths : [paths];
    if (ps.every((p) => getPath(this.state, p) === v)) return;
    this.push(ps.join());
    for (const p of ps) setPath(this.state, p, v);
    this.emit();
  }
  replace(s: State) { this.push(`replace${Math.random()}`); this.state = s; this.emit(); }
  get canUndo() { return this.past.length > 0; }
  get canRedo() { return this.future.length > 0; }
  undo() { const p = this.past.pop(); if (!p) return; this.future.push(JSON.stringify(this.state)); this.state = JSON.parse(p); this.lastKey = ''; this.emit(); }
  redo() { const p = this.future.pop(); if (!p) return; this.past.push(JSON.stringify(this.state)); this.state = JSON.parse(p); this.lastKey = ''; this.emit(); }
  reset() { this.replace(defaultState()); }
  toJSON() { return JSON.stringify({ app: 'foot-aesthetics', version: 1, state: this.state }, null, 2); }
  load(text: string) {
    const j = JSON.parse(text) as Json as any;
    if (!j || typeof j !== 'object' || j.app !== 'foot-aesthetics' || typeof j.state !== 'object') throw new Error('このアプリの設定ファイルではありません');
    this.replace(sanitize(j.state));
  }
}
