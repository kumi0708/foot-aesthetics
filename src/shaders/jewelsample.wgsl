// ジュエリーの造形。環の質点列に沿った局所座標で、鎖の輪・縄・宝石・真珠を数式で組み立てる
struct JD { d: f32, mat: f32, o: vec3f, x: vec3f, y: vec3f, s: f32 }   // mat: 0 金属 1 宝石 2 真珠。o,x,y,s = 宝石の枠

fn jd(d: f32) -> JD { return JD(d, 0.0, vec3f(0.0), vec3f(1.0, 0.0, 0.0), vec3f(0.0, 1.0, 0.0), 1.0); }
fn fold(p: vec2f, n: f32) -> vec2f { let a = PI / n; let r = length(p); let t = abs(fract(atan2(p.y, p.x) / (2.0 * a) + 0.5) - 0.5) * 2.0 * a; return r * vec2f(cos(t), sin(t)); }
// ラウンドブリリアントカット。半径1、y が上(テーブル側)
fn brilliant(p: vec3f) -> f32 {
  let a = fold(p.xz, 8.0); let b = fold(vec2f(a.x * 0.98078528 + a.y * 0.19509032, -a.x * 0.19509032 + a.y * 0.98078528), 8.0);
  var d = p.y - 0.33;
  d = max(d, a.x * 0.545 + p.y * 0.838 - 0.565);
  d = max(d, b.x * 0.669 + p.y * 0.743 - 0.690);
  d = max(d, b.x - 1.0);
  d = max(d, a.x * 0.656 - p.y * 0.755 - 0.672);
  d = max(d, b.x * 0.682 - p.y * 0.731 - 0.700);
  return d;
}
fn sd2(kind: u32, p0: vec2f) -> f32 {
  var p = p0;
  if (kind == 1u) {   // ハート
    p = vec2f(abs(p.x), p.y + 0.55) / 1.05;
    if (p.x + p.y > 1.0) { return (length(p - vec2f(0.25, 0.75)) - 0.35355) * 1.05; }
    let m = 0.5 * max(p.x + p.y, 0.0);
    return sqrt(min(dot(p - vec2f(0.0, 1.0), p - vec2f(0.0, 1.0)), dot(p - m, p - m))) * sign(p.x - p.y) * 1.05;
  }
  if (kind == 2u) {   // 星
    let q = fold(vec2f(p.y, p.x), 5.0); let a = vec2f(0.62, 0.0); let b = vec2f(0.27 * cos(PI / 5.0), 0.27 * sin(PI / 5.0));
    let e = b - a; let r = q - a; let t = sat(dot(r, e) / dot(e, e)); let s = sign(e.x * r.y - e.y * r.x); return length(r - e * t) * -s;
  }
  if (kind == 3u) { return smax(length(p) - 0.55, 0.47 - length(p - vec2f(0.24, 0.12)), 0.04); }   // 月
  // 蝶
  let x = abs(p.x); let u = length((vec2f(x, p.y) - vec2f(0.36, 0.20)) * vec2f(1.0, 1.25)) - 0.33; let l = length(vec2f(x, p.y) - vec2f(0.26, -0.24)) - 0.23;
  return min(min(u, l) * 0.85, length(vec2f(x, max(abs(p.y) - 0.32, 0.0))) - 0.055);
}
fn charmD(b: u32, p: vec3f) -> JD {
  let c = jewel[b + 4u]; let u = jewel[b + 5u]; let n = jewel[b + 7u].xyz; let s = u.w; let k = u32(c.w);
  let r = p - c.xyz; let tx = cross(u.xyz, n); let q = vec3f(dot(r, tx), dot(r, u.xyz), dot(r, n)) / s;
  let ring = (length(vec2f(length(q.zy - vec2f(0.0, 0.76)) - 0.16, q.x)) - 0.045) * s;
  var o = jd(ring);
  if (k == 4u) {
    let g = brilliant(vec3f(q.x, q.z - 0.05, q.y) / 0.5) * 0.5 * s;
    let bz = max(abs(length(q.xy) - 0.53) - 0.045, abs(q.z) - 0.12) * s;
    if (g < min(bz, o.d)) { return JD(g, 1.0, c.xyz + n * 0.05 * s, tx, n, 0.5 * s); }
    return jd(min(bz, o.d));
  }
  let e = sd2(k, q.xy); let bev = 0.05;
  var d = smax(e, abs(q.z) - 0.10 + 0.16 * dot(q.xy, q.xy), bev) * s * 0.85;
  if (k == 5u) { d = max(d, -(max(abs(e + 0.09) - 0.0, 0.0)) * 0.0 + -1.0); d = smax(d, (0.055 - abs(q.z)) * s * step(e, -0.055), 0.01); }
  o.d = min(o.d, d); return o;
}
fn strandD(b: u32, p: vec3f, fine: bool) -> JD {
  let H = jewel[b]; let ty = u32(H.x); let rest = H.y; let w = H.z;
  let C = jewel[b + 1u].xyz; let ax = jewel[b + 6u].xyz;
  let e0 = jewel[b + 8u].xyz - C; let e1 = normalize(e0 - ax * dot(ax, e0)); let e2 = cross(ax, e1); let r = p - C;
  let g = i32(floor((atan2(dot(r, e2), dot(r, e1)) / TAU + 1.0) * f32(JN)));
  var bd = 1e9; var bi = 0u; var bt = 0.0;
  for (var k = -3; k <= 3; k++) {
    let i = u32(g + k + i32(JN)) % JN; let a = jewel[b + 8u + i].xyz; let e = jewel[b + 8u + (i + 1u) % JN].xyz - a;
    let t = sat(dot(p - a, e) / max(dot(e, e), 1e-8)); let v = p - a - e * t; let d = dot(v, v);
    if (d < bd) { bd = d; bi = i; bt = t; }
  }
  let dl = sqrt(bd); if (!fine || dl > w * 1.4 + 0.02) { return jd(dl - w * select(0.5, 0.36, ty < 4u)); }
  let a = jewel[b + 8u + (bi + JN - 1u) % JN].xyz; let q0 = jewel[b + 8u + bi].xyz; let q1 = jewel[b + 8u + (bi + 1u) % JN].xyz; let q2 = jewel[b + 8u + (bi + 2u) % JN].xyz;
  // 折れ線の角を消すため、Catmull-Rom で中心線と接線を求める
  let t = bt; let c = 0.5 * (2.0 * q0 + (q1 - a) * t + (2.0 * a - 5.0 * q0 + 4.0 * q1 - q2) * t * t + (3.0 * q0 - 3.0 * q1 + q2 - a) * t * t * t);
  let T = normalize(mix(q1 - a, q2 - q0, t)); var O = c - C; O = O - ax * dot(O, ax); O = normalize(O - T * dot(O, T)); let B = cross(T, O);
  let s = (f32(bi) + t) * rest + dot(p - c, T); let u = dot(p - c, O); let v = dot(p - c, B); let tot = rest * f32(JN);
  if (ty <= 2u) {
    let n = 2.0 * round(tot / (2.0 * w * 1.55)); let pt = tot / n; let k0 = floor(s / pt); var d = 1e9;
    let wr = w * 0.15; let R = w * 0.5 - wr; let L = pt * 0.5 + wr * 1.15;
    for (var j = 0; j < 2; j++) {
      let k = k0 + f32(j); let x = s - k * pt; let od = abs(k) % 2.0 > 0.5;
      let m = select(vec2f(u + v, v - u), vec2f(v - u, u + v), od) * 0.70710678;
      d = min(d, length(vec2f(length(vec2f(max(abs(x) - max(L - R, 0.0), 0.0), m.x)) - R, m.y)) - wr);
    }
    return jd(d);
  }
  if (ty == 3u) {
    let n = round(tot / (w * 1.9)); let th = s / tot * n * TAU; var d = 1e9;
    for (var j = 0; j < 4; j++) { let h = th + f32(j) * TAU / 4.0; d = min(d, length(vec2f(u, v) - w * 0.27 * vec2f(cos(h), sin(h))) - w * 0.215); }
    return jd(d * 0.62);
  }
  if (ty == 4u) {
    let n = round(tot / (w * 1.18)); let pt = tot / n; let x = s - (floor(s / pt) + 0.5) * pt; let S = w * 0.46;
    let gm = brilliant(vec3f(x, u - w * 0.08, v) / S) * S;
    let rr = length(vec2f(x, v)); var m = max(abs(rr - S * 1.03) - w * 0.045, abs(u + w * 0.04) - w * 0.10);
    m = min(m, max(length(vec2f(v, u + w * 0.12)) - w * 0.13, 0.0 * x));
    // 四本爪
    let cl = abs(vec2f(x, v)) - S * 0.735; m = min(m, max(length(cl) - w * 0.065, abs(u - w * 0.02) - w * 0.17));
    if (gm < m) { return JD(gm, 1.0, p - T * x - O * (u - w * 0.08) - B * v, T, O, S); }
    return jd(m);
  }
  if (ty == 5u) {
    let n = round(tot / (w * 1.04)); let pt = tot / n; let x = s - (floor(s / pt) + 0.5) * pt;
    let d = length(vec3f(x, u, v)) - w * 0.5; let th = length(vec2f(u, v)) - w * 0.10;
    if (d < th) { return JD(d, 2.0, c, T, O, w); } return jd(th);
  }
  return jd(length(vec2f(max(abs(v) - w * 0.22, 0.0), u * 1.7)) * 0.72 - w * 0.20);
}
fn ringD(b: u32, p: vec3f) -> JD {
  let c = jewel[b]; let X = jewel[b + 1u]; let Z = jewel[b + 2u]; let g = jewel[b + 3u]; let Y = cross(Z.xyz, X.xyz); let r = p - c.xyz;
  let q = vec3f(dot(r, X.xyz), dot(r, Y), dot(r, Z.xyz)); let rr = vec2f(X.w, Z.w); let th = g.x;
  let k = length(q.xy / rr); let e = (k - 1.0) * length(q.xy) / max(k, 1e-3);
  var o = jd(length(vec2f(max(abs(q.z) - th * 0.45, 0.0), e * 1.25)) * 0.8 - th * 0.62);
  if (g.y > 0.5) {
    let S = max(0.14, th * 1.5); let q2 = q - vec3f(0.0, rr.y + th * 0.5 + S * 0.42, 0.0);
    let gm = brilliant(q2 / S) * S; let l = length(q2.xz);
    var m = max(abs(l - S * 1.03) - 0.018, abs(q2.y + S * 0.25) - S * 0.42);
    let cl = abs(q2.xz) - S * 0.73; m = min(m, max(length(cl) - 0.022, abs(q2.y) - S * 0.36));
    if (gm < min(m, o.d)) { return JD(gm, 1.0, c.xyz + Y * (rr.y + th * 0.5 + S * 0.42), X.xyz, Y, S); }
    o.d = min(o.d, m);
  }
  return o;
}
fn jmin(a: JD, b: JD) -> JD { if (b.d < a.d) { return b; } return a; }
// part: 0〜2 = 環, 3 = トゥリング
fn jewelD(f: u32, part: u32, p: vec3f, fine: bool) -> JD {
  if (part == 3u) { return ringD(JRING + f * 5u, p); }
  let b = (f * 3u + part) * JS; var o = strandD(b, p, fine);
  if (jewel[b + 4u].w > 0.5) { let l = distance(p, jewel[b + 4u].xyz) - jewel[b + 5u].w * 1.05; if (l < o.d) { if (l > 0.05) { o.d = min(o.d, l); } else { o = jmin(o, charmD(b, p)); } } }
  return o;
}
struct JHit { t: f32, part: u32 }
fn jewelHit(f: u32, o: vec3f, d: vec3f, tmax: f32, fine: bool) -> JHit {
  var h = JHit(tmax, 9u);
  for (var k = 0u; k < 4u; k++) {
    var lo: vec3f; var hi: vec3f;
    if (k == 3u) { let c = jewel[JRING + f * 5u]; if (c.w < 0.5) { continue; } let r = 1.9; lo = c.xyz - r; hi = c.xyz + r; }
    else { let b = (f * 3u + k) * JS; if (jewel[b].x < 0.5) { continue; } lo = jewel[b + 2u].xyz; hi = jewel[b + 3u].xyz; }
    let bx = boxHit(o, d, lo, hi); var t = max(bx.x, 0.0); let te = min(bx.y, h.t); if (t >= te) { continue; }
    let n = select(26, 96, fine);
    for (var i = 0; i < n; i++) {
      let e = jewelD(f, k, o + d * t, fine).d;
      if (e < select(0.004, 0.0012, fine)) { h = JHit(max(t, 1e-4), k); break; }
      t += max(e * 0.85, 0.002); if (t > te) { break; }
    }
  }
  return h;
}
fn jewelMarch(f: u32, o: vec3f, d: vec3f, tmax: f32) -> f32 { let h = jewelHit(f, o, d, tmax, false); return select(h.t, -1.0, h.part == 9u); }
fn jewelN(f: u32, part: u32, p: vec3f) -> vec3f {
  let e = 0.0025; let a = vec3f(e, -e, -e); let b = vec3f(-e, -e, e); let c = vec3f(-e, e, -e); let g = vec3f(e);
  return normalize(a * jewelD(f, part, p + a, true).d + b * jewelD(f, part, p + b, true).d + c * jewelD(f, part, p + c, true).d + g * jewelD(f, part, p + g, true).d + 1e-9);
}
fn metalF0(k: u32) -> vec3f {
  switch (k) { case 0u: { return vec3f(1.0, 0.70, 0.30); } case 1u: { return vec3f(0.96, 0.95, 0.92); } case 2u: { return vec3f(0.97, 0.63, 0.50); } case 3u: { return vec3f(0.76, 0.74, 0.71); } default: { return vec3f(0.10, 0.10, 0.115); } }
}
