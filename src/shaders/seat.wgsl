// 座る動作と見下ろす視点で使う、ひざ上丈の服と腰かけ。太ももの上端から先を服で包む
// frame.strip = (照明の行, 腰かけの前後, 腰かけが有るか, 服の現れる度合い)
const SEATH = 41.0;
struct SHit { t: f32, part: u32 }   // part: 0 = 腰かけ, 1 = 服, 9 = 無し
var<private> lapTop: f32 = 58.0;    // 胴を切る高さ(骨盤から)
fn stoolD(p: vec3f) -> f32 {
  let q = abs(p - vec3f(0.0, SEATH * 0.5, frame.strip.y)) - vec3f(20.0, SEATH * 0.5, 17.0) + 1.1;
  return length(max(q, vec3f(0.0))) + min(max(q.x, max(q.y, q.z)), 0.0) - 1.1;
}
// 布のしわ。腰の折れ目から太ももへ向かう引きつれと、裾のゆるい波
fn lapFold(u: f32, v: f32) -> f32 {
  let w = sin(u * 0.31 + 1.3) * 1.6 + sin(u * 0.13 - v * 0.21) * 1.9;
  let a = 0.5 + 0.5 * sin(v * 0.62 + abs(u) * 0.34 + w); let b = 0.5 + 0.5 * sin(u * 0.85 + v * 0.16 + sin(v * 0.3) * 1.4);
  return 0.26 * a * a * ramp(5.0, 15.0, v) + 0.12 * b * ramp(16.0, 2.0, v);
}
struct Lap { d: f32, c: f32, trunk: f32, body: f32 }   // 太ももを包む布, 裾の切り口(正 = 裾より先), 腰と胴, 骨盤からの高さ
fn lapD(p: vec3f) -> Lap {
  let A0 = pose[0].lap[0]; let B0 = pose[0].lap[1]; let A1 = pose[1].lap[0]; let B1 = pose[1].lap[1];
  let e0 = B0.xyz - A0.xyz; let e1 = B1.xyz - A1.xyz; let l0 = length(e0); let l1 = length(e1);
  let s0 = dot(p - A0.xyz, e0) / l0; let s1 = dot(p - A1.xyz, e1) / l1; let h0 = clamp(s0 / l0, -0.3, 1.0); let h1 = clamp(s1 / l1, -0.3, 1.0);
  let d0 = length(p - A0.xyz - e0 * h0) - mix(A0.w, B0.w, h0); let d1 = length(p - A1.xyz - e1 * h1) - mix(A1.w, B1.w, h1);
  let k = sat(0.5 + 0.5 * (d1 - d0) / 9.0); let s = mix(s1, s0, k);
  let C = 0.5 * (B0.xyz + B1.xyz); let side = normalize(B1.xyz - B0.xyz);
  // 自分視点で見下ろす間は、胴を低く細くして、ひざと足もとを隠さない
  let v = frame.camPos.xyz - C; let own = ramp(0.80, 0.93, v.y / length(v)) * ramp(30.0, 42.0, v.y);
  var q = p - C; let y = clamp(q.y, 1.0, mix(70.0, 1.5, own)); let wide = mix(1.45, 1.30, ramp(4.0, 22.0, y));
  let b = vec3f(q.x / wide, q.y - y, q.z - mix(1.5, -2.5, own)); let trunk = length(b) - mix(mix(mix(10.6, 7.6, ramp(2.0, 19.0, y)), 9.4, ramp(20.0, 42.0, y)), 8.8, own);
  return Lap(smin(d0, d1, 6.5) - lapFold(dot(q, side), s), -s, trunk, q.y);
}
fn dressD(p: vec3f) -> f32 {
  let L = lapD(p); let d = max(max(L.d, L.c), -max(L.d + 0.34, -(L.c + 7.0)));   // 裾の中は空洞にする
  return max(smin(d, L.trunk, max(7.0 * ramp(-3.0, -12.0, L.c), 0.05)), max(L.body - lapTop, -p.y));
}
fn seatHit(o: vec3f, d: vec3f, t0: f32, tmax: f32, steps: i32) -> SHit {
  var h = SHit(tmax, 9u);
  if (frame.strip.z > 0.5) {
    let bx = boxHit(o, d, vec3f(-20.1, 0.0, frame.strip.y - 17.1), vec3f(20.1, SEATH, frame.strip.y + 17.1)); var t = max(bx.x, t0); let te = min(bx.y, h.t);
    for (var i = 0; i < 24 && t < te; i++) { let v = stoolD(o + d * t); if (v < 0.01) { h = SHit(max(t, 1e-4), 0u); break; } t += max(v, 0.02); }
  }
  if (frame.strip.w > 0.0) {
    let A0 = pose[0].lap[0]; let B0 = pose[0].lap[1]; let A1 = pose[1].lap[0]; let B1 = pose[1].lap[1]; let m = vec3f(1.0);
    var lo = min(min(A0.xyz - A0.w, B0.xyz - B0.w), min(A1.xyz - A1.w, B1.xyz - B1.w)) - m * 2.0; var hi = max(max(A0.xyz + A0.w, B0.xyz + B0.w), max(A1.xyz + A1.w, B1.xyz + B1.w)) + m * 2.0;
    let C = 0.5 * (B0.xyz + B1.xyz); lo = min(lo, C - vec3f(17.0, 12.0, 14.0)); hi = max(hi, C + vec3f(17.0, lapTop + 0.1, 16.0));
    let bx = boxHit(o, d, lo, hi); var t = max(bx.x, t0); let te = min(bx.y, h.t);
    for (var i = 0; i < steps && t < te; i++) { let v = dressD(o + d * t); if (v < 0.008 + 0.06 * sq(f32(i) / f32(steps))) { h = SHit(max(t, 1e-4), 1u); break; } t += max(v * 0.6, 0.02); }
  }
  return h;
}
fn seatN(part: u32, p: vec3f) -> vec3f {
  let e = vec2f(0.06, -0.06); let a = e.xyy; let b = e.yyx; let c = e.yxy; let d = e.xxx;
  if (part == 0u) { return normalize(a * stoolD(p + a) + b * stoolD(p + b) + c * stoolD(p + c) + d * stoolD(p + d)); }
  return normalize(a * dressD(p + a) + b * dressD(p + b) + c * dressD(p + c) + d * dressD(p + d));
}
fn seatAlb(part: u32) -> vec3f { return select(vec3f(0.021, 0.019, 0.023), mix(look.bgA.rgb, vec3f(0.46, 0.43, 0.40), 0.55), part == 0u); }
