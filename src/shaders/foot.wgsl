// 変形後の足の解析的 SDF。姿勢 (FootPose) は GPU 物理が毎フレーム書き込む。
// 座標は足ローカル(右足基準, cm, x+ 内側 / y+ 上 / z+ つま先)。

const ROW = 28u;
const LOFT_SIZE = 1128u;   // HEADER(8) + MAX_ROWS(40) * ROW(28)
const NTHETA = 24u;

struct ToePose {
  base: vec4f,   // MTP 位置(足部静止座標), w = 太さ
  ang: vec4f,    // MTP背屈, PIP, DIP, ヨー
  seg: vec4f,    // PIP位置, DIP位置, 先端位置, ロール
}
struct FootPose {
  bodyQ: vec4f,
  bodyP: vec4f,  // w = 中足部の曲げ (rad)
  legQ: vec4f,
  legP: vec4f,   // w = 腱の緊張
  vol: vec4f,    // 距離場ボリュームの原点
  toes: array<ToePose, 5>,
  nailC: array<vec4f, 5>,  // 爪の包含球(足ローカル)
  rivQ: vec4f,   // この脚の座標を、もう片方の脚の座標へ移す回転(左右を裏返してから回す)
  rivT: vec4f,   // 同じく移動。w = 尺度の比
  touch: vec4f,  // 脚の触れ合い: x = 太ももが外へ開く傾き, y = 触れているか, z = 重なりの最大(cm)。w = 足と下腿の継ぎ目の傾き
  press: array<vec4f, 3>,   // 触れて押される深さ(片脚ぶん, cm)。高さ 16cm から 5cm おき
  knee: vec4f,   // x = ひざの曲がり (rad), y = 座る時の太ももの後ろへの傾き, z = その度合い, w = 座る動作の最中か
  lap: array<vec4f, 2>,   // 服が包む太ももの軸(世界の座標): 裾, 股関節。w = 半径
}

struct Loft { d: f32, theta: f32, s: f32, rho: f32 }

fn bsw(t: f32) -> vec4f {
  let t2 = t * t; let t3 = t2 * t;
  return vec4f(1.0 - 3.0 * t + 3.0 * t2 - t3, 4.0 - 6.0 * t2 + 3.0 * t3, 1.0 + 3.0 * t + 3.0 * t2 - 3.0 * t3, t3) / 6.0;
}
fn bswd(t: f32) -> vec4f {
  let t2 = t * t;
  return vec4f(-1.0 + 2.0 * t - t2, -4.0 * t + 3.0 * t2, 1.0 + 2.0 * t - 3.0 * t2, t2) * 0.5;
}

// 断面ロフト。s が軸、x/y が断面。勾配で正規化した1次精度の距離を返す
fn loft(id: u32, x: f32, y: f32, s: f32) -> Loft {
  let h = id * LOFT_SIZE;
  let nrow = i32(tab[h]); let s0 = tab[h + 1u]; let ds = tab[h + 2u];
  let c0 = tab[h + 3u]; let e0 = tab[h + 4u]; let c1 = tab[h + 5u]; let e1 = tab[h + 6u];
  let sc = clamp(s, c0, c1);

  // キャップ中心での断面中心と半径
  var fr = clamp((sc - s0) / ds, 0.0, f32(nrow - 1));
  var ir = i32(floor(fr)); var ft = fr - f32(ir);
  var wv = bsw(ft); var wd = bswd(ft);
  var c = vec4f(0.0); var cd = vec4f(0.0);
  for (var k = 0; k < 4; k++) {
    let o = h + 8u + u32(clamp(ir + k - 1, 0, nrow - 1)) * ROW;
    let v = vec4f(tab[o], tab[o + 1u], tab[o + 2u], tab[o + 3u]);
    c += wv[k] * v; cd += wd[k] * v;
  }
  cd /= ds;
  let inCap = s < c0 || s > c1;
  let ce = select(e1, e0, s < c0);
  let X = (x - c.x) / c.z; let Y = (y - c.y) / c.w; let Z = (s - sc) / ce;
  let rxy = max(sqrt(X * X + Y * Y), 1e-4);
  let rho = max(sqrt(rxy * rxy + Z * Z), 1e-3);
  var sp = sc;
  if (inCap) { sp = sc + atan2(Z, rxy) * ce; }
  let theta = atan2(Y, X);

  fr = clamp((sp - s0) / ds, 0.0, f32(nrow - 1));
  ir = i32(floor(fr)); ft = fr - f32(ir);
  wv = bsw(ft); wd = bswd(ft);
  let ta = fract(theta / TAU + 1.0) * f32(NTHETA);
  let it = u32(floor(ta)); let tt = ta - floor(ta);
  let tv = bsw(tt); let td = bswd(tt);
  let i0 = (it + NTHETA - 1u) % NTHETA; let i1 = it % NTHETA; let i2 = (it + 1u) % NTHETA; let i3 = (it + 2u) % NTHETA;
  var r = 0.0; var rs = 0.0; var rt = 0.0;
  for (var k = 0; k < 4; k++) {
    let o = h + 12u + u32(clamp(ir + k - 1, 0, nrow - 1)) * ROW;
    let v = vec4f(tab[o + i0], tab[o + i1], tab[o + i2], tab[o + i3]);
    let vv = dot(v, tv);
    r += wv[k] * vv; rs += wd[k] * vv; rt += wv[k] * dot(v, td);
  }
  rs /= ds; rt *= f32(NTHETA) / TAU;

  let F = rho - r;
  // 陰関数の勾配を鎖則で求める
  let k2 = 1.0 / (rxy * rxy);
  var gX = X / rho + rt * Y * k2;
  var gY = Y / rho - rt * X * k2;
  var gs: f32;
  if (inCap) {
    // sp = sc + ce*atan2(Z, rxy) の寄与
    let q = rs * ce / (rho * rho);
    gs = (Z / rho - q * rxy) / ce;
    gX += q * Z * X / rxy; gY += q * Z * Y / rxy;
  } else {
    gs = -rs - gX * (cd.x + X * cd.z) / c.z - gY * (cd.y + Y * cd.w) / c.w;
  }
  let g = max(length(vec3f(gX / c.z, gY / c.w, gs)), 0.12);
  return Loft(F / g, theta, sp, rho);
}

// 円弧状の曲げの逆写像。中心線の長さを保つので、関節を曲げても断面が連続する
fn unbend(sv: vec2f, s0: f32, len: f32, ang: f32) -> vec2f {
  if (abs(ang) < 1e-3) { return sv; }
  let sg = sign(ang); let R = len / abs(ang);
  let a = abs(ang);
  let x = sv.x - s0; let v = sv.y * sg;
  let cx = x; let cy = R - v;
  let phi = atan2(cx, max(cy, 1e-3));
  if (phi <= 0.0) { return sv; }
  if (phi < a) { return vec2f(s0 + phi * R, (R - length(vec2f(cx, max(cy, 1e-3)))) * sg); }
  let ca = cos(a); let sa = sin(a);
  let rx = cx * ca - cy * sa; let ry = cx * sa + cy * ca;
  return vec2f(s0 + len + rx, (R - ry) * sg);
}

// unbend の順写像
fn bend(sv: vec2f, s0: f32, len: f32, ang: f32) -> vec2f {
  if (abs(ang) < 1e-3 || sv.x <= s0) { return sv; }
  let sg = sign(ang); let a = abs(ang); let R = len / a; let v = sv.y * sg;
  let x = sv.x - s0; let phi = min(x / R, a); let rest = max(x - len, 0.0);
  let c = cos(phi); let s = sin(phi);
  return vec2f(s0 + (R - v) * s + rest * c, (R - (R - v) * c + rest * s) * sg);
}

// ひざの曲げ。下腿の座標で、KS から KL の長さをかけて後ろへ曲がる。伸ばした形の座標と、曲げた後の座標を行き来する
const KS = 42.0; const KL = 9.0; const KZ = 4.9;
var<private> legY: f32;      // 直前に調べた点の、伸ばした脚での高さ
var<private> foldGap: f32;   // 直前に調べた点から、折り重なった肉の境目までの距離
// K = (ひざの曲がり, 太ももが外へ開く傾き)
fn spreadAt(y: f32) -> f32 { let u = max(y - KS, 0.0); return u * u / (u + 4.0); }
fn kneeStraight(K: vec2f, l: vec3f) -> vec3f { var q = kneeUnbend(K.x, l); q.x += K.y * spreadAt(q.y); return q; }
// 曲げた時の形の変わり方。関節のまわりを一様に曲げるとホースのようになるので、表と裏を分けて扱う。
// 表: ひざ皿は靭帯ですねにつながっているので、すね側の皮膚はほとんど伸びず、ひざ皿の上の皮膚が伸びる。骨の張りで角が立ち、深く折ると平たくなる
// 裏: 折り目で押された肉が、ふくらはぎの上と太ももの下へ逃げてふくらみ、へこまない
// u = 曲がる区間の中の位置(0 = すね側, 1 = 太もも側), zb = 曲げた後の軸からの前後, y = 伸ばした時の高さ
fn kneeSlide(a: f32, zb: f32) -> f32 { return 0.86 * (1.0 - exp(-0.9 * a)) * ramp(0.0, 3.5, zb); }
fn kneeJut(a: f32) -> f32 { return 0.34 * ramp(1.7, 2.8, a) - 0.17 * ramp(0.2, 1.3, a) * ramp(2.3, 1.6, a); }
fn kneePad(a: f32, y: f32) -> vec2f {   // ふくらみと、高さ方向の傾き
  if (abs(y - 47.0) > 15.0) { return vec2f(0.0); } let h = 0.85 * ramp(0.4, 1.7, a); let p = (y - 38.6) / 3.6; let q = (y - 54.6) / 3.8;
  let e = h * exp(-p * p); let d = h * exp(-q * q); return vec2f(e + d, -2.0 * (e * p / 3.6 + d * q / 3.8));
}
fn kneePadded(a: f32, y: f32, zb: f32) -> f32 { return zb + kneePad(a, y).x * ramp(-0.5, -4.0, zb); }
// 曲げると皮膚が張って浮き出る、ひざの前の起伏(cm)。x = 高さ, yz = 横と上への傾き。伸ばした座標で、ひざ皿は高さ 48.2
fn kneeBone(a: f32, x: f32, y: f32) -> vec3f {
  let k = ramp(0.5, 1.5, a) * shape.tendon.z; if (k <= 0.0 || abs(y - 47.5) > 9.0) { return vec3f(0.0); }
  var o = vec3f(0.0); let m = abs(x); let s = select(1.0, -1.0, x < 0.0);
  let p = vec2f(x / 2.1, (y - 48.2) / 2.3); let r = dot(p, p); let e = 0.30 * exp(-r * r); o += vec3f(e, -4.0 * e * r * p.x / 2.1, -4.0 * e * r * p.y / 2.3);   // ひざ皿の平らな面
  let q = vec2f((m - 2.5) / 1.15, (y - 44.9) / 2.0); let h = -0.34 * exp(-dot(q, q)); o += vec3f(h, -2.0 * h * q.x / 1.15 * s, -2.0 * h * q.y / 2.0);   // 靭帯の両わきのくぼみ
  let t = vec2f(x / 2.4, (y - 52.3) / 1.4); let d = -0.17 * exp(-dot(t, t)); o += vec3f(d, -2.0 * d * t.x / 2.4, -2.0 * d * t.y / 1.4);   // ひざ皿の上のくぼみ
  let b = vec2f(x / 1.3, (y - 42.2) / 1.5); let c = 0.07 * exp(-dot(b, b)); o += vec3f(c, -2.0 * c * b.x / 1.3, -2.0 * c * b.y / 1.5);   // すねの骨の出っ張り
  return o * k;
}
fn kneeUnbend(a: f32, l: vec3f) -> vec3f {
  let q = kneeUnroll(a, l); if (a < 0.5 || q.z < KZ) { return q; } return vec3f(q.xy, q.z - kneeBone(a, q.x, q.y).x * ramp(0.0, 3.0, q.z - KZ));
}
fn kneeUnroll(a: f32, l: vec3f) -> vec3f {
  foldGap = 1e3; if (a < 0.01) { return l; }
  if (l.y < KS && a < 1.4) { return vec3f(l.xy, KZ + kneePadded(a, l.y, l.z - KZ)); }
  // ひざ裏でふくらはぎと太ももが触れ合う深い曲げでは、二つの間の面を境に、近い方の肉として扱う
  let R = KL / a; let c = vec2f(l.y - KS, R - KZ + l.z); var ph = atan2(c.x, c.y); let mid = 0.5 * a - PI;
  if (a >= 1.4 && (ph < 0.0 || ph > a)) { let o = ph - mid; foldGap = length(c) * abs(sin(min(abs(o - TAU * round(o / TAU)), 0.5 * PI))); }
  if (ph < mid) { ph += TAU; } if (ph <= 0.0) { return vec3f(l.xy, KZ + kneePadded(a, l.y, l.z - KZ)); }
  if (ph < a) {
    let u = ph / a; let zb = length(c) - R; let s = sin(PI * u);
    return vec3f(l.x, KS + KL * (u + kneeSlide(a, zb) * u * (1.0 - u)), KZ + kneePadded(a, KS + KL * u, zb) + zb * kneeJut(a) * s * s * ramp(0.0, 3.0, zb));
  }
  let ca = cos(a); let sa = sin(a); let y = KS + KL + c.x * ca - c.y * sa; return vec3f(l.x, y, KZ + kneePadded(a, y, c.x * sa + c.y * ca - R));
}
// 伸ばした座標から、曲げた後の位置 (曲げる前の高さ, 軸からの前後) を求める
fn kneeFind(a: f32, q0: vec3f) -> vec2f {
  var q = q0; if (q0.z > KZ - 1.0) { let h = kneeBone(a, q.x, q.y).x; for (var i = 0; i < 3; i++) { q.z = q0.z + h * ramp(0.0, 3.0, q.z - KZ); } }
  let m = (q.y - KS) / KL; let on = m > 0.0 && m < 1.0; var zb = q.z - KZ; var y = q.y; let J = kneeJut(a);
  for (var i = 0; i < 5; i++) {
    var g = 1.0;
    if (on) { let k = kneeSlide(a, zb); let u = 2.0 * m / (1.0 + k + sqrt(max((1.0 + k) * (1.0 + k) - 4.0 * k * m, 0.0))); let s = sin(PI * u); y = KS + KL * u; g = 1.0 + J * s * s * ramp(0.0, 3.0, zb); }
    zb = (q.z - KZ - kneePad(a, y).x * ramp(-0.5, -4.0, zb)) / g;
  }
  return vec2f(y, zb);
}
fn kneeBent(K: vec2f, q0: vec3f) -> vec3f {
  let a = K.x; let q = vec3f(q0.x - K.y * spreadAt(q0.y), q0.yz);
  if (a < 0.01) { return q; } let b = kneeFind(a, q); if (q.y < KS) { return vec3f(q.xy, KZ + b.y); }
  let v = bend(vec2f(b.x, -b.y), KS, KL, a); return vec3f(q.x, v.x, KZ - v.y);
}
fn rampD(a: f32, b: f32, x: f32) -> f32 { let t = sat((x - a) / (b - a)); return 6.0 * t * (1.0 - t) / (b - a); }
// 伸ばした形での勾配を、曲げた後の向きへ直す。q は伸ばした座標
fn kneeTurn(K: vec2f, q: vec3f, g0: vec3f) -> vec3f {
  let a = K.x; let w = max(q.y - KS, 0.0); var g = vec3f(g0.x, g0.y + g0.x * K.y * w * (w + 8.0) / sq(w + 4.0), g0.z);
  if (a < 0.01) { return g; }
  if (q.z > KZ) { let x = q.x - K.y * spreadAt(q.y); let h = kneeBone(a, x, q.y); let z = q.z - KZ + h.x; g = vec3f(g.xy - g.z * h.yz * ramp(0.0, 3.0, z), g.z * (1.0 - h.x * rampD(0.0, 3.0, z))); }
  let b = kneeFind(a, vec3f(q.x - K.y * spreadAt(q.y), q.yz)); let zb = b.y; let P = kneePad(a, b.x); let s3 = ramp(-0.5, -4.0, zb);
  var gs = g.y + g.z * P.y * s3; var gz = g.z * (1.0 + P.x * rampD(-0.5, -4.0, zb));
  if (q.y < KS) { return vec3f(g.x, gs, gz); }
  let u = min((b.x - KS) / KL, 1.0);
  if (u < 1.0) {
    let R = KL / a; let s = sin(PI * u); let J = kneeJut(a); let r2 = ramp(0.0, 3.0, zb);
    gs = g.y * (1.0 + kneeSlide(a, zb) * (1.0 - 2.0 * u)) + g.z * (P.y * s3 + zb * J * r2 * PI * sin(TAU * u) / KL); gs *= R / max(R + zb, 2.0);
    gz += g.y * KL * u * (1.0 - u) * 0.86 * (1.0 - exp(-0.9 * a)) * rampD(0.0, 3.5, zb) + g.z * J * s * s * (r2 + zb * rampD(0.0, 3.0, zb));
  }
  let ph = u * a; let c = cos(ph); let s = sin(ph); return vec3f(g.x, gs * c + gz * s, gz * c - gs * s);
}

struct ToeLocal { p: vec3f, q: vec3f }  // p = (横, 上, 軸)

fn toeLocal(t: ToePose, pb: vec3f) -> vec3f {
  let r = pb - t.base.xyz;
  let cy = cos(t.ang.w); let sy = sin(t.ang.w);
  // ヨー: x+(内側)へ向く角
  let lx = r.x * cy - r.z * sy;
  let lz = r.x * sy + r.z * cy;
  var sv = vec2f(lz, r.y);
  sv = unbend(sv, -0.75, 1.9, t.ang.x);
  sv = unbend(sv, t.seg.x - 0.5, 1.0, t.ang.y);
  sv = unbend(sv, t.seg.y - 0.35, 0.7, t.ang.z);
  let w = t.seg.w * ramp(-0.5, 2.5, sv.x);
  let c = cos(w); let s = sin(w);
  return vec3f(lx * c + sv.y * s, -lx * s + sv.y * c, sv.x);
}

// 姿勢の構造体は大きいので、値渡しにせず必要な項目だけを読む
fn bodyInv(q: vec4f, o: vec4f, p: vec3f) -> vec3f {
  let b = qrot(qinv(q), p - o.xyz);
  let zy = unbend(vec2f(b.z, b.y - 2.0), 7.0, 5.0, o.w);
  return vec3f(b.x, zy.y + 2.0, zy.x);
}
fn legInv(q: vec4f, o: vec4f, p: vec3f) -> vec3f { return qrot(qinv(q), p - o.xyz); }
fn bodyLocal(P: FootPose, p: vec3f) -> vec3f { return bodyInv(P.bodyQ, P.bodyP, p); }
fn legLocal(P: FootPose, p: vec3f) -> vec3f { return legInv(P.legQ, P.legP, p); }

fn ellipsoid(p: vec3f, r: vec3f) -> f32 {
  let k0 = length(p / r); let k1 = length(p / (r * r));
  return k0 * (k0 - 1.0) / max(k1, 1e-4);
}
fn segDist(p: vec3f, a: vec3f, b: vec3f) -> vec2f {
  let pa = p - a; let ba = b - a;
  let h = sat(dot(pa, ba) / dot(ba, ba));
  return vec2f(length(pa - ba * h), h);
}

// 指の付け根(水かき)の線。内側ほど前方、足底側はさらに前へ出る
fn webCut(b: vec3f) -> f32 {
  let x = b.x;
  let line = 19.75 - 0.028 * sq(x - 1.6) - 0.085 * (1.6 - x) * step(x, 1.6) * 1.0;
  return (b.z - line - 0.22 * (1.2 - b.y)) * 0.96;
}

struct FootD { skin: f32, hull: f32 }
var<private> taut = false;   // 編地のように、隣り合う趾の先どうしを張って結ぶか
var<private> span: f32 = 0.95;   // 隣り合う趾の間に渡す幅。編地は広く、靴の木型は狭い

// 張った編地: 隣り合う趾の先を結ぶ、丸い縁の帯。a, b = それぞれの趾の軸で測った同じ点
fn webbing(i: u32, a: vec3f, b: vec3f) -> f32 {
  if (a.x * b.x >= 0.0) { return 1e3; }
  let s0 = a.x / (a.x - b.x); let s = s0 * s0 * (3.0 - 2.0 * s0); let h0 = (2u + i) * LOFT_SIZE; let h1 = h0 + LOFT_SIZE;
  let r0 = h0 + 8u + (u32(tab[h0]) - 1u) * ROW; let r1 = h1 + 8u + (u32(tab[h1]) - 1u) * ROW;
  let T = mix(vec4f(tab[r0 + 1u], tab[r0 + 3u], tab[h0 + 5u], tab[h0 + 6u]), vec4f(tab[r1 + 1u], tab[r1 + 3u], tab[h1 + 5u], tab[h1 + 6u]), s);   // 中心の高さ, 半分の厚み, 先の丸みの始まりと長さ
  let q = mix(a.yz, b.yz, s); let dip = 16.0 * sq(s * (1.0 - s));   // 間の中ほどは、わずかにたわむ
  // 趾の真上と付け根では効かせず、境目に折れ線を作らない
  let off = 0.5 * ramp(0.30, 0.0, min(s0, 1.0 - s0)) + 0.5 * ramp(1.8, 0.6, q.y);
  return (length(vec2f(q.x - T.x, max(q.y - T.z + 0.10 * dip, 0.0) * T.y / T.w)) - T.y * (0.97 - 0.10 * dip)) * 0.9 + off;
}
fn arc(th: f32, c: f32, w: f32) -> f32 { let d = (th - c * PI / 180.0 + 3.0 * PI) % TAU - PI; return exp(-sq(d / (w * PI / 180.0))); }
fn band(y: f32, a: f32, b: f32, e: f32) -> f32 { return ramp(a - e, a + e, y) * ramp(b + e, b - e, y); }
fn bump(p: vec3f, c: vec3f, r: vec3f) -> f32 { let q = (p - c) / r; return exp(-dot(q, q)); }
// 足首の起伏(下腿の座標)。正で盛り上がる(cm)。継ぎ目の上下で同じ式を使い、段差を作らない
// 後ろはアキレス腱が一本の稜線になり、両わきがくるぶしとの間で深くくぼむ。前は内寄りを前脛骨筋の腱が通る
fn ankleForm(l: vec3f) -> f32 {
  if (l.y < 3.0 || l.y > 22.0 || l.z > 12.0) { return 0.0; }
  let th = atan2(l.z - 5.0, l.x); var h = 0.0;
  h -= 0.30 * band(l.y, 7.2, 16.0, 3.0) * (arc(th, -48.0, 19.0) + arc(th, -132.0, 19.0));
  h += 0.07 * band(l.y, 7.5, 18.0, 2.5) * arc(th, -90.0, 12.0);
  h += 0.11 * band(l.y, 8.5, 17.0, 2.5) * arc(th, 76.0, 10.0) - 0.09 * band(l.y, 8.0, 15.0, 2.5) * (arc(th, 46.0, 13.0) + arc(th, 112.0, 14.0));
  // くるぶしの下の縁
  h -= 0.20 * (bump(l, vec3f(2.5, 5.6, 5.5), vec3f(1.3, 1.0, 1.7)) + bump(l, vec3f(-2.5, 4.7, 4.4), vec3f(1.3, 1.0, 1.7)));
  return h * shape.tendon.z;
}
// 足と下腿の距離場の継ぎ目の傾き。ふだんは 0 で水平。finalize で一度だけ求めて touch.w に置く
// 足首を強く伸ばすと踵が継ぎ目より上へ来るので、後ろ上がり(正)にする
// 足首を深く曲げて趾を反らすと趾先が継ぎ目より上へ来るので、前上がり(負)にする。傾けないと、はみ出した先が切り落とされる
fn seamHeel(f: u32) -> f32 {
  let h = legInv(pose[f].legQ, pose[f].legP, qrot(pose[f].bodyQ, vec3f(0.0, 5.2, 0.2)) + pose[f].bodyP.xyz);
  return clamp((h.y + 2.6 - LCUT) / max(9.0 - h.z, 4.0), 0.0, 1.2);
}
fn seamFit(f: u32) -> f32 {
  let heel = seamHeel(f); if (heel > 0.0) { return heel; }
  var e = 0.0;
  for (var i = 0u; i < 5u; i++) { let n = pose[f].nailC[i]; let q = legInv(pose[f].legQ, pose[f].legP, n.xyz); e = max(e, (q.y + n.w + 0.9 - LCUT) / max(q.z - 1.0, 5.0)); }
  return -min(e, 1.2);
}
// 靴の木型を作る時。革は張って渡るので、くるぶしやアキレス腱の細かな起伏を写さない。木型の姿勢は finalize を通らないので、傾きもその場で求める
var<private> lastForm = false;
fn seamTilt(f: u32) -> f32 { if (lastForm) { return seamHeel(f); } return pose[f].touch.w; }
// 傾ける支点。後ろ上がりでは足の甲の側、前上がりでは脚の後ろ側に置き、反対側の継ぎ目を動かさない
fn seamPivot(e: f32) -> f32 { return select(1.0, 9.0, e > 0.0); }
fn seamY(e: f32, l: vec3f) -> f32 { return LCUT + e * (seamPivot(e) - l.z); }
// 皮膚表面と、布・靴型の土台になる滑らかな外包
fn footSDF(f: u32, p: vec3f) -> FootD {
  let bq = pose[f].bodyQ; let bp = pose[f].bodyP; let lp = pose[f].legP;
  let b0 = bodyInv(bq, bp, p);
  // 軟組織の変位を差し引いた静止座標で断面を評価する
  var b = b0;
  let l = legInv(pose[f].legQ, lp, p);
  var d = 1e3;
  // なめらかな結合(幅 3.4 と 1.4)が届かない場所では、足部・下腿の断面を評価しない。表面近傍の値は変わらない
  let web = webCut(b0);
  if (web > 2.4) { d = web; }
  else if (b0.y > 16.5) { d = b0.y - 11.0; }
  else {
    if (b0.y < 2.25 && b0.z < 20.5) { b -= softBody(f, b0).xyz; }
    d = loft(0u, b.x, b.y, b.z).d;
    d = smax(d, webCut(b), 0.9);
  }
  // 下腿の距離場との継ぎ目では、足部の影響を消して下腿の断面だけにする
  let cut = max(seamY(seamTilt(f), l), LCUT); d += 6.0 * ramp(cut - 2.2, cut, l.y);
  // 腱: 足首前面から各趾へ走る稜線。収縮時に盛り上がる
  var dl = l.z - 9.5;
  if (l.z < 15.5) { dl = loft(1u, l.x, l.z, l.y).d; }
  d = smin(d, dl, 3.4);
  // 内果は前上方・外果は後下方にずれる
  let mal = shape.tendon.y;   // くるぶしを横へ出す量
  if (lastForm) {
    d = smin(d, ellipsoid(l - vec3f(1.52 + mal, 8.5, 5.9), vec3f(1.10, 3.0, 1.45)), 2.2); d = smin(d, ellipsoid(l - vec3f(-1.64 - mal, 7.6, 4.7), vec3f(1.00, 3.1, 1.10)), 2.0);
  } else {
    // 上側は骨に沿って長く消え、下側は丸く終わる
    let my = l.y - 8.5; let ly = l.y - 7.6;
    let mm = ellipsoid(vec3f(l.x - 1.60 - mal, my * select(1.0, 0.55, my > 0.0), l.z - 5.9), vec3f(1.12, 1.9, 1.25));
    let lm = ellipsoid(vec3f(l.x + 1.76 + mal, ly * select(1.0, 0.55, ly > 0.0), l.z - 4.7), vec3f(1.08, 1.8, 1.02));
    d = smin(d, mm, 1.05);
    d = smin(d, lm, 0.95);
    if (abs(d) < 2.0) { d -= ankleForm(l); }
  }
  // 踵骨隆起とアキレス腱の付着部をなだらかにつなぐ
  if (d < 1.6 && shape.tendon.x > 0.0) { d -= tendonRelief(f, lp.w, b); }

  var toe = 1e3; var toeH = 1e3; let bl = qrot(qinv(bq), p - bp.xyz);
  var qb = vec3f(0.0); var had = false;
  for (var i = 0u; i < 5u; i++) {
    let hb = had; let qa = qb; had = false;
    // 趾の付け根は足部とともに動くので、足部の回転を戻した座標のまま距離を測れる
    let far = distance(bl, pose[f].toes[i].base.xyz) - pose[f].toes[i].seg.z - 1.2;
    if (far > 1.2) { toe = min(toe, far); toeH = min(toeH, far); continue; }
    let tp = pose[f].toes[i];
    var q = toeLocal(tp, b0);
    if (q.z < -1.4) { continue; }
    had = true; qb = q; if (taut && hb && q.z > 0.5) { toeH = smin(toeH, webbing(i - 1u, qa, q), 0.5); }
    // 隣の趾より外側にある断面は、結合幅の外なので距離の下限だけを使う
    let sx = abs(q.x) - 1.5 * tp.base.w;
    if (sx > 1.6) { toe = min(toe, sx); toeH = min(toeH, sx); continue; }
    if (q.y < 0.4 && q.z > 1.5) { q -= softToe(f, i, q).xyz; }
    var t = loft(2u + i, q.x, q.y, q.z).d;
    // 付け根は足部の中へ細く消し、外側縁に段差を残さない
    t += 1.1 * sq(sat((0.9 - q.z) / 2.2));
    t = toeRelief(i, tp, q, t);
    toe = min(toe, t);
    // 布は趾の先では隣の趾まで張って渡り、付け根では足に沿う。付け根まで広く溶かすと、布がふくらんで段になる
    if (taut) { t += 1.2 * sq(sat((0.9 - q.z) / 2.2)); }
    toeH = smin(toeH, t, select(span, mix(0.8, span, ramp(0.9, 2.4, q.z)), taut));
  }
  let hull = smin(d, toeH, select(1.4, 0.9, taut));
  d = smin(d, toe, 0.85);
  return FootD(d, hull);
}

// 伸筋腱の稜線(足部座標)
fn tendonRelief(f: u32, act: f32, b: vec3f) -> f32 {
  if (b.y < 1.5) { return 0.0; }
  let k = shape.tendon.x * (0.35 + act);
  var h = 0.0;
  let root = vec2f(0.45, 8.6);
  for (var i = 0u; i < 5u; i++) {
    let m = pose[f].toes[i].base.xyz;
    let a = root + vec2f((f32(i) - 1.6) * -0.24, 0.0);
    let t = sat((b.z - a.y) / (m.z + 0.8 - a.y));
    // 根元で束ね、遠位で扇状に開く
    let cx = mix(a.x, m.x, t * (0.72 + 0.28 * t));
    let w = mix(0.24, 0.2, t) * select(1.0, 1.35, i == 0u);
    let amp = select(0.078, 0.125, i == 0u) * ramp(0.0, 0.25, t) * (1.0 - ramp(0.82, 1.0, t));
    h += amp * exp(-sq((b.x - cx) / w)) * select(1.0, 0.55, i == 4u);
  }
  return h * k * ramp(1.8, 3.0, b.y);
}

// 爪甲の上面の高さ(横断方向は半径 R の円弧、軸方向は二次曲線)
fn nailTop(i: u32, u: f32, s: f32) -> f32 {
  let a = shape.nail[i]; let b = shape.nailH[i];
  let ds = s - a.x;
  let R = a.w;
  return b.x + b.y * ds - b.z * ds * ds - (R - sqrt(max(R * R - u * u, 0.02)));
}

// 甘皮線: 中央はなだらかで側縁へ向かって急に立ち上がる
fn cuticleCurve(k: f32) -> f32 { let a = min(k * k, 1.2); return 0.16 * a + 0.30 * a * a; }

// 爪を収める窪みと、爪郭(縁の皮膚)の盛り上がり
fn toeRelief(i: u32, tp: ToePose, q: vec3f, t0: f32) -> f32 {
  let k = tp.base.w;
  let n = shape.nail[i];
  if (q.y < 0.0 || abs(t0) > 0.6 || q.z < n.x - 2.2 * n.y) { return t0; }
  let v = (q.z - n.x) / n.y;
  // 爪の外形(近位は丸い)からの符号付き距離
  let kx = q.x / n.z;
  let side = abs(q.x) - n.z; let prox = (n.x - n.y + n.z * cuticleCurve(kx)) - q.z;
  let e = smax(side, prox * 0.8, 0.34 * n.z);
  let top = nailTop(i, clamp(q.x, -n.z * 1.1, n.z * 1.1), q.z);
  let up = ramp(0.05, 0.3, q.y);
  // 爪床: 爪甲のすぐ下まで皮膚を下げる
  let bed = (q.y - top + 0.055 * k) * 0.92;
  let fend = ramp(1.35, 0.95, v);
  let inside = ramp(0.045 * k, -0.075 * k, e) * up * fend;
  // 爪郭: 側面と近位で爪の縁よりわずかに高く巻き込む
  let front = ramp(1.0, 0.45, v);
  let lip = (q.y - top - 0.03 * k * mix(1.0, 0.5, sat(-v))) * 0.92;
  let rim = exp(-sq((e - 0.11 * k) / (0.10 * k))) * up * front;
  var t = mix(t0, smin(t0, max(lip, t0 - 0.10 * k), 0.12 * k), rim);
  t = mix(t, max(bed, -0.4), inside);
  return t;
}
