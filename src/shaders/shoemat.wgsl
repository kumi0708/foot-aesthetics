// 靴の材質: エナメル / レザー / スエード / サテン / 透明樹脂 / メタリック / ゴム
struct ShoeSurf { albedo: vec3f, rough: f32, metal: f32, coat: f32, coatR: f32, grad: vec3f, fuzz: f32, aniso: f32 }
var<private> bootL: vec3f;            // 長いブーツの、伸ばした脚の座標での位置
var<private> bootOn: bool = false;
fn line(x: f32, w: f32, px: f32) -> f32 { let e = max(px, 0.012); return ramp(w + e, w - e, abs(x)) * min(1.0, 2.0 * w / e); }
// ファスナー・縫い目・鳩目・帯。種類ごとの仕立て
fn bootTrim(f: u32, k: u32, q: vec3f, cut: f32, px: f32, o: ptr<function, ShoeSurf>) {
  let L = bootL; let a = atan2(L.z - 4.9, L.x); let col = (*o).albedo; let near = ramp(0.09, 0.02, px);
  let R = max(length(vec2f(L.x, L.z - 4.9)), 2.0);
  // 溝: 両わきがわずかに盛り上がり、中央が沈む
  if (L.y > 7.5) {
    let back = (fract((a + PI * 0.5) / TAU + 0.5) - 0.5) * TAU * R;
    // 後ろのファスナー。開くと左右の布と歯に分かれる
    let w = abs(back); let zy = shoeP[f].z.y; let on = ramp(6.0, 6.6, L.y) * step(cut, -0.35);
    if (w < 0.42 && on > 0.0) {
      (*o).grad.x += sign(back) * 0.5 * exp(-sq((w - 0.30) / 0.05)) * near; (*o).albedo *= 1.0 - 0.5 * ramp(0.26, 0.20, w); if (w < 0.24) { (*o).coat *= 0.3; (*o).rough = max((*o).rough, 0.45); }
      if (w < 0.10) { let t = ramp(0.15, 0.35, abs(fract(L.y * 3.4 + select(0.0, 0.5, back > 0.0 && SHOE_OPEN && L.y > zy)) - 0.5)); (*o).metal = 0.9; (*o).coat = 0.0; (*o).rough = 0.30; (*o).albedo = mix(vec3f(0.10), vec3f(0.72, 0.70, 0.66), mix(0.6, t, near)); }
      // 引き手
      let v = L.y - zy; let tab = max(w - mix(0.13, 0.20, ramp(-1.5, 0.0, v)), max(v - 0.35, -1.6 - v));
      if (tab < 0.0) { (*o).metal = 1.0; (*o).coat = 0.0; (*o).rough = 0.22; (*o).albedo = vec3f(0.80, 0.77, 0.72) * ramp(0.0, -0.05, tab); (*o).grad = vec3f(0.0); }
    }
  }
  if (k == 13u) {
    // 履き口の帯と、足首の尾錠
    for (var i = 0; i < 2; i++) {
      let y = L.y - 9.8 - 0.12 * (L.z - 5.0); var v = select(cut + 2.2, y, i == 1); if (abs(v) > 0.9 || L.y < 7.5 || (i == 0 && L.y < BLB)) { continue; }
      let h = 0.62; (*o).grad.y += (sign(v) * 0.55 * exp(-sq((abs(v) - h) / 0.06))) * near; (*o).albedo *= 1.0 - 0.45 * line(abs(v) - h - 0.05, 0.05, px) - 0.25 * line(abs(v) - h + 0.14, 0.02, px);
      let u = (fract((a - PI * 0.80) / TAU + 0.5) - 0.5) * TAU * R; let b = max(abs(u) - 0.55, abs(v) - 0.80);
      if (abs(b) < 0.10 || (abs(v) < 0.06 && u > -0.1 && u < 0.5)) { (*o).metal = 1.0; (*o).rough = 0.2; (*o).coat = 0.0; (*o).albedo = vec3f(0.86, 0.78, 0.58); }
    }
  }
  if (k == 14u) {
    // 羽根の縁、縫い目、鳩目
    let g = laceU(q); let w = abs(g.y); let n = round(g.x / LACEP); let e = length(vec2f(g.x - n * LACEP, w - 1.50));
    if (q.z > 6.0 && cut < -0.3 && n > -6.5 && q.y > insoleY(q.z, look.shoeB[f].y, look.shoeB[f].z) + 2.2) {
      (*o).albedo *= 1.0 - 0.6 * line(w - 0.95, 0.04, px); (*o).grad.x += sign(g.y) * 0.5 * exp(-sq((w - 0.97) / 0.06)) * near;
      (*o).albedo = mix((*o).albedo, col * 0.45 + 0.05, 0.7 * line(w - 2.05, 0.03, px) * ramp(0.5, 0.35, abs(fract(g.x * 5.5) - 0.5)) * near);
      if (e < 0.20) { (*o).metal = 1.0; (*o).rough = 0.28; (*o).coat = 0.0; (*o).albedo = vec3f(0.62, 0.60, 0.57) * ramp(0.06, 0.11, e); }
    }
  }
  if (k == 15u && L.y > 9.0) {
    // 前後の面に入る飾り縫いと、両わきの玉縁
    let c = (fract(a / PI + 1e-4) - 0.5) * PI * R * 0.55; let v = (L.y - 1.5 * abs(c) + 0.9 * cos(c * 1.9)) / 2.6; let inside = ramp(2.55, 2.45, abs(c)) * ramp(-1.0, -1.2, cut) * ramp(14.0, 15.0, L.y);
    let s = (fract(v) - 0.5) * 2.6; let th = (line(s, 0.035, px) + line(s - 0.30, 0.035, px) + line(s - 0.60, 0.035, px)) * inside;
    (*o).albedo = mix((*o).albedo, mix(col, vec3f(0.80, 0.68, 0.48), 0.75), sat(th)); (*o).grad.y -= 0.25 * sat(th) * near;
    let p = a * R; let d = min(abs(p), abs(abs(p) - PI * R)); (*o).albedo *= 1.0 - 0.45 * line(d - 0.15, 0.03, px); (*o).grad.z += 0.3 * sign(p) * exp(-sq((d - 0.13) / 0.06)) * near;
  }
}
fn shoeSurface(f: u32, r: ShoeR, q: vec3f, n: vec3f, px: f32) -> ShoeSurf {
  let A = look.shoeA[f]; let kind = u32(look.shoeB[f].x); var mat = u32(A.w); var col = A.rgb;
  let reg = u32(r.reg + 0.5);
  var o = ShoeSurf(col, 0.5, 0.0, 0.0, 0.1, vec3f(0.0), 0.0, 0.0);
  let I = insoleY(q.z, look.shoeB[f].y, look.shoeB[f].z);
  if (reg == 1u) {
    // 中敷・内張り: 柔らかいヌメ革
    let g = furrow(q * 11.0);
    o.albedo = select(vec3f(0.60, 0.44, 0.31), vec3f(0.55), kind == 6u); o.rough = 0.62; o.grad = g.xyz * 11.0 * 0.0016 * ramp(0.06, 0.02, px); return o;
  }
  if (reg == 6u) { o.albedo = vec3f(0.92, 0.80, 0.55); o.metal = 1.0; o.rough = 0.18; return o; }
  if (kind == 14u && (reg == 2u || reg == 3u)) {
    // ゴムの厚底。側面に細い溝が回る
    o.albedo = vec3f(0.026); o.rough = 0.55; o.grad = vec3f(0.0, cos(q.y * 9.0) * 0.16 * ramp(0.10, 0.03, px), 0.0); return o;
  }
  if (kind == 14u && reg == 5u) { o.albedo = col * 0.5 + 0.02; o.rough = 0.8; o.grad = vec3f(cos(q.x * 50.0) * 0.25 * ramp(0.03, 0.01, px), 0.0, 0.0); return o; }
  if ((kind == 13u || kind == 15u) && (reg == 2u || reg == 3u)) {
    // 積み革の底とヒール
    let g = vnoised(vec3f(q.x * 2.0, q.y * 9.0, q.z * 2.0)).w; o.albedo = vec3f(0.115, 0.062, 0.036) * (1.0 + 0.30 * g); o.rough = 0.42; o.coat = 0.3; o.coatR = 0.25; o.grad = vec3f(0.0, cos(q.y * 24.0) * 0.10 * ramp(0.08, 0.02, px), 0.0); return o;
  }
  if (kind == 6u) {
    if (reg == 2u) {
      let rib = ramp(0.3, 0.7, abs(fract(q.y * 3.2) - 0.5) * 2.0);
      o.albedo = vec3f(0.80, 0.79, 0.76); o.rough = 0.62; o.grad = vec3f(0.0, cos(q.y * 20.0) * 0.08 * ramp(0.06, 0.02, px), 0.0);
      if (q.y < 0.28) { o.albedo = vec3f(0.30, 0.22, 0.15); }
      return o;
    }
    if (reg == 5u) { o.albedo = vec3f(0.85); o.rough = 0.75; o.grad = vec3f(cos(q.x * 60.0), 0.0, 0.0) * 0.25 * ramp(0.03, 0.01, px); return o; }
  } else if (reg == 2u) {
    // 本底とコバ
    if (kind == 8u) { let g = fbm(vec3f(q.x * 5.0, q.y * 26.0, q.z * 5.0), 4); o.albedo = vec3f(0.44, 0.29, 0.17) * (0.9 + 0.35 * g); o.rough = 0.7; o.grad = vec3f(0.0, cos(q.y * 30.0) * 0.18 * ramp(0.08, 0.02, px), 0.0); return o; }
    if (n.y < -0.5 || q.y < I - 0.27) { o.albedo = vec3f(0.36, 0.23, 0.14); o.rough = 0.42; return o; }
  }
  if (kind == 9u && (reg == 3u || reg == 4u)) { mat = 4u; }
  let near = ramp(0.07, 0.015, px);
  if (mat == 0u) { o.coat = 1.0; o.coatR = 0.045; o.rough = 0.4; let g = vnoised(q * 1.6); o.grad = g.xyz * 1.6 * 0.0035; }
  else if (mat == 1u) {
    let g = furrow(q * 9.0 + vnoised(q * 3.0).w); let g2 = furrow(q * 21.0);
    o.grad = (g.xyz * 9.0 * 0.0042 + g2.xyz * 21.0 * 0.0010) * near; o.rough = 0.40; o.coat = 0.30; o.coatR = 0.26;
    o.albedo = col * (0.88 + 0.12 * g.w) * (1.0 + 0.06 * vnoised(q * 0.8).w);
  } else if (mat == 2u) {
    let g = vnoised(q * vec3f(26.0, 26.0, 14.0)); var b = vnoised(q * 1.3).w;
    // 広い面では格子の向きがそろうと四角く見える。向きを変えた二層の、弱い毛並みのむらにする
    if (bootOn) { b = 0.38 * vnoised(vec3f(0.60 * q.x + 0.64 * q.y + 0.48 * q.z, -0.80 * q.x + 0.48 * q.y + 0.36 * q.z, -0.60 * q.y + 0.80 * q.z) * 0.9).w + 0.24 * vnoised(vec3f(0.36 * q.x - 0.80 * q.y + 0.48 * q.z, 0.48 * q.x + 0.60 * q.y + 0.64 * q.z, -0.80 * q.x + 0.60 * q.z) * 2.3 + 5.0).w; }
    o.albedo = col * (1.0 + 0.20 * b + 0.16 * g.w * near); o.rough = 0.92; o.grad = g.xyz * 20.0 * 0.004 * near; o.fuzz = 0.8;
  } else if (mat == 3u) { o.albedo = col; o.rough = 0.34; o.aniso = 1.6; o.grad = vec3f(cos(q.x * 90.0) * 0.05 * near, 0.0, 0.0); }
  else if (mat == 4u) { o.albedo = mix(col, vec3f(0.9), 0.75); o.rough = 0.3; o.coat = 1.0; o.coatR = 0.03; }
  else if (mat == 5u) { o.metal = 1.0; o.rough = 0.24; let g = furrow(q * 34.0); o.grad = g.xyz * 34.0 * 0.0007 * near; o.albedo = sqrt(col) * 0.75 + 0.2; }
  else { o.rough = 0.66; o.albedo = col * 0.95 + 0.01; }
  if (bootOn && reg == 0u && mat != 4u) { bootTrim(f, kind, q, r.k, px, &o); }
  // 履き口に沿う縫い目
  if (reg == 0u && mat != 4u) {
    let e = abs(r.k + 0.24); let along = q.z * 5.5 + q.y * 3.0;
    let st = ramp(0.035, 0.012, e) * ramp(0.5, 0.35, abs(fract(along) - 0.5)) * near;
    o.albedo = mix(o.albedo, col * 0.45 + 0.05, st * 0.8);
    if (kind == 7u) { let zp = abs(q.z - 6.3); if (q.x > 0.0 && zp < 0.12 && q.y > I + 1.2) { o.albedo = vec3f(0.75, 0.72, 0.65); o.metal = 0.9; o.rough = 0.3; o.coat = 0.0; } }
    if (kind == 6u) { let c = ramp(0.05, 0.02, abs(q.z - 19.8 + 0.16 * q.x * q.x)); o.albedo *= 1.0 - 0.45 * c; }
  }
  return o;
}
