// 靴の材質: エナメル / レザー / スエード / サテン / 透明樹脂 / メタリック / ゴム
struct ShoeSurf { albedo: vec3f, rough: f32, metal: f32, coat: f32, coatR: f32, grad: vec3f, fuzz: f32, aniso: f32 }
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
    let g = vnoised(q * vec3f(26.0, 26.0, 14.0)); let b = vnoised(q * 1.3).w;
    o.albedo = col * (1.0 + 0.20 * b + 0.16 * g.w * near); o.rough = 0.92; o.grad = g.xyz * 20.0 * 0.004 * near; o.fuzz = 0.8;
  } else if (mat == 3u) { o.albedo = col; o.rough = 0.34; o.aniso = 1.6; o.grad = vec3f(cos(q.x * 90.0) * 0.05 * near, 0.0, 0.0); }
  else if (mat == 4u) { o.albedo = mix(col, vec3f(0.9), 0.75); o.rough = 0.3; o.coat = 1.0; o.coatR = 0.03; }
  else if (mat == 5u) { o.metal = 1.0; o.rough = 0.24; let g = furrow(q * 34.0); o.grad = g.xyz * 34.0 * 0.0007 * near; o.albedo = sqrt(col) * 0.75 + 0.2; }
  else { o.rough = 0.66; o.albedo = col * 0.95 + 0.01; }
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
