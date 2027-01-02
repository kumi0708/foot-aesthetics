// ジュエリーの物理。鎖は伸びない質点の環(XPBD)、バングルは形状合わせによる剛体、チャームは吊り下げた剛体振り子。
// 1本を64並列で解き、足との接触は先に求めた接平面で与える。
@bind var<uniform> mo: Motion;
@bind var<uniform> shape: Shape;
@bind var<uniform> look: Look;
@bind var<storage, read> tab: array<f32>;
@bind var<storage, read> disp: array<vec4f>;
@bind var<storage, read> pose: array<FootPose, 2>;
@bind var<storage, read> shoeP: array<ShoePose, 2>;
@bind var<storage, read_write> jewel: array<vec4f>;
@bind var<storage, read_write> jv: array<vec4f>;
@bind var<storage, read_write> jc: array<vec4f>;
@bind var shoeT: texture_3d<f32>;
@bind var lin: sampler;

const JP = JN + 1u;   // 環の質点 + チャーム
fn strands(f: u32) -> u32 {
  let ty = u32(look.ankA[f].x); if (ty == 0u) { return 0u; }
  return min(u32(look.ankB[f].z) + select(0u, 1u, ty == 2u), 3u);
}
fn outer(f: u32, p: vec3f) -> f32 {
  // 張った鎖は、くるぶしの上やアキレス腱の両わきの細いくぼみへ落ち込まずに渡る。くぼみの段に掛かると、張りと重さがつり合わず揺れ続ける
  var skin = footSDF(f, p).skin; if (skin < 1.5) { lastForm = true; skin = min(skin, footSDF(f, p).skin); lastForm = false; }
  var d = skin - select(0.0, 0.03, look.texC[f].w > 0.5);
  if (shoeP[f].a.y > 0.5) { let q = shoeLocal(shoeP[f], p); if (shoeIn(q)) { d = min(d, shoeDist(f, q).x); } }
  return d;
}
fn wid(f: u32) -> f32 { return look.ankB[f].x * 0.1; }
fn chSize(f: u32) -> f32 { return 0.42 + 0.9 * wid(f); }

@compute @workgroup_size(65)
fn contact(@builtin(workgroup_id) wg: vec3u, @builtin(local_invocation_index) i: u32) {
  let st = wg.x; let f = st / 3u; let k = st % 3u; if (k >= strands(f)) { return; }
  let b = st * JS; let P = pose[f]; let w = wid(f);
  if (jewel[b].w < 0.5) {
    // 装着: 指定の高さで足首の周りを外側から寄せる
    let ph = f32(i % JN) / f32(JN) * TAU; let y = look.ankA[f].w + 0.95 * f32(k);
    var r = 6.5; var p = vec3f(0.0);
    for (var n = 0; n < 24; n++) {
      p = qrot(P.legQ, vec3f(r * cos(ph), y, 5.2 + r * sin(ph))) + P.legP.xyz;
      let d = outer(f, p) - w * 0.5; if (abs(d) < 0.01) { break; } r = max(r - d * 0.85, 0.5);
    }
    if (i == JN) { p.y -= 0.8; }
    jewel[b + 8u + min(i, JN - 1u)] = select(jewel[b + 8u + min(i, JN - 1u)], vec4f(p, 0.0), i < JN);
    jv[st * JP + i] = vec4f(0.0);
  }
  var x = jewel[b + 8u + i].xyz; if (i == JN) { x = jewel[b + 4u].xyz; }
  let e = 0.06; let d = outer(f, x);
  let n = normalize(vec3f(outer(f, x + vec3f(e, 0.0, 0.0)), outer(f, x + vec3f(0.0, e, 0.0)), outer(f, x + vec3f(0.0, 0.0, e))) - d + 1e-6);
  jc[st * JP + i] = vec4f(n, dot(n, x) - d);   // 面 dot(n, x) = w が足の表面
}

// 環の質点を1つずつ64並列で受け持ち、共有メモリで隣とやり取りする
var<workgroup> X: array<vec3f, 65>;
var<workgroup> W: array<vec4f, 64>;     // 集計する値
var<workgroup> W8: array<vec4f, 8>;
var<workgroup> SUM: vec4f;
const ITER = 10u;
struct Head { rest: f32, live: u32 }
var<workgroup> HD: Head;

// 全質点の総和。8つずつ2段で足す
fn total(i: u32, v: vec4f) -> vec4f {
  W[i] = v; workgroupBarrier();
  if (i < 8u) { var t = vec4f(0.0); for (var k = 0u; k < 8u; k++) { t += W[i * 8u + k]; } W8[i] = t; }
  workgroupBarrier();
  if (i == 0u) { var t = vec4f(0.0); for (var k = 0u; k < 8u; k++) { t += W8[k]; } SUM = t; }
  return workgroupUniformLoad(&SUM);
}
// w が最大の要素
fn deepest(i: u32, v: vec4f) -> vec4f {
  W[i] = v; workgroupBarrier();
  if (i < 8u) { var t = W[i * 8u]; for (var k = 1u; k < 8u; k++) { let q = W[i * 8u + k]; if (q.w > t.w) { t = q; } } W8[i] = t; }
  workgroupBarrier();
  if (i == 0u) { var t = W8[0]; for (var k = 1u; k < 8u; k++) { if (W8[k].w > t.w) { t = W8[k]; } } SUM = t; }
  return workgroupUniformLoad(&SUM);
}
fn perp(v: vec3f, n: vec3f) -> vec3f { return v - n * dot(v, n); }

@compute @workgroup_size(64)
fn solve(@builtin(workgroup_id) wg: vec3u, @builtin(local_invocation_index) i: u32) {
  let st = wg.x; let f = st / 3u; let k = st % 3u; let b = st * JS;
  if (k >= strands(f)) { if (i == 0u) { jewel[b] = vec4f(0.0); } return; }
  let ty = u32(look.ankA[f].x); let w = wid(f); let ca = 23u; let cs = chSize(f);
  let hasCharm = look.ankA[f].z > 0.5 && k == 0u; let bangle = ty == 6u;
  let nx = (i + 1u) % JN; let pv = (i + JN - 1u) % JN; let odd = (i & 1u) == 1u; let ph = f32(i) / f32(JN) * TAU;
  let pl = jc[st * JP + i]; var v = jv[st * JP + i].xyz;
  X[i] = jewel[b + 8u + i].xyz;
  if (i == 0u) { X[JN] = jewel[b + 4u].xyz; HD = Head(jewel[b].y, select(0u, 1u, jewel[b].w > 0.5)); }
  let hd = workgroupUniformLoad(&HD); var rest = hd.rest;
  // チャームは0番の担当が解く
  var cv = jv[st * JP + JN].xyz; var cpl = jc[st * JP + JN];
  if (hd.live == 0u) {
    let L = total(i, vec4f(distance(X[i], X[nx]), 0.0, 0.0, 0.0)).x;
    rest = (L + 0.1 * look.ankB[f].y + 0.7 * f32(k)) / f32(JN);
    if (bangle) {
      // 真円の輪は、足首断面の長径より大きくなければ通らない
      var dm = 0.0; for (var j = 0u; j < JN; j++) { dm = max(dm, distance(X[i], X[j])); }
      let D = deepest(i, vec4f(0.0, 0.0, 0.0, dm)).w;
      rest = max(rest, (D * 0.5 + 0.1 * look.ankB[f].y / TAU) * TAU / f32(JN));
    }
    if (i == 0u) { X[JN] = X[ca] - vec3f(0.0, cs * 1.2, 0.0); }
    cpl = jc[st * JP + ca];
    workgroupBarrier();
  }
  let n = 6u; let h = mo.dt / f32(n);
  // 摩擦は反復ごとに重なるため、実際の係数より小さく取る
  let rad = w * 0.5; let mu = 0.04 + 0.16 * mo.friction; let R = rest * f32(JN) / TAU; let full = rest * f32(JN);
  for (var s = 0u; s < n; s++) {
    let damp = exp(-h * mix(1.5, 7.0, mo.damping)); let gv = vec3f(0.0, mo.gravity * 100.0 * h, 0.0);
    let x0 = X[i]; var c0 = X[JN];
    v = (v - gv) * damp; cv = (cv - gv) * damp;
    workgroupBarrier();
    X[i] = x0 + v * h; if (i == 0u) { X[JN] = c0 + cv * h; }
    workgroupBarrier();
    // 鎖が張り切っているときは、摩擦より張力が勝って細い側へずれ上がる
    let L0 = total(i, vec4f(distance(X[i], X[nx]), 0.0, 0.0, 0.0)).x;
    let mus = mu * ramp(1.004, 0.985, L0 / full);
    for (var it = 0u; it < ITER; it++) {
      // 隣同士の長さ。偶数番と奇数番の区間を交互に解けば、同時に書いても衝突しない
      for (var c = 0u; c < 2u; c++) {
        if (odd == (c == 1u)) {
          let d = X[nx] - X[i]; let l = max(length(d), 1e-5);
          let e = select((l - rest * 0.92) * 0.5, l - rest, l > rest) * select(1.0, 0.0, l < rest && l > rest * 0.92);
          X[i] += d / l * e * 0.5; X[nx] -= d / l * e * 0.5;
        }
        workgroupBarrier();
      }
      if (!bangle) {
        // 周長の拘束: 隣同士の拘束だけでは輪を締める力がなかなか伝わらないため、超過ぶんを全体で縮める
        let l = distance(X[i], X[nx]); let T = total(i, vec4f((X[i] + X[nx]) * 0.5 * l, l));
        let ex = clamp((T.w - full) / TAU * 0.6, 0.0, 0.008);
        // 鎖の向きに垂直な成分だけで締め、質点の偏りを生まない
        let q = perp(X[i] - T.xyz / max(T.w, 1e-3), normalize(X[nx] - X[pv] + 1e-6));
        // 曲げのわずかな剛さ。自分を中点とする修正と、隣が中点のときの反作用
        let kb = select(0.06, 0.16, ty >= 3u); let p2 = (i + 2u) % JN; let m2 = (i + JN - 2u) % JN;
        let m = (X[pv] + X[nx]) * 0.5 - X[i]; let mn = (X[i] + X[p2]) * 0.5 - X[nx]; let mp = (X[m2] + X[i]) * 0.5 - X[pv];
        let y = X[i] - q / max(length(q), 1e-3) * ex + (m * 0.5 - (mn + mp) * 0.25) * kb;
        workgroupBarrier();
        X[i] = y;
        workgroupBarrier();
      }
      if (hasCharm) {
        if (i == 0u) { let d = X[JN] - X[ca]; let l = max(length(d), 1e-5); let c = max(l - (cs * 0.95 + rad), 0.0); X[JN] -= d / l * c * 0.35; X[ca] += d / l * c * 0.65; }
        workgroupBarrier();
      }
      let dep = pl.w + rad - dot(pl.xyz, X[i]);
      if (dep > 0.0) {
        var y = X[i] + pl.xyz * dep * select(1.0, 6.0, bangle); let t = perp(y - x0, pl.xyz); let tl = length(t);
        if (tl > 1e-6) { y -= t * min(1.0, mus * dep / tl); }
        X[i] = y;
      }
      if (i == 0u) {
        let dc = cpl.w + 0.10 - dot(cpl.xyz, X[JN]);
        if (dc > 0.0) { var y = X[JN] + cpl.xyz * dc; let t = perp(y - c0, cpl.xyz); let tl = length(t); if (tl > 1e-6) { y -= t * min(1.0, 0.01 * dc / tl); } X[JN] = y; }
      }
      workgroupBarrier();
      if (bangle) {
        // 質点を真円の剛体へ最小二乗で合わせる
        let c = total(i, vec4f(X[i], 0.0)).xyz / f32(JN);
        let a = normalize(total(i, vec4f(cross(X[i] - c, X[nx] - c), 0.0)).xyz); let r = X[i] - c;
        let e0 = total(i, vec4f(r * cos(ph) - cross(a, r) * sin(ph), 0.0)).xyz; let e1 = normalize(perp(e0, a)); let e2 = cross(a, e1);
        var y = c + R * (e1 * cos(ph) + e2 * sin(ph));
        // 最も深い点を順に押し戻し、剛体のまま貫通をなくす
        for (var k2 = 0; k2 < 3; k2++) { let D = deepest(i, vec4f(pl.xyz, pl.w + rad - dot(pl.xyz, y))); y += D.xyz * max(D.w, 0.0); }
        X[i] = y;
        workgroupBarrier();
      }
    }
    v = (X[i] - x0) / h; v *= min(1.0, 260.0 / max(length(v), 1e-3));
    cv = (X[JN] - c0) / h; cv *= min(1.0, 260.0 / max(length(cv), 1e-3));
    if (!bangle) {
      // 輪全体の動きは残し、質点どうしの揺れだけを皮膚と鎖の摩擦で静める
      let vm = total(i, vec4f(v, 0.0)).xyz / f32(JN);
      v = mix(vm, v, exp(-h * 28.0)); cv = mix(vm, cv, exp(-h * 7.0));
    }
  }
  jewel[b + 8u + i] = vec4f(X[i], 0.0); jv[st * JP + i] = vec4f(v, 0.0);
  workgroupBarrier();
  if (i != 0u) { return; }
  var worst = 0.0; var stretch = 0.0; var lo = vec3f(1e3); var hi = vec3f(-1e3); var c = vec3f(0.0); var bad = false;
  for (var j = 0u; j < JN; j++) {
    let q = jc[st * JP + j]; let x = X[j]; worst = max(worst, q.w + rad - dot(q.xyz, x)); stretch = max(stretch, distance(x, X[(j + 1u) % JN]) / rest - 1.0);
    if (!(dot(q.xyz, x) - q.w < 7.0)) { bad = true; }
    lo = min(lo, x); hi = max(hi, x); c += x / f32(JN);
  }
  var a = vec3f(0.0); for (var j = 0u; j < JN; j++) { a += cross(X[j] - c, X[(j + 1u) % JN] - c); }
  a = normalize(a);
  let up = normalize(X[ca] - X[JN] + 1e-6); let pn = cpl.xyz;
  if (hasCharm) { lo = min(lo, X[JN] - cs * 0.8); hi = max(hi, X[JN] + cs * 0.8); }
  jewel[b] = vec4f(f32(ty), rest, w, select(1.0, 0.0, bad));
  jewel[b + 1u] = vec4f(c, R); jewel[b + 2u] = vec4f(lo - w, stretch); jewel[b + 3u] = vec4f(hi + w, worst);
  jewel[b + 4u] = vec4f(X[JN], select(0.0, look.ankA[f].z, hasCharm)); jewel[b + 5u] = vec4f(up, cs);
  jewel[b + 6u] = vec4f(a, f32(ca)); jewel[b + 7u] = vec4f(normalize(pn - up * dot(pn, up) + 1e-5), look.ankA[f].y);
  jv[st * JP + JN] = vec4f(cv, 0.0);
}

// トゥリング: 趾の断面を実測して内径を決め、骨とともに動かす
@compute @workgroup_size(1)
fn ring(@builtin(workgroup_id) wg: vec3u) {
  let f = wg.x; let b = JRING + f * 5u; let on = look.ringA[f].w;
  if (on < 0.5) { jewel[b] = vec4f(0.0); return; }
  let t = u32(on) - 1u; let T = pose[f].toes[t]; let z = mix(0.7, T.seg.y, look.ringB[f].z);
  var r = array<f32, 4>(0.8, 0.8, 0.8, 0.8); let dir = array<vec2f, 4>(vec2f(1.0, 0.0), vec2f(-1.0, 0.0), vec2f(0.0, 1.0), vec2f(0.0, -1.0));
  for (var i = 0; i < 4; i++) { for (var n = 0; n < 10; n++) { let q = dir[i] * r[i]; r[i] = clamp(r[i] - loft(2u + t, q.x, q.y, z).d, 0.2, 1.6); } }
  let c = vec3f((r[0] - r[1]) * 0.5, (r[2] - r[3]) * 0.5, z); let P = pose[f];
  let o = bodyForward(P, toeForward(T, c)); let ex = normalize(bodyForward(P, toeForward(T, c + vec3f(0.2, 0.0, 0.0))) - o);
  var ez = bodyForward(P, toeForward(T, c + vec3f(0.0, 0.0, 0.2))) - o; ez = normalize(ez - ex * dot(ex, ez));
  let th = look.ringB[f].y * 0.05; let sk = select(0.0, 0.03, look.texC[f].w > 0.5);
  jewel[b] = vec4f(o, 1.0); jewel[b + 1u] = vec4f(ex, (r[0] + r[1]) * 0.5 + th * 0.45 + sk); jewel[b + 2u] = vec4f(ez, (r[2] + r[3]) * 0.5 + th * 0.45 + sk);
  jewel[b + 3u] = vec4f(th, look.ringB[f].w, look.ringB[f].x, 0.0); jewel[b + 4u] = vec4f(look.ringA[f].rgb, 0.0);
}
