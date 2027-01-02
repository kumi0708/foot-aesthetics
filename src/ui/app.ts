import './style.css';
import { BODIES, bodyOf, bodyPatch } from '../anatomy/body.ts';
import { STUDIOS, type Ctl, type Studio } from '../core/controls.ts';
import { ankletNote, ringMisfit, shoeMisfit } from '../core/fit.ts';
import { HEEL_RANGE } from '../core/look.ts';
import { applyLook, CAMERAS, LOOKS, type View } from '../core/presets.ts';
import { getPath, type Store } from '../core/store.ts';

export interface Host {
  store: Store;
  action(id: string, sides: number[]): void;
  camera(v: View): void;
  snapshot(): Promise<string>;
}
type Attrs = Record<string, unknown>;
/** 小さな要素生成関数 */
export function h<K extends keyof HTMLElementTagNameMap>(tag: K, a: Attrs = {}, ...kids: (Node | string | null)[]): HTMLElementTagNameMap[K] {
  const e = document.createElement(tag);
  for (const [k, v] of Object.entries(a)) {
    if (k.startsWith('on')) e.addEventListener(k.slice(2), v as EventListener);
    else if (k in e && k !== 'list') (e as any)[k] = v;
    else e.setAttribute(k, String(v));
  }
  e.append(...kids.filter((x): x is Node | string => x !== null));
  return e;
}
const TOES = ['親', '2', '3', '4', '小'];
const NAIL_COLORS = ['#b3202e', '#6e0f1f', '#d9a3a0', '#f1c9bd', '#c7455f', '#e8745e', '#2a2430', '#1f3a5f', '#d8b98c', '#f4eee6'];
const SLOTS = 'foot-aesthetics.presets';

/** スマホ用の画面構成にする条件。横向きの電話も含める */
const PHONE = matchMedia('(max-width: 820px), (max-height: 520px) and (pointer: coarse)');
/** スマホの画面下に常に並べる動作 */
const MOVES: [string, string][] = [['stand', 'モデル立ち'], ['walk', '歩く'], ['sit', '座る'], ['seiza', '正座'], ['hugKnees', '体育座り'], ['weightShift', '重心移動'], ['heelRaise', 'かかと上げ'], ['pointe', 'バレエ風'], ['ankleCircle', '足首回し'], ['tiptoe', 'つま先立ち'], ['toeCurl', '足指の曲げ'], ['toeSpread', '足指を開く']];
/** 操作画面が覆っている幅と高さ(px)。被写体を残りの中央へ寄せるのに使う */
export function uiInsets(): { l: number; r: number; b: number } {
  if (!PHONE.matches) return { l: 172, r: 326, b: 60 };
  const ui = document.querySelector<HTMLElement>('#ui'), nav = ui?.querySelector('nav')?.offsetHeight ?? 0, open = ui?.classList.contains('sheet');
  const panel = ui?.querySelector<HTMLElement>('.panel');
  if (innerWidth > innerHeight) return { l: 0, r: open ? panel?.offsetWidth ?? 0 : 0, b: nav + (open ? 0 : ui?.querySelector<HTMLElement>('.chips')?.offsetHeight ?? 0) };
  return { l: 0, r: 0, b: nav + (open ? panel?.offsetHeight ?? 0 : ui?.querySelector<HTMLElement>('.chips')?.offsetHeight ?? 0) };
}

export class App {
  readonly root: HTMLElement;
  private panel = h('aside', { className: 'panel glass' });
  private hud = h('div', { className: 'hud' });
  private toastEl = h('div', { className: 'toast glass', role: 'status' });
  private menu = h('div', { className: 'menu glass', hidden: true });
  private undoB: HTMLButtonElement; private redoB: HTMLButtonElement; private cmpB: HTMLButtonElement; private pauseB: HTMLButtonElement; private skirtB: HTMLButtonElement;
  private navs: HTMLButtonElement[] = [];
  private cur: Studio = STUDIOS[0]!;
  private sides = [0, 1];
  private toes = Array.from({ length: 10 }, (_, i) => i);
  private syncs: (() => void)[] = [];
  private toastT = 0;
  constructor(private host: Host) {
    this.root = document.querySelector('#ui')!;
    const b = (label: string, f: () => void, title = '') => h('button', { type: 'button', onclick: f, title }, label);
    const st = host.store;
    this.undoB = b('元に戻す', () => st.undo(), '⌘Z / Ctrl+Z'); this.redoB = b('やり直す', () => st.redo(), '⇧⌘Z / Ctrl+Y');
    this.cmpB = b('前後を比較', () => void this.compare(), '今の画を残し、変更後と並べる'); this.pauseB = b('一時停止', () => st.set('motion.paused', !st.state.motion.paused), 'スペースキー');
    this.skirtB = b('スカート', () => st.set('wear.skirt', !st.state.wear.skirt), 'スカートを着る / 脱ぐ');
    const nav = h('nav', { className: 'glass', role: 'tablist', 'aria-label': 'スタジオ' });
    for (const s of STUDIOS) {
      const n = h('button', { type: 'button', role: 'tab', onclick: () => { const open = this.root.classList.contains('sheet'); if (PHONE.matches && open && this.cur === s) this.sheet(false); else { this.open(s); this.sheet(true); } } }, h('span', {}, s.name), h('small', {}, s.ja));
      this.navs.push(n); nav.append(n);
    }
    this.root.append(
      h('div', { className: 'brand' }, h('h1', {}, 'Foot Aesthetics'), this.hud), nav, this.panel, this.menu,
      h('div', { className: 'bar glass', role: 'toolbar', 'aria-label': '操作' }, this.undoB, this.redoB, h('i'), this.pauseB, this.skirtB, this.cmpB, b('プリセット', () => this.presets()), h('i'), b('保存', () => host.action('shot', []), '画面サイズの画像'), b('4K', () => host.action('shot4k', []), '3840×2160の画像'), b('画面のみ', () => this.hide(true), 'Hキーで切り替え'), b('全て初期化', () => { st.reset(); this.toast('初期設定に戻しました。元に戻すで取り消せます'); })),
      this.chips, this.quick(b), this.toastEl,
    );
    this.swipe();
    st.subscribe(() => this.sync());
    addEventListener('keydown', (e) => this.key(e));
    addEventListener('pointerdown', (e) => { if (!this.menu.hidden && !this.menu.contains(e.target as Node) && !(e.target as HTMLElement).closest('.bar')) this.menu.hidden = true; });
    this.open(STUDIOS[8]!);
  }
  /** スマホの設定シートを開閉する。パソコンの画面では見た目に影響しない */
  private sheet(open: boolean) {
    this.root.classList.toggle('sheet', open); this.root.classList.remove('more'); this.panel.style.transform = ''; this.sync();
    if (open && PHONE.matches) this.navs[STUDIOS.indexOf(this.cur)]?.scrollIntoView({ inline: 'center', block: 'nearest', behavior: 'smooth' });
  }
  private chips = h('div', { className: 'chips', role: 'group', 'aria-label': '動き' }, ...MOVES.map(([id, label]) => h('button', { type: 'button', className: 'glass', value: id, onclick: () => { this.host.store.set('motion.mode', id); if (this.host.store.state.motion.paused) this.host.store.set('motion.paused', false); } }, label)));
  private playB!: HTMLButtonElement;
  /** スマホの右上に置く、よく使う操作 */
  private quick(b: (label: string, f: () => void, title?: string) => HTMLButtonElement) {
    this.playB = b('停止', () => this.pauseB.click());
    const more = b('メニュー', () => this.root.classList.toggle('more'));
    // 一覧から選んだら閉じる。外側を押した時も閉じる
    addEventListener('click', (e) => { if (e.target !== more) this.root.classList.remove('more'); });
    // 画面のみの表示は、画面を軽く押すと戻る
    let at: [number, number] = [0, 0];
    document.querySelector('#view')!.addEventListener('pointerdown', (e) => { at = [(e as PointerEvent).clientX, (e as PointerEvent).clientY]; });
    document.querySelector('#view')!.addEventListener('click', (e) => { const p = e as MouseEvent; if (PHONE.matches && this.root.classList.contains('hidden') && Math.hypot(p.clientX - at[0], p.clientY - at[1]) < 8) this.hide(false); });
    return h('div', { className: 'quick' }, this.playB, b('保存', () => this.host.action('shot', [])), more);
  }
  /** シートの見出しを下へ引くと閉じる */
  private swipe() {
    let y0 = -1;
    this.panel.addEventListener('pointerdown', (e) => { const t = e.target as HTMLElement; if (PHONE.matches && innerWidth <= innerHeight && t.closest('header') && !t.closest('button')) { y0 = e.clientY; this.panel.setPointerCapture(e.pointerId); } });
    this.panel.addEventListener('pointermove', (e) => { if (y0 >= 0) this.panel.style.transform = `translateY(${Math.max(0, e.clientY - y0)}px)`; });
    const end = (e: PointerEvent) => { if (y0 < 0) return; const d = e.clientY - y0; y0 = -1; if (d > 60) this.sheet(false); else this.panel.style.transform = ''; };
    this.panel.addEventListener('pointerup', end); this.panel.addEventListener('pointercancel', end);
  }
  private key(e: KeyboardEvent) {
    const t = e.target as HTMLElement;
    const typing = t.matches('input[type=text], input:not([type]), select');
    if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === 'z' && !typing) { e.preventDefault(); e.shiftKey ? this.host.store.redo() : this.host.store.undo(); return; }
    if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === 'y' && !typing) { e.preventDefault(); this.host.store.redo(); return; }
    if (typing || e.metaKey || e.ctrlKey || e.altKey) return;
    if (e.key === 'h' || e.key === 'H') this.hide(!this.root.classList.contains('hidden'));
    if (e.key === 'Escape') { this.menu.hidden = true; this.hide(false); this.host.action('stop', []); }
    if (e.key === ' ' && !t.matches('button, input')) { e.preventDefault(); this.pauseB.click(); }
  }
  hide(on: boolean) {
    this.root.classList.toggle('hidden', on);
    if (on) (document.activeElement as HTMLElement | null)?.blur();
  }
  toast(m: string) {
    this.toastEl.textContent = m; this.toastEl.classList.add('on');
    clearTimeout(this.toastT); this.toastT = window.setTimeout(() => this.toastEl.classList.remove('on'), 3400);
  }
  setHud(lines: { text: string; warn?: boolean }[]) { this.hud.replaceChildren(...lines.map((l) => h('div', { className: l.warn ? 'warn' : '' }, l.text))); }

  open(s: Studio) {
    this.cur = s; this.syncs = [];
    this.navs.forEach((n, i) => n.setAttribute('aria-selected', String(STUDIOS[i] === s)));
    const head = h('header', {}, h('h2', {}, s.name, h('small', {}, s.ja)), h('button', { type: 'button', className: 'close', 'aria-label': '設定を閉じる', onclick: () => this.sheet(false) }, '閉じる'));
    if (s.side) {
      const seg = h('div', { className: 'seg', role: 'group', 'aria-label': '対象の足' });
      ([['両足', [0, 1]], ['右足', [0]], ['左足', [1]]] as const).forEach(([l, v]) => seg.append(h('button', { type: 'button', 'aria-pressed': String(this.sides.join() === v.join()), onclick: () => { this.sides = [...v]; this.open(s); } }, l)));
      head.append(seg);
    }
    const box = h('div', { className: 'ctls' });
    let acts: HTMLElement | null = null;
    for (const c of s.ctls) {
      if (c.k === 'action') {
        acts ??= box.appendChild(h('div', { className: 'acts' }));
        acts.append(h('button', { type: 'button', className: 'btn', onclick: () => this.host.action(c.id, this.sides) }, c.label));
        continue;
      }
      acts = null; box.append(this.control(c));
    }
    this.panel.replaceChildren(head, box);
    this.sync();
  }
  private paths(p: string) {
    if (p.includes('$')) return this.sides.map((f) => p.replace('$', String(f)));
    if (p.includes('#')) return this.toes.map((i) => p.replace('#', String(i)));
    return [p];
  }
  private sync() {
    const st = this.host.store;
    this.undoB.disabled = !st.canUndo; this.redoB.disabled = !st.canRedo;
    this.skirtB.setAttribute('aria-pressed', String(st.state.wear.skirt)); this.pauseB.setAttribute('aria-pressed', String(st.state.motion.paused)); this.playB.textContent = st.state.motion.paused ? '再生' : '停止';
    for (const c of this.chips.children) c.setAttribute('aria-pressed', String((c as HTMLButtonElement).value === st.state.motion.mode));
    for (const f of this.syncs) f();
  }
  private control(c: Ctl): HTMLElement {
    const st = this.host.store;
    if (c.k === 'head') return h('h3', {}, c.label);
    if (c.k === 'info') return this.info(c.id);
    if (c.k === 'action') return h('span');
    const id = `c-${c.path.replace(/[^a-z0-9]/gi, '-')}`;
    const get = () => getPath(st.state, this.paths(c.path)[0]!);
    const set = (v: unknown) => st.set(this.paths(c.path), v);
    const row = h('div', { className: 'row' }, h('label', { htmlFor: id }, c.label));
    if (c.k === 'range') {
      const out = h('output'); const i = h('input', { type: 'range', id, min: c.min, max: c.max, step: c.step, oninput: () => set(Number(i.value)), ondblclick: () => {} });
      const dig = c.step >= 1 ? 0 : c.step >= 0.1 ? 1 : c.step >= 0.01 ? 2 : 3;
      row.append(out, i);
      this.syncs.push(() => {
        const v = get() as number;
        if (document.activeElement !== i || Math.abs(Number(i.value) - v) > c.step) i.value = String(v);
        i.style.setProperty('--p', `${((v - c.min) / (c.max - c.min)) * 100}%`); out.textContent = c.unit === 'f/' ? `f/${v.toFixed(dig)}` : `${v.toFixed(dig)}${c.unit ? ` ${c.unit}` : ''}`;
      });
    } else if (c.k === 'select') {
      const num = typeof get() === 'number';
      const i = h('select', { id, onchange: () => set(num ? Number(i.value) : i.value) }, ...c.options.map(([v, l]) => h('option', { value: v }, l)));
      row.append(i); this.syncs.push(() => { i.value = String(get()); });
    } else if (c.k === 'color') {
      const i = h('input', { type: 'color', id, oninput: () => set(i.value) });
      const t = h('input', { type: 'text', 'aria-label': `${c.label}（HEX または R,G,B）`, onchange: () => {
        const rgb = t.value.match(/^\s*(\d{1,3})[\s,]+(\d{1,3})[\s,]+(\d{1,3})\s*$/);
        const hex = rgb ? `#${rgb.slice(1).map((x) => Math.min(255, Number(x)).toString(16).padStart(2, '0')).join('')}` : t.value.trim().replace(/^#?/, '#').toLowerCase();
        if (/^#[0-9a-f]{6}$/.test(hex)) set(hex); else this.toast('色は #RRGGBB か R,G,B で入力してください');
        this.sync();
      } });
      row.append(h('div', { className: 'color' }, t, i)); this.syncs.push(() => { i.value = get(); if (document.activeElement !== t) t.value = get(); });
    } else {
      const i = h('input', { type: 'checkbox', id, onchange: () => set(i.checked) });
      row.append(i); this.syncs.push(() => { i.checked = get(); });
    }
    return row;
  }
  private info(id: string): HTMLElement {
    const st = this.host.store;
    if (id === 'toes') {
      const box = h('div'); const all = Array.from({ length: 10 }, (_, i) => i);
      const draw = () => {
        box.replaceChildren(
          h('div', { className: 'seg', role: 'group', 'aria-label': '塗る爪' }, ...([['全ての爪', all], ['右足', all.slice(0, 5)], ['左足', all.slice(5)]] as const).map(([l, v]) => h('button', { type: 'button', 'aria-pressed': String(this.toes.join() === v.join()), onclick: () => { this.toes = [...v]; this.sync(); } }, l))),
          ...[0, 5].map((o) => h('div', { className: 'toes', role: 'group', 'aria-label': o ? '左足' : '右足' }, ...TOES.map((l, i) => h('button', { type: 'button', 'aria-pressed': String(this.toes.includes(o + i)), title: `${o ? '左' : '右'}足 第${i + 1}趾`, style: `background:${['none', 'clear'].includes(st.state.nails[o + i]!.finish) ? '#c99a8a' : st.state.nails[o + i]!.color}`, onclick: () => { this.toes = [o + i]; this.sync(); } }, l)))),
        );
      };
      this.syncs.push(draw); return box;
    }
    if (id === 'nailColors') return h('div', { className: 'sw' }, ...NAIL_COLORS.map((c) => h('button', { type: 'button', 'aria-label': `色 ${c}`, style: `background:${c}`, onclick: () => st.set(this.paths('nails.#.color'), c) })));
    if (id === 'looks') return h('div', { className: 'looks' }, ...LOOKS.map((l) => h('button', { type: 'button', onclick: () => { st.replace(applyLook(st.state, l.id)); this.host.camera(l.view); this.toast(`${l.name} を適用しました`); } }, h('span', {}, l.name), h('small', {}, l.ja))));
    if (id === 'bodies') {
      const box = h('div', { className: 'cams', role: 'group', 'aria-label': '体型' });
      for (const b of BODIES) box.append(h('button', { type: 'button', className: 'btn', value: b.id, onclick: () => { const s = structuredClone(st.state); Object.assign(s.anatomy, bodyPatch(b.id)); st.replace(s); } }, b.name));
      this.syncs.push(() => { const on = bodyOf(st.state.anatomy); for (const b of box.children) b.setAttribute('aria-pressed', String((b as HTMLButtonElement).value === on)); });
      return box;
    }
    if (id === 'cameras') return h('div', { className: 'cams' }, ...CAMERAS.map((c) => h('button', { type: 'button', className: 'btn', onclick: () => this.host.camera(c.view) }, c.name)));
    const n = h('p', { className: 'note' });
    if (id === 'grab') n.textContent = 'Shift を押しながら足をドラッグすると、つまんで力を加えられます。タッチ操作では長押ししてから動かします。';
    if (id === 'physics') { n.id = 'physics-note'; }
    if (id === 'shoe') this.syncs.push(() => {
      const s = st.state.shoe[this.sides[0] as 0 | 1]; const [lo, hi] = HEEL_RANGE[s.type]; const bad = shoeMisfit(s);
      n.className = bad ? 'note warn' : 'note';
      n.textContent = bad ? `装着できません。${bad}` : s.type === 'none' ? '' : s.heel < lo || s.heel > hi ? `この靴のヒールは ${lo}〜${hi}cm に制限されます` : '';
    });
    if (id === 'anklet') this.syncs.push(() => { n.textContent = ankletNote(st.state.anklet[this.sides[0] as 0 | 1], st.state.shoe[this.sides[0] as 0 | 1]) ?? ''; });
    if (id === 'ring') this.syncs.push(() => { const m = ringMisfit(st.state.toeRing[this.sides[0] as 0 | 1]); n.className = 'note warn'; n.textContent = m ? `装着に適しません。${m}` : ''; });
    return n;
  }

  // --- 比較 ---
  private async compare() {
    const old = document.querySelector('#compare');
    if (old) { old.remove(); this.cmpB.setAttribute('aria-pressed', 'false'); return; }
    const img = h('img', { src: await this.host.snapshot(), alt: '比較元' });
    const grip = h('div', { className: 'grip', role: 'slider', tabIndex: 0, 'aria-label': '比較の境界', 'aria-valuemin': 0, 'aria-valuemax': 100, 'aria-valuenow': 50 }, h('b', { className: 'a' }, '比較元'), h('b', { className: 'c' }, '現在'));
    const box = h('div', { id: 'compare' }, img, grip); let x = 50;
    const put = (v: number) => { x = Math.min(96, Math.max(4, v)); box.style.setProperty('--x', `${x}%`); grip.setAttribute('aria-valuenow', String(Math.round(x))); };
    put(42);
    grip.addEventListener('pointerdown', (e) => { grip.setPointerCapture(e.pointerId); e.preventDefault(); });
    grip.addEventListener('pointermove', (e) => { if (grip.hasPointerCapture(e.pointerId)) put((e.clientX / innerWidth) * 100); });
    grip.addEventListener('keydown', (e) => { if (e.key === 'ArrowLeft') put(x - 2); if (e.key === 'ArrowRight') put(x + 2); });
    this.root.before(box); this.cmpB.setAttribute('aria-pressed', 'true');
    this.toast('今の画を比較元にしました。設定を変えて境界を動かしてください');
  }

  // --- プリセットの保存と読込 ---
  private slots(): Record<string, string> { try { return JSON.parse(localStorage.getItem(SLOTS) ?? '{}'); } catch { return {}; } }
  private saveSlots(o: Record<string, string>) { try { localStorage.setItem(SLOTS, JSON.stringify(o)); return true; } catch { this.toast('ブラウザーに保存できませんでした。ファイルへの書き出しを使ってください'); return false; } }
  private presets() {
    if (!this.menu.hidden) { this.menu.hidden = true; return; }
    const st = this.host.store;
    const draw = () => {
      const o = this.slots(); const name = h('input', { placeholder: '名前', 'aria-label': 'プリセットの名前', maxLength: 40 });
      const add = () => { const n = name.value.trim(); if (!n) { name.focus(); return; } o[n] = st.toJSON(); if (this.saveSlots(o)) { this.toast(`「${n}」を保存しました`); draw(); } };
      const file = h('input', { type: 'file', accept: 'application/json,.json', hidden: true, onchange: async () => {
        const f = file.files?.[0]; if (!f) return;
        try { st.load(await f.text()); this.toast('設定を読み込みました'); this.menu.hidden = true; } catch (e) { this.toast(e instanceof SyntaxError ? '設定ファイルを読み取れません' : (e as Error).message); }
        file.value = '';
      } });
      this.menu.replaceChildren(
        h('h3', {}, 'プリセット'),
        ...Object.keys(o).map((k) => h('div', { className: 'slot' }, h('span', {}, k), h('button', { type: 'button', className: 'btn', onclick: () => { try { st.load(o[k]!); this.toast(`「${k}」を読み込みました`); this.menu.hidden = true; } catch { this.toast('この設定は壊れています'); } } }, '読込'), h('button', { type: 'button', className: 'btn', onclick: () => { delete o[k]; this.saveSlots(o); draw(); } }, '削除'))),
        h('div', { className: 'acts' }, name, h('button', { type: 'button', className: 'btn', onclick: add }, '今の設定を保存')),
        h('div', { className: 'acts' }, h('button', { type: 'button', className: 'btn', onclick: () => download(new Blob([st.toJSON()], { type: 'application/json' }), 'foot-aesthetics.json') }, 'JSONに書き出す'), h('button', { type: 'button', className: 'btn', onclick: () => file.click() }, 'JSONを読み込む'), file),
      );
    };
    draw(); this.menu.hidden = false;
  }
}
export function download(b: Blob, name: string) {
  const a = h('a', { href: URL.createObjectURL(b), download: name }); a.click();
  setTimeout(() => URL.revokeObjectURL(a.href), 10000);
}
