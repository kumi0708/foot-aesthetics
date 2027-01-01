// ネイルの多層材質: 爪甲 → 着色塗膜(柄) → トップコート
struct NailSurf { albedo: vec3f, rough: f32, metal: f32, coat: f32, coatR: f32, sss: f32, dn: vec3f }

fn hsv(h: f32, s: f32, v: f32) -> vec3f {
  return v * mix(vec3f(1.0), sat3(abs(fract(vec3f(h) + vec3f(1.0, 2.0 / 3.0, 1.0 / 3.0)) * 6.0 - 3.0) - 1.0), s);
}
fn sat3(v: vec3f) -> vec3f { return clamp(v, vec3f(0.0), vec3f(1.0)); }
// 膜厚 d(nm) の薄膜干渉による反射色
fn thinFilm(cosT: f32, d: f32, n: f32) -> vec3f {
  let c2 = sqrt(1.0 - (1.0 - cosT * cosT) / (n * n));
  let ph = 4.0 * PI * n * d * c2 / vec3f(650.0, 540.0, 450.0);
  return 0.5 - 0.5 * cos(ph);
}

fn nailSurface(f: u32, h: NailHit, n: vec3f, v: vec3f, px: f32) -> NailSurf {
  let idx = f * 5u + h.toe;
  let A = look.nailA[idx]; let B = look.nailB[idx]; let C = look.nailC[idx];
  let ns = shape.nail[h.toe];
  let x = h.q.x / ns.z; let y = (h.q.z - ns.x) / ns.y;   // 正規化座標
  let ndv = sat(dot(n, v));
  let hem = look.skinB[f].x; let mel = look.skinA[f].w;
  // 素の爪: 爪床の血色、半月、白い自由縁
  let bed = skinAlbedo(mel * 0.45, hem * 0.95, 0.05);
  let lun = ramp(0.20, -0.12, length(vec2f(x * 0.95, (y + 1.02) * 0.9)) - 0.52) * select(0.35, 1.0, h.toe == 0u);
  let ext = look.nailShape[f].x;
  let fr = ramp(0.70, 0.80, y + 0.10 * x * x);
  var base = mix(bed, vec3f(0.80, 0.70, 0.62), lun * 0.42);
  base = mix(base, vec3f(0.82, 0.77, 0.69), fr * 0.75);
  // 縦の微細な筋
  let ridge = vnoised(vec3f(h.q.x * 26.0, 0.0, h.q.z * 0.8));
  var o: NailSurf;
  o.albedo = base; o.rough = 0.34; o.metal = 0.0; o.coat = 0.45; o.coatR = 0.22; o.sss = 0.45;
  o.dn = vec3f(-ridge.x * 0.012, 0.0, 0.0);
  let finish = u32(B.x);     // 0 未塗装 1 クリア 2 グロス 3 マット 4 ジェル 5 パール 6 メタリック 7 ラメ 8 フレンチ
  if (finish == 0u) { return o; }
  let edge = ramp(0.0, -0.014, h.e);           // 甘皮際に残るごく細い塗り残し
  let thick = B.w;
  var col = A.rgb; var a = A.a;
  // --- 数式による柄 ---
  let art = u32(C.w); let c2 = C.rgb;
  if (art == 1u) { col = mix(col, c2, ramp(-0.6, 0.9, y)); }
  else if (art == 2u) { let s = abs(fract((x * 0.7 + y) * 2.2) - 0.5); col = mix(col, c2, ramp(0.13, 0.10, s)); }
  else if (art == 3u) {
    let g = vec2f(x * 2.6, y * 3.0); let c = fract(g + vec2f(0.5 * f32(i32(floor(g.y)) & 1), 0.0)) - 0.5;
    col = mix(col, c2, ramp(0.21, 0.18, length(c)));
  } else if (art == 4u) {
    let w = vnoised(vec3f(x * 1.2, y * 1.2, f32(idx) * 3.7)).w; let m = abs(vnoised(vec3f(x * 1.5 + w * 1.6, y * 1.5 - w, f32(idx) * 5.1)).w);
    col = mix(col, c2, ramp(0.13, 0.0, m) * 0.85);
  } else if (art == 5u) {
    // 5弁の花: 極座標の余弦で花弁を描く
    let c = vec2f(x + 0.15, y * 1.1 - 0.05); let r = length(c); let th = atan2(c.y, c.x);
    let pet = 0.34 + 0.20 * cos(5.0 * th);
    col = mix(col, c2, ramp(0.03, -0.02, r - pet)); col = mix(col, vec3f(0.85, 0.55, 0.12), ramp(0.12, 0.09, r));
  }
  if (finish == 8u) {
    let tip = ramp(-0.015, 0.015, y + 0.34 * x * x - 0.62);
    let sheer = mix(base, vec3f(0.82, 0.55, 0.50), 0.42);
    o.albedo = mix(sheer, c2, tip * a); o.coat = 1.0; o.coatR = 0.05; o.sss = mix(0.4, 0.05, tip); o.rough = 0.4;
    return o;
  }
  if (finish == 1u) { o.coat = 1.0; o.coatR = 0.05; o.rough = 0.3; o.dn *= 0.3; return o; }
  // 顔料の吸収: 塗膜が厚いほど下地が隠れる
  let hide = (1.0 - exp(-a * thick * 4.5)) * edge;
  o.albedo = mix(base * mix(vec3f(1.0), col, 0.5 * edge), col, hide);
  o.sss = 0.25 * (1.0 - hide) + 0.08;
  o.dn *= 0.15;
  let R = B.z;
  if (finish == 2u) { o.coat = 1.0; o.coatR = 0.035 + R * 0.25; o.rough = 0.45; }
  else if (finish == 3u) { o.coat = 0.0; o.rough = 0.55 + 0.3 * R; }
  else if (finish == 4u) { o.coat = 1.0; o.coatR = 0.02 + R * 0.15; o.rough = 0.35; o.sss += 0.12; }
  else if (finish == 5u) {
    // 真珠光沢: 雲母片の薄膜干渉
    let irid = thinFilm(ndv, 230.0 + 130.0 * B.w, 1.6); let hue = irid / max(lum(irid), 0.05);
    let mica = mix(col, vec3f(0.92), 0.38) * mix(vec3f(1.0), hue, 0.22);
    o.albedo = mix(o.albedo, mica, hide); o.metal = 0.22 * hide; o.rough = 0.34; o.coat = 1.0; o.coatR = 0.06 + R * 0.2;
  } else if (finish == 6u) {
    let fl = furrow(h.q * 95.0); let k = ramp(0.02, 0.006, px);
    o.metal = 0.92 * hide; o.rough = 0.26 + 0.25 * R; o.dn += fl.xyz * 0.035 * k; o.coat = 1.0; o.coatR = 0.05;
    o.albedo = mix(o.albedo, sat3(col * 1.05), hide);
  } else if (finish == 7u) {
    // ラメ: 箔片ごとに向きの違う微小鏡面
    var gl = 0.0;
    for (var k = 0; k < 2; k++) {
      let sc = select(34.0, 58.0, k == 1);
      let g = h.q.xz * sc + f32(k) * 13.7; let c = floor(g); let r = hash3(vec3i(vec2i(c), i32(idx) * 7 + k));
      let r2 = hash3(vec3i(vec2i(c), i32(idx) * 7 + k + 91));
      let d = length(g - c - 0.3 - 0.4 * r.xy);
      if (d < 0.36 && r.z > 0.35) {
        gl = 1.0; o.dn = (r2 - 0.5) * vec3f(1.0, 0.0, 1.0) * 0.9;
        o.albedo = mix(col, hsv(r2.y, 0.55, 1.0), 0.45) * 0.9 + 0.1;
      }
    }
    o.metal = gl * hide; o.rough = mix(0.45, 0.16, gl); o.coat = 1.0; o.coatR = 0.05;
  }
  return o;
}
