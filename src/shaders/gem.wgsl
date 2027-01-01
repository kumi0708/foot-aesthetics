// 宝石の内部光線追跡。ブリリアントカットの面群で屈折・全反射を追い、波長ごとに屈折率を変えて分散(ファイア)を出す
fn gemPlane(i: u32) -> vec4f {
  if (i == 0u) { return vec4f(0.0, 1.0, 0.0, 0.33); }
  let k = i - 1u;
  if (k < 8u) { let a = f32(k) * TAU / 8.0; return vec4f(0.545 * cos(a), 0.838, 0.545 * sin(a), 0.565); }
  if (k < 16u) { let a = f32(k) * TAU / 8.0; return vec4f(0.656 * cos(a), -0.755, 0.656 * sin(a), 0.672); }
  let a = (f32(k) + 0.5) * TAU / 16.0;
  if (k < 32u) { return vec4f(0.669 * cos(a), 0.743, 0.669 * sin(a), 0.690); }
  if (k < 48u) { return vec4f(0.682 * cos(a), -0.731, 0.682 * sin(a), 0.700); }
  return vec4f(cos(a), 0.0, sin(a), 1.0);
}
fn gemExit(o: vec3f, d: vec3f) -> vec4f {
  var t = 1e9; var n = vec3f(0.0, 1.0, 0.0);
  for (var i = 0u; i < 65u; i++) { let p = gemPlane(i); let c = dot(p.xyz, d); if (c > 1e-5) { let s = (p.w - dot(p.xyz, o)) / c; if (s < t) { t = s; n = p.xyz; } } }
  return vec4f(n, max(t, 0.0));
}
fn fresD(c1: f32, eta: f32) -> f32 {
  let s2 = eta * eta * (1.0 - c1 * c1); if (s2 >= 1.0) { return 1.0; }
  let c2 = sqrt(1.0 - s2); let a = (eta * c1 - c2) / (eta * c1 + c2); let b = (c1 - eta * c2) / (c1 + eta * c2); return 0.5 * (a * a + b * b);
}
// 足ローカルでの入射から射出までを追い、外の環境光を集める。lq/lx/ly は宝石の枠
fn gemShade(f: u32, G: JD, tint: vec3f, p: vec3f, n: vec3f, rd: vec3f) -> vec3f {
  let M = mat3x3f(G.x, G.y, cross(G.x, G.y)); let o0 = transpose(M) * (p - G.o) / G.s; let d0 = transpose(M) * rd; let n0 = transpose(M) * n;
  let c0 = sat(-dot(d0, n0)); let F0 = fresD(c0, 1.0 / 2.417);
  let wo = fromFoot(f, p + n * 0.02);
  var C = envSpark(wo, dirFromFoot(f, reflect(rd, n))) * F0;
  let ior = vec3f(2.405, 2.42, 2.452);
  for (var ch = 0u; ch < 3u; ch++) {
    let eta = ior[ch]; var d = refract(d0, n0, 1.0 / eta); var o = o0 - n0 * 1e-3; var T = 1.0 - F0; var acc = 0.0;
    for (var k = 0; k < 6; k++) {
      let e = gemExit(o, d); o += d * e.w; let F = fresD(sat(dot(d, e.xyz)), eta);
      if (F < 0.999) { let x = refract(d, -e.xyz, eta); acc += T * (1.0 - F) * envSpark(wo, dirFromFoot(f, M * x))[ch] * pow(tint[ch], f32(k + 1) * 0.6); }
      T *= F; if (T < 0.02) { break; }
      d = reflect(d, e.xyz); o -= e.xyz * 1e-4;
    }
    C[ch] += acc;
  }
  return C;
}
