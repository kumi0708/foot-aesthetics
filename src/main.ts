import { OrbitControls } from 'three/addons/controls/OrbitControls.js';
import { Vector3 } from 'three';
import { Engine } from './gpu/engine.ts';
import { DT } from './gpu/physics.ts';
import { Store } from './core/store.ts';
import { isSeat } from './core/sit.ts';
import { HERO, pathAt, SELF_VIEW, viewFor, type View } from './core/presets.ts';
import { warnings } from './core/fit.ts';
import { App, download, h, uiInsets } from './ui/app.ts';

const q = new URLSearchParams(location.search);
const canvas = document.querySelector<HTMLCanvasElement>('#view')!;
const gate = document.body.appendChild(h('div', { className: 'gate' }, h('h1', {}, 'Foot Aesthetics'), h('p', { role: 'status' }, '造形と光を準備しています')));

function fail(title: string, body: string, list: string[] = []) {
  gate.replaceChildren(h('h1', {}, title), h('p', {}, body), h('ul', {}, ...list.map((x) => h('li', {}, x))));
}
const UNSUPPORTED = ['Chrome または Edge 113 以降（Windows / macOS / ChromeOS）', 'Android 12 以降の Chrome 121 以降', 'macOS 26・iOS 26 以降の Safari', '対応ブラウザーでも表示できない場合は、設定でハードウェアアクセラレーションを有効にし、グラフィックスドライバーを更新してください'];

async function start() {
  if (!navigator.gpu) { fail('WebGPU が必要です', 'このブラウザーは WebGPU に対応していないため、表示できません。次の環境で開いてください。', UNSUPPORTED); return; }
  const engine = new Engine(canvas);
  const bar = h('progress', { max: 1, value: 0 });
  if (engine.plain) gate.append(h('p', {}, 'はじめて開くときは、準備に1〜2分ほどかかります。次からはすぐに始まります。'), bar);
  try { await engine.init((x) => { bar.value = x; }); } catch (e) {
    const m = String((e as Error).message);
    if (m === 'WEBGPU_UNAVAILABLE') fail('GPU を利用できません', 'WebGPU には対応していますが、利用できる GPU が見つかりませんでした。', UNSUPPORTED);
    else if (m === 'WEBGPU_LIMITS') fail('GPU の機能が足りません', 'この GPU は、描画に必要な数のバッファやテクスチャを同時に扱えません。別の端末で開いてください。');
    else { fail('準備に失敗しました', `描画の初期化中に問題が起きました。ページを再読み込みしてください。（${m.slice(0, 160)}）`); console.error(e); }
    return;
  }
  const store = new Store();
  const cam = engine.camera;
  const controls = new OrbitControls(cam, canvas);
  const FAR = 260;   // カメラが離れられる距離の上限(cm)
  Object.assign(controls, { target: engine.target, enableDamping: true, dampingFactor: 0.09, minDistance: 22, maxDistance: FAR, rotateSpeed: 0.55, zoomSpeed: 0.7, panSpeed: 0.6, minPolarAngle: 0.06, maxPolarAngle: Math.PI - 0.25 });
  let cine = -1, busy = false;
  // --- カメラの移動 ---
  let fly: { a: View; v: View; t: number; d: number } | null = null;
  // 操作画面に隠れない範囲の中央へ被写体を寄せる。シートの開閉に合わせて、なめらかに寄り引きする
  type Inset = { l: number; r: number; b: number };
  const inset = (): Inset => (cine >= 0 || busy || document.querySelector('#ui')?.classList.contains('hidden') ? { l: 0, r: 0, b: 0 } : uiInsets());
  const mg: Inset = { l: 0, r: 0, b: 0 }; let size = '';
  const offset = () => { if (mg.l + mg.r + mg.b < 0.5) cam.clearViewOffset(); else cam.setViewOffset(innerWidth, innerHeight, (mg.r - mg.l) / 2, mg.b / 2, innerWidth, innerHeight); };
  const curView = (): View => [...cam.position.toArray(), ...engine.target.toArray(), cam.fov] as View;
  // 今の構図。視点を手で動かしたら null にして、その後は距離だけを画面に合わせる
  let scene: View | null = HERO, fitK = 1;
  // 縦長の画面では、横幅に被写体が収まるまで引く
  let out: [number, number] | null = null;   // 画像を書き出す間だけ、その大きさで構図を決める
  const fit = (wide = 1.42) => { const [W, H] = out ?? [innerWidth, innerHeight]; return Math.max(1, wide / Math.max((W - mg.l - mg.r) / (H - mg.b), 0.3)) * (H / (H - mg.b)); };
  // 靴を脱いで後ろへ下がると、構図も付いていく。脱いだ靴も画面に残るよう、下がった距離の途中までにする
  let follow: [number, number] = [0, 0], pull = 1;   // 上下, 前後, 縦長の画面で引く倍率
  const track = (dt: number) => {
    const b = engine.physics.retreat(store.state), e = 1 - Math.exp(-dt / 0.45);
    const thin = Math.min(1, Math.max(0, (1.25 - innerWidth / innerHeight) / 0.5)), q = pull + (1 + (0.24 * thin * b) / 33 - pull) * e;
    const d = [((-0.11 - 0.13 * thin) * b - follow[0]) * e, ((-0.62 + 0.20 * thin) * b - follow[1]) * e] as const; if (Math.abs(d[0]) + Math.abs(d[1]) < 1e-4) return;
    cam.position.sub(engine.target).multiplyScalar(q / pull).add(engine.target); pull = q;
    follow = [follow[0] + d[0], follow[1] + d[1]];
    for (const p of [cam.position, engine.target]) { p.y += d[0]; p.z += d[1]; }
    if (fly) { fly.a[1] += d[0]; fly.a[4] += d[0]; fly.a[2] += d[1]; fly.a[5] += d[1]; }
  };
  const place = (v: View): View => {
    const k = fit(v[7]) * pull; const dx = v[0] - v[3], dy = v[1] - v[4], dz = v[2] - v[5];
    // 脚の構図で引いた分は床の側へ広げ、脚の上端が画面の中へ入ってこないようにする
    let tall = v[7] !== undefined && v[4] > 10 ? Math.hypot(dx, dy, dz) * Math.tan((v[6] * Math.PI) / 360) * (k * (1 - mg.b / (out?.[1] ?? innerHeight)) - 1) : 0;
    // 座る姿は脚の全体が低い所に収まるので、少しだけ寄せる
    const seat = isSeat(store.state.motion.mode); if (seat) tall *= 0.3;
    // 縦長の画面では離れられる上限に届く。残りは画角を広げて、横幅に収める
    const over = seat ? Math.max(1, (Math.hypot(dx, dy, dz) * k) / FAR) : 1, fov = (Math.atan(Math.tan((v[6] * Math.PI) / 360) * over) * 360) / Math.PI;
    return [v[3] + dx * k, v[4] + dy * k + tall * 0.7 + follow[0], v[5] + dz * k + follow[1], v[3], v[4] - tall * 0.8 + follow[0], v[5] + follow[1], fov];
  };
  const putRaw = (v: View) => { cam.position.set(v[0], v[1], v[2]); engine.target.set(v[3], v[4], v[5]); cam.fov = v[6]; };
  const putView = (v: View) => putRaw(place(v));
  const camera = (v: View) => { scene = v; fly = { a: curView(), v, t: 0, d: matchMedia('(prefers-reduced-motion: reduce)').matches ? 0.01 : 1.5 }; };
  /** 画面の大きさや操作画面の開閉に合わせて構図を保つ。dt が 0 ならすぐに合わせる */
  const reframe = (dt: number) => {
    const t = inset(), e = dt ? 1 - Math.exp(-dt / 0.11) : 1; let far = 0;
    for (const k of ['l', 'r', 'b'] as const) { const d = t[k] - mg[k]; far = Math.max(far, Math.abs(d)); mg[k] = Math.abs(d) < 0.5 ? t[k] : mg[k] + d * e; }
    const now = `${innerWidth}x${innerHeight}`; if (far < 1e-3 && now === size) return; size = now;
    const k = fit(); if (!fly && cine < 0) { if (scene) putView(scene); else cam.position.sub(engine.target).multiplyScalar(k / fitK).add(engine.target); } fitK = k;
  };
  controls.addEventListener('start', () => { scene = null; });
  let own = false;   // 自分視点を選んでいる間は、動作を替えてもその姿勢の目の位置から見る
  const ownView = () => viewFor(store.state.motion.mode, true, innerWidth < innerHeight * 0.8, store.state.wear.skirt);

  // --- 内部解像度 ---
  const dprCap = Math.min(devicePixelRatio || 1, 2);
  const fixed = Number(q.get('scale')) || 0;
  // 小さな画面でも粗くならないよう、はじめの画素数をそろえる
  let moveScale = fixed || Math.min(dprCap, Math.max(0.5, Math.sqrt(3.2e5 / (innerWidth * innerHeight)))), stillScale = 1, lowRes = false, frameMs = 16;
  const layout = (still: boolean) => {
    const w = Math.max(2, Math.round(innerWidth * dprCap)), ht = Math.max(2, Math.round(innerHeight * dprCap));
    // 動いている間は表示1画素=CSS1画素を上限に、静止後は細部まで描く
    stillScale = Math.min(1, Math.sqrt(3.2e6 / (w * ht)));
    const s = still ? stillScale : Math.min(stillScale, moveScale / dprCap);
    engine.resize(w, ht, s);
    cam.aspect = w / ht;
  };
  cam.aspect = innerWidth / innerHeight;
  reframe(0); putView(HERO);

  // --- 撮影と自動撮影 ---
  let rec: MediaRecorder | null = null;
  const stopCine = () => { if (cine < 0) return; cine = -1; app.hide(false); controls.enabled = true; rec?.stop(); rec = null; app.toast('自動撮影を終えました'); };
  const blobOf = () => new Promise<Blob>((ok, ng) => canvas.toBlob((b) => (b ? ok(b) : ng(new Error('画像を作れませんでした'))), 'image/png'));
  /** 現在の構図を、指定した画素数と標本数で描き切って PNG にする */
  const render = async (w: number, ht: number, n: number, label: string) => {
    busy = true;
    const bar = h('progress', { max: n, value: 0 }); const box = h('div', { className: 'busy glass', role: 'status' }, label, bar); document.body.append(box);
    const keep = curView(), gap = { ...mg };
    try {
      // 操作画面を避けるためのずらしを外し、書き出す縦横比で構図を取り直す
      out = [w, ht]; Object.assign(mg, { l: 0, r: 0, b: 0 }); if (scene && !fly) putView(scene);
      cam.clearViewOffset(); engine.resize(w, ht, 1); cam.aspect = w / ht; engine.apply(store.state); engine.stillFrames = 0;
      for (let i = 0; i < 29 + n; i++) { engine.frame(store.state); await engine.device.queue.onSubmittedWorkDone(); bar.value = i - 28; if (i % 4 === 3) await new Promise((r) => setTimeout(r)); }
      engine.frame(store.state, { maxAccum: 1e9 });
      return await blobOf();
    } finally { box.remove(); busy = false; out = null; Object.assign(mg, gap); putRaw(keep); layout(false); engine.markDirty(); wake(0.2); }
  };
  const shot = async (big: boolean) => {
    if (busy) return;
    try {
      const b = big ? await render(3840, 2160, 72, '4Kで描いています') : await render(Math.round(innerWidth * dprCap), Math.round(innerHeight * dprCap), 64, '細部まで描いています');
      download(b, `foot-aesthetics-${big ? '4k-' : ''}${new Date().toISOString().slice(0, 19).replace(/[:T]/g, '')}.png`); app.toast('画像を保存しました');
    } catch (e) { app.toast(`保存できませんでした。${(e as Error).message}`); }
  };

  // --- 物理の起こし方。動きのない姿勢では落ち着いたら止め、静止画として積分する ---
  let awake = 4;
  const wake = (s: number) => { awake = Math.max(awake, s); };
  const cyclic = () => !['stand', 'neutral', 'tiptoe', 'manual'].includes(store.state.motion.mode);
  const donning = () => engine.physics.busy(store.state);

  const app = new App({
    store, camera: (v) => { stopCine(); own = v === SELF_VIEW.stand; camera(own ? ownView() : v); },
    snapshot: async () => { const s = store.state; engine.frame(s, { maxAccum: 1e9 }); return canvas.toDataURL('image/jpeg', 0.95); },
    action: (id, sides) => {
      if (id === 'don' || id === 'doff') {
        if (sides.every((f) => store.state.shoe[f as 0 | 1].type === 'none')) { app.toast('先に靴の種類を選んでください'); return; }
        for (const f of sides) { engine.physics.misfit[f as 0 | 1] = false; engine.physics.donTarget[f as 0 | 1] = id === 'don' ? 1 : 0; }
        if (store.state.motion.paused) store.set('motion.paused', false);
        wake(5.3);
      } else if (id === 'physicsReset' || id === 'motionReset') { engine.physics.reset(); engine.physics.time = 0; wake(4); app.toast(id === 'motionReset' ? '動作を最初から始めます' : '物理を初期状態に戻しました'); }
      else if (id === 'cinematic') { cine = 0; app.hide(true); controls.enabled = false; app.toast(''); startRec(); }
      else if (id === 'stop') stopCine();
      else if (id === 'shot') void shot(false); else if (id === 'shot4k') void shot(true);
    },
  });
  const startRec = () => {
    // 録画は対応環境だけで行い、終わったら保存する
    try {
      const type = ['video/mp4;codecs=avc1.640028', 'video/webm;codecs=vp9', 'video/webm'].find((t) => MediaRecorder.isTypeSupported(t)); if (!type) return;
      const parts: Blob[] = []; const r = new MediaRecorder(canvas.captureStream(60), { mimeType: type, videoBitsPerSecond: 1e7 });
      r.ondataavailable = (e) => parts.push(e.data); r.onstop = () => { if (cineDone) download(new Blob(parts, { type }), `foot-aesthetics.${type.includes('mp4') ? 'mp4' : 'webm'}`); };
      cineDone = false; r.start(); rec = r;
    } catch { rec = null; }
  };
  let cineDone = false;
  canvas.addEventListener('pointerdown', () => { if (cine >= 0) stopCine(); fly = null; });
  canvas.addEventListener('wheel', () => { fly = null; }, { passive: true });

  // --- つまんで動かす外力 ---
  let grab: { id: number; x: number; y: number; dist: number; foot: number; local: [number, number, number] } | null = null;
  const beginGrab = async (e: PointerEvent) => {
    controls.enabled = false;
    const p = await engine.pick(e.clientX / innerWidth, e.clientY / innerHeight).catch(() => null);
    if (!p) { controls.enabled = true; return; }
    grab = { id: e.pointerId, x: e.clientX, y: e.clientY, ...p }; canvas.classList.add('pinch'); wake(3);
  };
  let hold = 0;
  canvas.addEventListener('pointerdown', (e) => {
    if (e.shiftKey) { e.stopImmediatePropagation(); void beginGrab(e); }
    else if (e.pointerType === 'touch') { hold = window.setTimeout(() => void beginGrab(e), 420); }
  }, { capture: true });
  addEventListener('pointermove', (e) => {
    if (hold && Math.hypot(e.movementX, e.movementY) > 3) { clearTimeout(hold); hold = 0; }
    if (!grab || e.pointerId !== grab.id) return;
    // 画面上のずれを奥行きに応じた長さへ直し、ばねの力として渡す
    const k = (2 * grab.dist * Math.tan((cam.fov * Math.PI) / 360)) / innerHeight;
    const e0 = cam.matrixWorld.elements; const dx = (e.clientX - grab.x) * k, dy = -(e.clientY - grab.y) * k;
    const d = new Vector3(e0[0]! * dx + e0[4]! * dy, e0[1]! * dx + e0[5]! * dy, e0[2]! * dx + e0[6]! * dy);
    const f = engine.toFoot(grab.foot, d, false); const l = Math.hypot(...f); const m = (Math.min(l, 9) / Math.max(l, 1e-6)) * 2600;
    engine.physics.grab = { foot: grab.foot, p: [grab.local[0], grab.local[1], grab.local[2]], f: [f[0] * m, f[1] * m, f[2] * m] }; wake(2.5);
  });
  const endGrab = () => { clearTimeout(hold); hold = 0; if (grab || !controls.enabled) { grab = null; engine.physics.grab = null; canvas.classList.remove('pinch'); if (cine < 0) controls.enabled = true; wake(2.5); } };
  addEventListener('pointerup', endGrab); addEventListener('pointercancel', endGrab);

  // --- 設定変更の反映 ---
  let physKey = '', modeKey = 'stand', shoeKey = '', skirtKey = false;
  store.subscribe((s) => {
    engine.cancel();   // 描きかけの静止画は古い設定のものなので捨てる
    const k = JSON.stringify([s.anatomy, s.shoe, s.textile, s.anklet, s.toeRing, s.physics, s.motion, s.stance]);
    if (k !== physKey) { physKey = k; wake(3); }
    if (s.motion.mode !== modeKey) { modeKey = s.motion.mode; wake(4); if (cine < 0) camera(viewFor(modeKey, own, innerWidth < innerHeight * 0.8, s.wear.skirt)); }
    else if (s.wear.skirt !== skirtKey && own && cine < 0) camera(ownView());
    skirtKey = s.wear.skirt;
    const sk = s.shoe.map((x) => x.type).join();
    if (sk !== shoeKey) { shoeKey = sk; engine.physics.donTarget = [1, 1]; if (!donning()) engine.physics.don = [1, 1]; }
  });

  // --- 毎フレーム ---
  let last = performance.now(), acc = 0, stillT = 0, inflight = 0, fps = 0, fpsN = 0, fpsT = last, hudT = 0, slow = 0, fast = 0, first = true, prev = '';
  addEventListener('resize', () => { reframe(0); layout(false); lowRes = true; stillT = 0; });
  reframe(0); putView(HERO);
  layout(false); lowRes = true;
  const loop = (now: number) => {
    requestAnimationFrame(loop);
    if (busy || inflight > 2 || document.hidden) { if (document.hidden) last = now; return; }
    const dt = Math.min(0.1, (now - last) / 1000); last = now;
    const s = store.state;
    reframe(dt); track(dt);
    if (fly) { fly.t = Math.min(1, fly.t + dt / fly.d); const u = fly.t * fly.t * (3 - 2 * fly.t); const b = place(fly.v); putRaw(fly.a.map((v, i) => v! + (b[i]! - v!) * u) as View); if (fly.t >= 1) fly = null; }
    if (cine >= 0) { cine += dt / 40; if (cine >= 1) { cineDone = true; stopCine(); } else putView(pathAt(cine)); }
    else controls.update();
    const dynamic = !s.motion.paused && (cyclic() || awake > 0 || donning());
    if (dynamic) awake -= dt;
    let steps = 0;
    // 60Hz の画面では、時計のわずかな揺れで0歩と2歩が交互に出ないよう、1歩ちょうどに揃える
    if (dynamic) { acc += Math.abs(dt - DT) < 0.003 ? DT : dt; steps = Math.min(3, Math.floor(acc / DT + 1e-6)); acc -= steps * DT; if (acc > 0.1) acc = 0; }
    offset();
    const ck = [...curView(), mg.l, mg.r, mg.b].map((v) => v!.toFixed(3)).join();
    const moving = dynamic || !!fly || cine >= 0 || ck !== prev || engine.dressing; prev = ck;
    stillT = moving ? 0 : stillT + dt;
    // 動作中は解像度を落として滑らかさを、静止したら細部を優先する
    if (moving && !lowRes) { lowRes = true; layout(false); } else if (!moving && lowRes && stillT > 0.18) { lowRes = false; layout(true); }
    let drew = true;
    if (moving) {
      engine.apply(s, true);
      const t0 = performance.now(); inflight++;
      engine.frame(s, { steps, moving });
      void engine.device.queue.onSubmittedWorkDone().then(() => { inflight--; frameMs += (performance.now() - t0 - frameMs) * 0.08; });
      fpsN++;
    } else if (!engine.drawing && inflight < 2) {
      // 静止画の1枚は重い。先にためると、動き出しや視点操作がその分だけ待たされる
      engine.apply(s, true);
      engine.frameInParts(s, { maxAccum: 700 }, (ok) => { drew = ok; if (!ok) return; fpsN++; inflight++; void engine.device.queue.onSubmittedWorkDone().then(() => { inflight--; }); });
    }
    if (now - fpsT > 500) { fps = (fpsN * 1000) / (now - fpsT); fpsN = 0; fpsT = now; adapt(moving); }
    if (first && engine.frameIndex > 4) { first = false; gate.classList.add('done'); (globalThis as any).__app = { engine, store, app, ready: true, render, view: camera, fps: () => fps, wake }; }
    if (now - hudT > 250) { hudT = now; hud(dynamic, drew); }
  };
  const adapt = (moving: boolean) => {
    const ms = engine.timer.total || frameMs; if (!moving || fixed || cine >= 0) return;
    // GPU 計測に含まれない画面合成などに約2ms かかるため、16.7ms より手前を目標にする
    slow = ms > 14.6 ? slow + 1 : 0; fast = ms < 10.5 ? fast + 1 : 0;
    const lv = [0.36, 0.38, 0.4, 0.45, 0.5, 0.6, 0.72, 0.86, 1, 1.25, 1.5, 2]; const i = lv.findIndex((x) => x >= moveScale - 1e-3);
    if (slow > 1 && i > 0) { moveScale = lv[i - 1]!; slow = 0; layout(false); } else if (fast > 3 && i < lv.length - 1) { moveScale = lv[i + 1]!; fast = 0; layout(false); }
  };
  const hud = (dynamic: boolean, drew: boolean) => {
    const g = engine.timer.total, d = engine.physics.diag, s = store.state;
    const warn = warnings(s).map((text) => ({ text, warn: true }));
    const e = d.length ? Math.max(...d.map((x) => x.jointError)) : 0, pen = d.length ? Math.max(...d.map((x) => x.penetration)) : 0;
    const state = s.motion.paused ? '一時停止' : engine.physics.seating(s) ? (engine.physics.seat.kind === s.motion.mode ? '座る途中' : '立ち上がる途中') : donning() ? '着脱中' : dynamic ? '演算中' : '静止';
    app.setHud([
      { text: `${drew ? `${fps.toFixed(0)} fps` : '描画完了'}　GPU ${g ? `${g.toFixed(1)} ms` : '計測不可'}` },
      { text: `${engine.rw} × ${engine.rh}　${lowRes ? '動作優先' : engine.accum > 0 ? `高精細 ${engine.accum}/700` : '高精細'}` },
      { text: `物理: ${state}　骨のずれ ${(e * 10).toFixed(1)} mm　沈み ${(pen * 10).toFixed(1)} mm` }, ...warn,
    ]);
  };
  engine.device.lost.then((i) => { if (i.reason !== 'destroyed') fail('GPU との接続が切れました', 'ページを再読み込みすると再開できます。設定はプリセットに保存していない場合、失われます。'); });
  requestAnimationFrame(loop);
}
start().catch((e) => { console.error(e); fail('準備に失敗しました', `ページを再読み込みしてください。（${String((e as Error).message).slice(0, 160)}）`); });
