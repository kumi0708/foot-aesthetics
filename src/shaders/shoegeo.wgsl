// 中底の側面形。踵座・ふまず・前足部の3区間を滑らかにつなぐ。物理の接地面と靴の造形で共有する
// 足首に巻く帯のある靴か
fn shoeRing(B: vec4f, strap: f32) -> bool { return B.x == 3.0 || B.x == 9.0 || (strap > 0.55 && (B.x == 1.0 || B.x == 2.0 || B.x == 4.0 || B.x == 5.0 || B.x == 8.0)); }
// 履き口から真上へ抜く、足首を包む靴か
fn isBoot(k: f32) -> bool { return k == 7.0 || k > 10.5; }
// 革の細かな寄り。L = 伸ばした脚の座標
fn slouch(L: vec3f) -> f32 {
  let a = atan2(L.z - 4.9, L.x); let w = 1.3 * sin(a + 0.7) + 0.8 * sin(a * 2.0 - 0.4) + 0.35 * sin(a * 3.0 + L.y * 0.35);
  let s = 0.5 + 0.5 * sin(L.y * 1.75 + w); let t = 0.5 + 0.5 * sin(L.y * 2.9 - 1.4 * w + 2.0);
  return (0.72 * s * s * (3.0 - 2.0 * s) + 0.28 * t);
}
// 長いブーツの筒が、脚からどれだけ離れて立つか(cm)
fn bootEase(k: f32, L: vec3f, E: f32) -> f32 {
  let y = L.y; var e = 0.0;
  // 足首の前後に寄る浅いしわ
  let crease = 0.07 * ramp(7.0, 9.5, y) * ramp(16.5, 12.5, y) * (0.5 + 0.5 * sin(y * 3.6 + 0.9 * sin(atan2(L.z - 4.9, L.x) * 2.0)));
  if (k == 11.0) { e = 0.10 * ramp(6.0, 11.0, y) + 0.55 * E * ramp(13.0, 23.0, y); }
  else if (k == 12.0) { e = 0.10 * ramp(6.0, 11.0, y) + 0.60 * E * ramp(17.0, 38.0, y); }
  else if (k == 13.0) { e = 0.34 * ramp(6.0, 13.0, y) * ramp(30.0, 18.0, y) + (0.22 + 0.75 * E) * ramp(15.0, 36.0, y); }
  else if (k == 14.0) { e = 0.16 * ramp(6.0, 11.0, y) + 0.5 * E * ramp(12.0, 23.0, y); }
  else if (k == 15.0) { e = 0.42 * ramp(6.0, 13.0, y) * ramp(28.0, 18.0, y) + (0.40 + 0.9 * E) * ramp(14.0, 29.0, y); }
  else if (k == 16.0) { e = 0.16 * ramp(6.0, 10.0, y) + (0.40 + 0.35 * E) * slouch(L) * ramp(7.5, 11.5, y) * ramp(33.0, 27.0, y) + (0.25 + 0.7 * E) * ramp(12.0, 31.0, y); }
  else if (k == 17.0) { e = 0.04 * ramp(6.0, 11.0, y) + 0.30 * E * ramp(36.0, 53.0, y); }
  else if (k == 19.0) { e = 0.05 * ramp(6.0, 11.0, y) + 0.45 * E * ramp(12.5, 17.5, y); }
  else { e = 0.02 * ramp(6.0, 11.0, y) + 0.24 * E * ramp(46.0, 62.0, y); }
  // 踵の丸みからふくらはぎまで、腱のくびれを埋めて後ろの線を通す
  let fill = 0.75 * ramp(6.0, 11.0, y) * ramp(25.0, 11.5, y) * ramp(1.0, -2.6, L.z - 4.9);
  return e + fill + crease * select(1.0, 0.35, k > 16.5);
}
// 編み上げの靴ひも。q = 靴の座標, d = 木型までの距離。甲からすねの前まで、面に沿う1本の目盛りで並べる
fn laceU(q: vec3f) -> vec2f { let u = (q.y - q.z) * 0.7071; return vec2f(u, q.x - mix(0.55, 0.05, ramp(-5.0, 1.0, u))); }
const LACEP = 1.22;
fn laceD(q: vec3f, d: f32, top: f32) -> f32 {
  if (d > 1.2 || q.z < 6.0) { return 1e3; }
  let g = laceU(q); let n = clamp(round(g.x / LACEP), -6.0, floor((top - 9.5) * 0.7071 / LACEP)); let v = g.x - n * LACEP; let s = select(1.0, -1.0, (i32(n) & 1) == 0);
  let a = length(vec2f((v + 0.30 * g.y * s) * 0.95, d - 0.36)) - 0.115; let b = length(vec2f((v - 0.30 * g.y * s) * 0.95, d - 0.28)) - 0.115;
  return max(min(a, b), abs(g.y) - 1.45) * 0.9;
}
fn heelZ(H: f32) -> f32 { return 16.2 - sqrt(max(13.4 * 13.4 - H * H, 1.0)); }
fn insoleY(z: f32, H: f32, plat: f32) -> f32 {
  let zh = heelZ(H); let t = sat((z - zh - 0.8) / (15.4 - zh));
  let s = 1.0 - t * t * (3.0 - 2.0 * t);
  return plat + mix(1.0 - t, s, 0.62) * H + 0.3 * sq(sat((z - 18.5) / 6.0));
}
// 靴ローカルの中底に対する、足ローカルの点の接地高。靴が無い場所では床(0)
fn groundAt(sh: vec4f, S: ShoePose, x: vec3f) -> f32 {
  if (sh.w < 0.5) { return 0.0; }
  let b = S.p.xyz + qrot(S.q, vec3f(0.0, 0.0, 16.2)) - vec3f(0.0, 0.0, 16.2);
  let z = (x.z - b.z) / max(S.a.z, 0.5);
  if (sh.z < 0.999) {
    let I0 = insoleY(z, sh.x, sh.y);
    if (abs(x.x - b.x) > 4.6 || z < heelZ(sh.x) - 2.6 || z > 25.5 || x.y < I0 - 1.0) { return 0.0; }
    return I0;
  }
  // 履いている間は、靴とともに傾く中底までの高さを使う
  if (S.a.y > 0.5) { let q = shoeLocal(S, x); return x.y + (insoleY(q.z, sh.x, sh.y) - q.y) * S.a.z; }
  return insoleY(z, sh.x, sh.y);
}
// 骨の接触点は静止位置から中底の対応点が決まる。靴の姿勢を経由しないので発振しない
fn boneGround(sh: vec4f, S: ShoePose, x: vec3f, rz: f32) -> f32 {
  if (sh.w < 0.5 || sh.z < 0.999) { return groundAt(sh, S, x); }
  return insoleY(select(rz, 16.2 - (16.2 - rz) * sqrt(max(1.0 - sq(sh.x / 13.4), 0.0)), rz < 16.2), sh.x, sh.y);
}
