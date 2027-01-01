// 布の座標系: 下腿の軸 → 踵の円弧 → 足の軸 → つま先のキャップ、を一本の経路 t とし、周方向を theta とする
const CT = 78; const CA = 40; const CN = 3120;
const CLEN = 37.75; const CTOP = 22.5; const CCY = 8.2; const CCZ = 10.2; const CR = 5.2;
const SPAN = 1.7;   // 趾の先で、隣の趾と溶け合う幅
const CZC = 21.4; const CRC = 2.5;
fn footAxisY(z: f32) -> f32 { return mix(3.0, 1.15, ramp(10.2, 19.0, z)); }

// 静止座標 → (t, theta, 半径)
fn sockCoord(p: vec3f) -> vec3f {
  let a = CTOP - CCY; let b = a + CR * PI * 0.5;
  if (p.y > CCY) { let v = p.z - (CCZ - CR); return vec3f(CTOP - p.y, atan2(v, p.x), length(vec2f(v, p.x))); }
  if (p.z < CCZ) {
    let d = vec2f(CCZ - p.z, CCY - p.y); let v = CR - length(d);
    return vec3f(a + atan2(d.y, d.x) * CR, atan2(v, p.x), length(vec2f(v, p.x)));
  }
  let v = p.y - footAxisY(p.z); let r = length(vec2f(v, p.x));
  var t = b + p.z - CCZ;
  if (p.z > CZC) { t = b + CZC - CCZ + atan2(p.z - CZC, r) * CRC; }
  return vec3f(t, atan2(v, p.x), length(vec3f(v, p.x, max(p.z - CZC, 0.0))));
}
fn sockPoint(t: f32, th: f32, r: f32) -> vec3f {
  let a = CTOP - CCY; let b = a + CR * PI * 0.5; let c = cos(th); let s = sin(th);
  if (t < a) { return vec3f(c * r, CTOP - t, CCZ - CR + s * r); }
  if (t < b) { let ph = (t - a) / CR; let q = CR - s * r; return vec3f(c * r, CCY - sin(ph) * q, CCZ - cos(ph) * q); }
  let z = t - b + CCZ;
  if (z < CZC) { return vec3f(c * r, footAxisY(z) + s * r, z); }
  let ph = min((z - CZC) / CRC, PI * 0.5);
  return vec3f(c * r * cos(ph), footAxisY(CZC) + s * r * cos(ph), CZC + r * sin(ph));
}
// 布の座標は立ち姿の足で決めてある。趾の曲げ角を a0 から a1 へ置き換えて、曲がった趾の上の点と立ち姿の点を行き来する
fn toeTurn(f: u32, b: vec3f, a0: array<vec3f, 5>, a1: array<vec3f, 5>) -> vec3f {
  if (b.z < 14.0) { return b; }   // 趾の付け根より後ろは曲がらない
  var lx = array<f32, 5>(); var near = 1e3;
  for (var i = 0; i < 5; i++) {
    let w = pose[f].toes[i].ang.w; let r = b - pose[f].toes[i].base.xyz;
    lx[i] = sq(r.x * cos(w) - r.z * sin(w)); near = min(near, lx[i]);
  }
  // 隣り合う趾の動きを横の距離でなめらかに混ぜる
  var o = vec3f(0.0); var ws = 0.0;
  for (var i = 0; i < 5; i++) {
    let w = exp((near - lx[i]) * 1.5) - 0.03; if (w <= 0.0) { continue; }
    let T = pose[f].toes[i]; let c = cos(T.ang.w); let s = sin(T.ang.w); let r = b - T.base.xyz; let z = r.x * s + r.z * c;
    var v = unbend(unbend(unbend(vec2f(z, r.y), -0.75, 1.9, a0[i].x), T.seg.x - 0.5, 1.0, a0[i].y), T.seg.y - 0.35, 0.7, a0[i].z);
    v = bend(bend(bend(v, T.seg.y - 0.35, 0.7, a1[i].z), T.seg.x - 0.5, 1.0, a1[i].y), -0.75, 1.9, a1[i].x);
    o += vec3f((v.x - z) * s, v.y - r.y, (v.x - z) * c) * w; ws += w;
  }
  return b + o / ws;
}
fn toeRestAng() -> array<vec3f, 5> { let r = shape.toeRest; return array<vec3f, 5>(r[0].xyz, r[1].xyz, r[2].xyz, r[3].xyz, r[4].xyz); }
fn toeNowAng(f: u32) -> array<vec3f, 5> { return array<vec3f, 5>(pose[f].toes[0].ang.xyz, pose[f].toes[1].ang.xyz, pose[f].toes[2].ang.xyz, pose[f].toes[3].ang.xyz, pose[f].toes[4].ang.xyz); }
// 趾を覆う補強。付け根の弧に沿って切り替わる。b は立ち姿の足部座標
fn toeCap(b: vec3f) -> f32 { let x = b.x - 1.6; return ramp(0.10, 0.45, b.z - (19.55 - 0.028 * x * x + 0.085 * min(x, 0.0))); }
// つま先の縫い目。趾の先を親趾側から小趾側へ横切る
fn toeSeam(b: vec3f) -> f32 { return ramp(0.075, 0.03, abs(b.y - 0.80 - 0.09 * b.x)) * ramp(20.6, 21.3, b.z + 0.10 * max(-b.x, 0.0) * 3.0); }
// 足部座標の点 → 布の経路を決めた立ち姿での位置
fn sockRest(f: u32, b: vec3f) -> vec3f { return toeTurn(f, b, toeNowAng(f), toeRestAng()); }
// (浮き, 縦ひずみ, 横ひずみ, 皺)
fn clothRead(f: u32, t: f32, th: f32) -> vec4f {
  let u = clamp(t / CLEN, 0.0, 1.0) * f32(CT - 1); let v = fract(th / TAU + 1.0) * f32(CA);
  let iu = i32(floor(u + 0.5)); let iv = i32(floor(v + 0.5)); let fu = u + 0.5 - f32(iu); let fv = v + 0.5 - f32(iv);
  let wu = vec3f(0.5 * sq(1.0 - fu), 0.75 - sq(fu - 0.5), 0.5 * fu * fu);
  let wv = vec3f(0.5 * sq(1.0 - fv), 0.75 - sq(fv - 0.5), 0.5 * fv * fv);
  var r = vec4f(0.0);
  for (var j = 0; j < 3; j++) { let y = clamp(iu + j - 1, 0, CT - 1);
    for (var i = 0; i < 3; i++) { r += wu[j] * wv[i] * cloth[i32(f) * CN + y * CA + (iv + i - 1 + CA) % CA]; } }
  return r;
}
