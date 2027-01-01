// 編地の光学: 被覆率は番手・編密度・繊維径・伸びから決まり、視線の傾きで増す
struct TexSurf { cover: f32, albedo: vec3f, spec: f32, rough: f32, dn: vec2f, seam: f32, bump: f32, inward: f32 }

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
// 筒状の編地が脚のどこでどれだけ引き伸ばされるか。(周方向の伸び, たるみ 0-1)。l は脚を伸ばした時の下腿の座標, a = ひざの曲がり
// 細い足首とひざ裏では糸が詰まって濃く、ふくらはぎ・ひざ頭・太ももでは開いて肌が透ける
fn legFit(l: vec3f, a: f32) -> vec2f {
  let y = l.y; let r = 2.45 + 2.15 * ramp(13.0, 30.0, y) - 0.85 * ramp(32.0, 41.5, y) + 2.7 * ramp(43.0, 70.0, y);
  let cut = 2.75 + 1.35 * ramp(12.0, 46.0, y) + 0.9 * ramp(46.0, 72.0, y);   // 編み立ての太さ
  let kn = exp(-sq((y - 47.0) / 5.0)); let front = ramp(-1.5, 3.0, l.z - KZ);
  let s = r / cut * (1.0 + kn * (0.16 * front + 0.30 * a * (front - 0.45)));
  let slack = kn * (1.0 - front) * sat(0.14 + a * 1.1) + 0.42 * exp(-sq((y - 10.6) / 2.3)) + 0.16 * exp(-sq((y - 15.5) / 2.0)) * (1.0 - ramp(-1.0, 2.0, l.z - KZ));
  return vec2f(s, sat(slack));
}
// 厚手の部分: つま先・かかとの補強、後ろの縫い目、履き口の折り返し。x = 糸の量の倍率 - 1, y = 縫い目
fn textileParts(f: u32, sc: vec3f, fit: vec4f, toe: vec2f) -> vec2f {
  let D = look.texD[f]; var add = 1.15 * toe.x * step(0.5, D.y); var line = 0.75 * toe.y;
  // 後ろ中心からの横の距離。脚では一周の長さ、足では筒の半径で測る
  let th = fract((sc.y + PI * 0.5) / TAU + 0.5) - 0.5; let off = th * TAU * max(sc.z, 1.0);
  if (D.x > 0.5) {
    line = ramp(0.135, 0.065, abs(off)) * step(sc.x, 25.0) + line;
    if (D.x > 1.5) {
      // かかとから足首の後ろへ細くなりながら立ち上がる当て布
      let up = ramp(5.0, 11.5, sc.x); let w = mix(0.75, 3.2, up * up); let e = sdHeel(abs(off) - w, 4.6 - sc.x);
      add = max(add, 1.9 * ramp(0.05, -0.05, e) * ramp(28.5, 27.5, sc.x)); line = max(line, ramp(0.10, 0.03, abs(e)) * step(sc.x, 27.5));
    }
  }
  if (look.texC[f].w < 1.5) { let y = fit.z + 0.12 * cos(sc.y); add = max(add, 1.6 * ramp(62.9, 63.1, y) * fit.w); line = max(line, 0.8 * exp(-sq((y - 63.0) / 0.10)) * fit.w); }
  return vec2f(add, line);
}
fn sdHeel(x: f32, y: f32) -> f32 { return max(x, y); }
// fit: 脚での (伸び, たるみ, 高さ, 脚とみなす度合い)  toe: (趾を覆う範囲, つま先の縫い目)
// 布を「光を吸う糸の薄い層」とみなし、糸の量 tau から透けを決める。斜めに見るほど層を長く横切るので、輪郭へ向かって自然に濃くなる
fn textileSurface(f: u32, sc: vec3f, st: vec4f, fit: vec4f, toe: vec2f, ndv: f32, px: f32) -> TexSurf {
  let A = look.texA[f]; let B = look.texB[f]; let C = look.texC[f];
  // A: 色, デニール  B: 透過率, 繊維径, 伸縮性, 摩擦  C: 編密度, 光沢, 柄, 種類
  var o: TexSurf;
  let u = sc.y / TAU; let t = sc.x; let pat = u32(C.z);
  let pitch = mix(0.052, 0.030, C.x);
  let w = 0.0023 * sqrt(A.w) * mix(0.72, 1.35, B.y);
  let U = u * 620.0 * 0.036 / pitch; let V = t / pitch;
  let open = clamp((1.0 + st.y) * (1.0 + st.z), 0.7, 1.6) * mix(1.0, pow(fit.x, 1.25), fit.w);   // 伸びて開いた面積
  // 編み機の針が残す縦の筋と、糸の太さの揺れ
  let wale = vnoised(vec3f(cos(sc.y) * 30.0, sin(sc.y) * 30.0, t * 0.04)).w; let course = vnoised(vec3f(t * 2.3, 4.0, 2.0)).w;
  let parts = textileParts(f, sc, fit, toe); o.seam = parts.y;
  var tau = pow(A.w / 29.0, 1.28) * mix(0.75, 1.25, B.y) * mix(0.82, 1.15, C.x) * mix(1.5, 0.63, B.x) / open;
  tau *= (1.0 + 0.05 * wale + 0.012 * course) * (1.0 + 0.40 * fit.y * fit.w);
  tau = tau * (1.0 + parts.x) + 0.22 * min(parts.x, 1.0);
  if (pat == 1u) {
    let s = mix(20.0, 38.0, C.x); let a = abs(fract(u * s + t * s / 24.0) - 0.5); let b = abs(fract(u * s - t * s / 24.0) - 0.5);
    let lw = 0.045 + 0.0045 * sqrt(A.w) * mix(0.7, 1.4, B.y); let fw = px * s / 24.0 + 0.01;
    let e = max(ramp(0.5 - lw - fw, 0.5 - lw + fw, a), ramp(0.5 - lw - fw, 0.5 - lw + fw, b));
    let cap = toe.x * step(0.5, look.texD[f].y); let k = max(e, cap); tau = 3.2 * k; o.bump = e * (1.0 - cap);
  } else if (pat == 2u) {
    let g = vec2f(u * 16.0, t * 0.72); let r = floor(g.y); let c = vec2f(fract(g.x + 0.5 * f32(i32(r) & 1)) - 0.5, fract(g.y) - 0.5);
    let e = ramp(0.17 + px, 0.15 - px * 0.5, length(c)); tau = mix(tau, max(tau, 2.8), e); o.bump = e * 0.5;
  } else if (pat == 3u) {
    let l = lace(u, t); let net = ramp(0.36, 0.42, max(abs(fract(u * 90.0) - 0.5), abs(fract(t * 3.75) - 0.5)));
    tau = mix(max(tau * 0.35, net * 0.8), 2.7, l); o.bump = l * 0.6;
  }
  tau = mix(tau, max(tau * 1.6, 3.4), sat(o.seam));
  var cover = 1.0 - exp(-tau * pow(max(ndv, 0.08), -1.35));
  // 肌へ届く光も、平均の傾きで布を一度くぐっている
  o.inward = exp(-tau * 1.25);
  // 近接時は個々のループを解像し、離れるにつれ平均値へ滑らかに移る
  let near = ramp(pitch * 0.42, pitch * 0.13, px) * select(1.0, 0.35, pat == 1u);
  if (near > 0.0) {
    let k = knit(U, V); let hw = 0.5 * clamp(w / pitch, 0.08, 0.42); let aa = px / pitch * 0.7 + 0.02;
    let y = ramp(hw + aa, hw - aa, k.x);
    let mean = clamp(hw * 4.0, 0.15, 0.95);
    cover = mix(cover, sat(cover * y / mean), near * (1.0 - sat(o.seam)));
    let s = sign(fract(U) - 0.5) * sign(abs(fract(U) - 0.5) - (0.13 + 0.23 * fract(V)));
    o.dn = vec2f(s, 0.35 * cos(V * TAU)) * near * 0.42 * y;
  }
  o.cover = sat(cover);
  // 黒い糸でも、ナイロンの表面が光を散らすので真っ黒にはならない
  // 細い糸は光を何度も散らすので、明るい色ほど彩度が落ちて肌になじむ
  let la = lum(A.rgb); o.albedo = mix(A.rgb, vec3f(la), 0.38 * ramp(0.02, 0.25, la)) * 0.92 + vec3f(0.0095, 0.0108, 0.0132) * (1.0 + C.y);
  o.rough = mix(mix(0.52, 0.30, C.y), 0.58, 0.7 * min(parts.x, 1.0));
  // 厚手の糸は細かな繊維の束で、薄手の一本糸ほど光らない
  let matte = ramp(25.0, 85.0, A.w); o.rough = mix(o.rough, 0.56, 0.6 * matte);
  o.spec = mix(0.35, 2.6, C.y) * mix(1.0, 0.42, matte) * (1.0 + 0.12 * wale) * (1.0 - 0.6 * min(parts.x, 1.0)) * (1.0 - 0.9 * sat(o.seam));
  return o;
}
