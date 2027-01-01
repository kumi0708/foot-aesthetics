// 編地の光学: 被覆率は番手・編密度・繊維径・伸びから決まり、視線の傾きで増す
struct TexSurf { cover: f32, albedo: vec3f, spec: f32, rough: f32, dn: vec2f, seam: f32, bump: f32 }

fn knit(U: f32, V: f32) -> vec2f {
  // 天竺編みの V 字ループ。戻り値は (糸の有無 0-1, 高さ)
  let x = abs(fract(U) - 0.5); let y = fract(V);
  let c = 0.13 + 0.23 * y + 0.03 * sin(y * TAU);
  let d = abs(x - c);
  return vec2f(d, 1.0 - y * 0.5);
}
fn lace(u: f32, v: f32) -> f32 {
  // 花と葉を数式で配置し、間を細かなネットでつなぐ
  let g = vec2f(u * 9.0, v * 0.42); let row = floor(g.y); let c = vec2f(fract(g.x + 0.5 * f32(i32(row) & 1)) - 0.5, fract(g.y) - 0.5);
  let r = length(c); let th = atan2(c.y, c.x);
  let petal = 0.27 + 0.10 * cos(6.0 * th); let ring = ramp(0.035, 0.0, abs(r - petal)); let core = ramp(0.09, 0.06, r);
  let vein = ramp(0.03, 0.0, abs(sin(3.0 * th)) * r) * step(r, petal) * step(0.1, r);
  let leaf = ramp(0.03, 0.0, abs(length(c - vec2f(0.5 * sign(c.x), 0.0)) - 0.16 - 0.05 * cos(4.0 * th)));
  let fill = 0.45 * step(r, petal);
  return max(max(ring, core), max(max(vein, leaf), fill));
}
fn textileSurface(f: u32, sc: vec3f, st: vec4f, ndv: f32, px: f32) -> TexSurf {
  let A = look.texA[f]; let B = look.texB[f]; let C = look.texC[f];
  // A: 色, デニール  B: 透過率, 繊維径, 伸縮性, 摩擦  C: 編密度, 光沢, 柄, 種類
  var o: TexSurf;
  let u = sc.y / TAU; let t = sc.x;
  let pitch = mix(0.052, 0.030, C.x);
  let su = clamp(1.0 + st.y * 1.3, 0.78, 1.9); let sv = clamp(1.0 + st.z * 1.3, 0.78, 1.9);
  let w = 0.0023 * sqrt(A.w) * mix(0.72, 1.35, B.y);
  // 編み目は伸びた方向に開き、糸は細くなる
  let thin = 1.0 / sqrt(su * sv);
  var cv = 1.0 - (1.0 - min(w * thin / (pitch * su), 0.97)) * (1.0 - min(w * thin / (pitch * sv), 0.97));
  let nw = 620.0 * 0.036 / pitch;
  let U = u * nw; let V = t / pitch;
  var open = 1.0; let pat = u32(C.z);
  let toe = ramp(33.6, 34.3, t) * step(0.5, C.w);
  o.seam = ramp(0.075, 0.045, abs(t - 36.0 + 0.4 * cos(sc.y * 2.0))) * step(0.0, sin(sc.y) + 0.4);
  if (pat == 1u) {
    let s = mix(20.0, 38.0, C.x); let a = abs(fract(u * s + t * s / 24.0) - 0.5); let b = abs(fract(u * s - t * s / 24.0) - 0.5);
    let lw = 0.045 + 0.0045 * sqrt(A.w) * mix(0.7, 1.4, B.y); let fw = px * s / 24.0 + 0.01;
    let e = max(ramp(0.5 - lw - fw, 0.5 - lw + fw, max(a, 1.0 - 2.0 * a - 0.5) ), ramp(0.5 - lw - fw, 0.5 - lw + fw, max(b, 1.0 - 2.0 * b - 0.5)));
    open = max(e, toe); cv = mix(0.0, 0.94, open); o.bump = e * (1.0 - toe);
  } else if (pat == 2u) {
    let g = vec2f(u * 16.0, t * 0.72); let r = floor(g.y); let c = vec2f(fract(g.x + 0.5 * f32(i32(r) & 1)) - 0.5, fract(g.y) - 0.5);
    let e = ramp(0.17 + px, 0.15 - px * 0.5, length(c)); cv = mix(cv, 0.95, e); o.bump = e * 0.5;
  } else if (pat == 3u) {
    let l = lace(u, t); let net = ramp(0.36, 0.42, max(abs(fract(u * 90.0) - 0.5), abs(fract(t * 3.75) - 0.5)));
    cv = mix(max(cv * 0.35, net * 0.55), 0.93, l); o.bump = l * 0.6;
  }
  cv = mix(cv, max(cv, 1.0 - (1.0 - cv) * 0.35), toe); cv = mix(cv, 0.97, o.seam);
  // 糸そのものの透け
  let yarn = 1.0 - B.x * 0.55 * (1.0 - ramp(30.0, 110.0, A.w));
  let c0 = cv * yarn;
  // 斜めから見るほど糸が重なって濃く見える
  var cover = 1.0 - pow(max(1.0 - c0, 1e-3), 0.55 + 0.45 / max(ndv, 0.13));
  // 近接時は個々のループを解像し、離れるにつれ平均値へ滑らかに移る
  let near = ramp(pitch * 0.42, pitch * 0.13, px) * select(1.0, 0.35, pat == 1u);
  if (near > 0.0) {
    let k = knit(U, V); let hw = 0.5 * clamp(w / pitch, 0.08, 0.42); let aa = px / pitch * 0.7 + 0.02;
    let y = ramp(hw + aa, hw - aa, k.x);
    let mean = clamp(hw * 4.0, 0.15, 0.95);
    cover = mix(cover, sat(cover * y / mean), near * (1.0 - o.seam));
    let s = sign(fract(U) - 0.5) * sign(abs(fract(U) - 0.5) - (0.13 + 0.23 * fract(V)));
    o.dn = vec2f(s, 0.35 * cos(V * TAU)) * near * 0.42 * y;
  }
  o.cover = sat(cover);
  o.albedo = A.rgb;
  o.rough = mix(0.52, 0.27, C.y);
  o.spec = mix(0.35, 2.4, C.y);
  return o;
}
