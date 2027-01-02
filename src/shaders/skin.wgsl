// 皮膚: 静止座標に固定した色素・血流・微細凹凸
struct SkinInfo {
  rp: vec3f,       // 静止座標
  toe: i32,        // -1 = 足部/下腿
  q: vec3f,        // 趾ローカル
  toeW: f32,
  near: f32,       // 趾の肌とみなす度合い。甲の肌は趾の軸から離れているので 0
  legW: f32,
  l: vec3f,        // 下腿の座標。ひざから上は、脚を伸ばした時の位置
  b: vec3f,
  pitch: f32,      // 趾による法線回転
}

const FAR = 2.1;   // 趾の軸からの距離(太さに対する比)の上限
fn skinInfo(P: FootPose, p: vec3f) -> SkinInfo {
  var r: SkinInfo;
  r.b = bodyLocal(P, p); r.l = kneeStraight(vec2f(P.knee.x, P.touch.x), legLocal(P, p));
  r.toe = -1; r.toeW = 0.0; r.near = 0.0; r.rp = r.b;
  if (r.b.z > 13.5) {
    var best = 1e3;
    for (var i = 0u; i < 5u; i++) {
      let q = toeLocal(P.toes[i], r.b);
      if (q.z < -0.75) { continue; }
      let e = length(q.xy) / P.toes[i].base.w - 0.2 * f32(i == 0u);
      // 小趾は付け根が後ろにあり、甲の肌も前後の範囲には入る。軸から離れた点は趾に含めない
      if (e < min(best, FAR)) { best = e; r.toe = i32(i); r.q = q; }
    }
    if (r.toe >= 0) {
      let t = P.toes[r.toe];
      r.near = ramp(FAR, 1.4, best);
      let w = ramp(-0.7, 0.7, r.q.z) * r.near;
      r.toeW = ramp(0.6, 2.4, r.q.z) * r.near;
      r.rp = mix(r.b, r.q + t.base.xyz, w);
      r.pitch = r.near * (t.ang.x * ramp(-0.75, 1.1, r.q.z) + t.ang.y * ramp(t.seg.x - 0.5, t.seg.x + 0.5, r.q.z) + t.ang.z * ramp(t.seg.y - 0.35, t.seg.y + 0.35, r.q.z));
    }
  }
  // ひざを曲げた太ももは、足から見ると甲や趾より前にある。脚の座標で上にあり、脚の太さに収まる点は、前後によらず脚とする
  r.legW = ramp(5.5, 9.0, r.l.y) * max(step(r.b.z, 11.0), step(14.5, r.l.y) * step(r.l.z, 15.0));
  r.rp = mix(r.rp, r.l, r.legW);
  return r;
}

// 値と勾配を同時に返すノイズ
fn vnoised(p: vec3f) -> vec4f {
  let i = vec3i(floor(p)); let f = fract(p);
  let u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
  let du = 30.0 * f * f * (f * (f - 2.0) + 1.0);
  let a = hash1(i); let b = hash1(i + vec3i(1, 0, 0)); let c = hash1(i + vec3i(0, 1, 0)); let d = hash1(i + vec3i(1, 1, 0));
  let e = hash1(i + vec3i(0, 0, 1)); let g = hash1(i + vec3i(1, 0, 1)); let h = hash1(i + vec3i(0, 1, 1)); let k = hash1(i + vec3i(1, 1, 1));
  let k1 = b - a; let k2 = c - a; let k3 = e - a; let k4 = a - b - c + d; let k5 = a - c - e + h; let k6 = a - b - e + g;
  let k7 = -a + b + c - d + e - g - h + k;
  let v = a + k1 * u.x + k2 * u.y + k3 * u.z + k4 * u.x * u.y + k5 * u.y * u.z + k6 * u.z * u.x + k7 * u.x * u.y * u.z;
  let gr = du * vec3f(k1 + k4 * u.y + k6 * u.z + k7 * u.y * u.z, k2 + k5 * u.z + k4 * u.x + k7 * u.z * u.x, k3 + k6 * u.x + k5 * u.y + k7 * u.x * u.y);
  return vec4f(gr * 2.0, v * 2.0 - 1.0);
}
// 皮溝: 多角形の細胞状パターン。溝の深さと勾配
fn furrow(p: vec3f) -> vec4f {
  let b = vec3i(floor(p)); let f = fract(p);
  var d1 = 9.0; var d2 = 9.0; var r1 = vec3f(0.0); var r2 = vec3f(0.0);
  for (var k = -1; k <= 1; k++) { for (var j = -1; j <= 1; j++) { for (var i = -1; i <= 1; i++) {
    let o = vec3i(i, j, k);
    let r = vec3f(o) + hash3(b + o) * 0.9 + 0.05 - f;
    let d = dot(r, r);
    if (d < d1) { d2 = d1; r2 = r1; d1 = d; r1 = r; } else if (d < d2) { d2 = d; r2 = r; }
  } } }
  let a = sqrt(d1); let c = sqrt(d2);
  let e = c - a; let ge = r1 / max(a, 1e-3) - r2 / max(c, 1e-3);
  let w = 0.32; let x = sat(e / w);
  return vec4f(ge * (6.0 * x * (1.0 - x) / w), x * x * (3.0 - 2.0 * x));
}

var<private> veil: f32 = 0.0;   // 布に覆われた度合い
struct SkinSurf { albedo: vec3f, rough: f32, grad: vec3f, sss: f32, spec: f32 }

fn skinAlbedo(mel: f32, hem: f32, yellow: f32) -> vec3f {
  let od = vec3f(0.13, 0.17, 0.22) + mel * vec3f(0.38, 0.86, 1.36) + max(mel - 0.35, 0.0) * vec3f(0.85, 0.42, 0.10) + hem * vec3f(0.06, 0.80, 0.60) + yellow * vec3f(0.03, 0.1, 0.42);
  return exp(-od);
}

// foot: 左右, nf: 足ローカル法線, px: 画素の大きさ(cm), press: 接地圧 0-1
fn skinSurface(f: u32, P: FootPose, s: SkinInfo, nf: vec3f, px: f32, press: f32) -> SkinSurf {
  let A = look.skinA[f]; let B = look.skinB[f]; let C = look.skinC[f];
  let p = s.rp;
  let sole = ramp(-0.25, -0.8, nf.y) * (1.0 - s.legW) ;
  let heel = ramp(4.6, 1.2, s.b.z) * ramp(5.2, 2.2, s.b.y) * (1.0 - s.legW);
  let dors = ramp(-0.1, 0.55, nf.y) * (1.0 - s.legW);
  var grad = vec3f(0.0);

  // --- 低周波の色むら ---
  let n1 = vnoised(p * 0.55 + 3.1).w; let n2 = vnoised(p * 1.7 + 9.2).w; let n3 = vnoised(p * 5.3 + 1.7).w;
  let n4 = vnoised(p * 13.0 + 5.1).w;
  var red = 0.0;
  if (s.toe >= 0) {
    let t = P.toes[s.toe];
    let tipw = ramp(t.seg.z * 0.55, t.seg.z * 0.98, s.q.z);
    red += 0.5 * tipw * s.near;
    let kn = exp(-sq((s.q.z - t.seg.x) / 0.62)) + 0.6 * exp(-sq((s.q.z - t.seg.y) / 0.42)) * step(s.q.z, 50.0);
    red += 0.42 * kn * dors * s.near;
    red += 0.22 * s.toeW;
  }
  red += 0.38 * heel;
  red += 0.30 * ramp(12.5, 16.5, s.b.z) * ramp(2.9, 4.1, abs(s.b.x)) * (1.0 - s.toeW);
  red += 0.24 * sole * ramp(13.0, 16.0, s.b.z);
  red += 0.18 * (exp(-dot(s.l - vec3f(3.0, 7.9, 6.0), s.l - vec3f(3.0, 7.9, 6.0)) / 1.6) + exp(-dot(s.l - vec3f(-3.0, 6.95, 4.75), s.l - vec3f(-3.0, 6.95, 4.75)) / 1.6));
  // ひざ頭はわずかに赤みを帯び、裏側と内ももは白い
  red += 0.13 * exp(-dot((s.l - vec3f(0.0, 47.6, 9.2)) / vec3f(2.6, 3.0, 2.6), (s.l - vec3f(0.0, 47.6, 9.2)) / vec3f(2.6, 3.0, 2.6))) - 0.10 * ramp(50.0, 62.0, s.l.y);
  // 脚: すねの骨の上は血の色が薄く、ふくらはぎと太ももの外側には細かな血の濃淡が網目状に透ける
  let shin = s.legW * ramp(13.0, 18.0, s.l.y) * ramp(44.0, 39.0, s.l.y) * ramp(0.0, 2.6, s.l.z - 5.0);
  red += 0.07 * s.legW * exp(-sq((s.l.y - 42.3) / 2.2)) * ramp(6.0, 8.5, s.l.z) - 0.14 * shin;
  red = red * C.w * (0.82 + 0.35 * n2) * (1.0 - 0.75 * veil);
  let bare = 1.0 - veil;
  let vein0 = vnoised(p * 0.95 + vec3f(n2, n1, -n2) * 0.5 + 61.0); let mott = exp(-sq(vein0.w * 4.2)) - 0.35;
  var hem = B.x * (0.62 + (0.10 * n1 + 0.075 * n2 + 0.085 * n3 + 0.08 * n4 + 0.06 * mott * s.legW) * bare) + red * 0.62 * B.x;
  var mel = A.w * (1.0 + (0.06 * n1 + 0.045 * n2 + 0.09 * n3 + 0.09 * n4 + 0.06 * shin) * bare) * mix(1.0, 0.55, sole);
  // 荷重部は毛細血管が圧迫されて白み、その周囲は赤みが増す
  hem *= mix(1.0, 0.45, press); hem += 0.1 * B.x * press * (1.0 - press) * 4.0;
  let yellow = 0.30 * sole + 0.18 * heel + 0.06 + 0.07 * n1 + 0.05 * shin;

  // --- 静脈: 甲とくるぶし周り ---
  let vm = C.z * (1.0 - 0.8 * veil) * max(dors * ramp(8.0, 11.5, s.b.z) * (1.0 - s.toeW) , s.legW * max(0.55 * ramp(19.0, 9.0, s.l.y), 0.20 * ramp(1.2, -0.6, s.l.z - 3.6) * exp(-sq((s.l.y - 43.0) / 7.0)) + 0.22 * ramp(0.5, 3.0, s.l.x) * ramp(44.0, 34.0, s.l.y))) * (1.0 - sole);
  if (vm > 0.01) {
    let wq = p * vec3f(0.62, 0.35, 0.30);
    let wv = vnoised(p * 0.5 + 21.0); let wv2 = vnoised(p * 0.5 + 57.0);
    let nq = vnoised(wq + vec3f(wv.w, 0.0, wv2.w) * 0.42 + 4.7);
    let a = nq.w * 7.0;
    let line = exp(-a * a) * ramp(-0.55, 0.25, n1 + 0.2 * wv2.w);
    mel += 0.05 * vm * line;
    hem += -0.10 * vm * line * B.x;
    // 青みは皮下の静脈血と散乱による。赤成分だけを弱く落とす
    red -= 0.0;
    grad += -nq.xyz * vec3f(0.62, 0.35, 0.30) * 2.0 * a * 7.0 * line * 0.019 * vm;
  }

  // --- 中間の凹凸(皮下組織の不均一) ---
  let u1 = vnoised(p * 2.3 + 11.0); let u2 = vnoised(p * 7.0 + 31.0);
  grad += u1.xyz * 2.3 * 0.0062 + u2.xyz * 7.0 * 0.0016;
  // 脚の毛穴。数ミリおきの小さな点で、少し濃く、わずかに盛り上がる。離れると平均の粗さに溶け込む
  let fo = ramp(0.085, 0.03, px) * s.legW * C.x * ramp(12.0, 17.0, s.l.y) * (1.0 - 0.6 * ramp(48.0, 60.0, s.l.y));
  if (fo > 0.01) { let w = worley(p * vec3f(3.6, 3.0, 3.6) + 17.0); let dot0 = exp(-sq(w.x / 0.13)) * step(0.35, w.z); mel += 0.075 * fo * dot0; hem += 0.10 * fo * exp(-sq(w.x / 0.24)) * step(0.35, w.z); }

  // --- 皮溝と毛穴 ---
  let fine = mix(1.0, 0.55, s.toeW) * (1.0 - sole);
  let f1 = ramp(0.055, 0.018, px);
  var cav = 0.0;
  if (f1 > 0.0) {
    // 部位の向きに合わせて細胞を引き伸ばす
    let sc = vec3f(17.0, 15.0, 13.0);
    let g = furrow(p * sc + vnoised(p * 6.0).w * 0.35);
    let amp = 0.0013 * C.x * mix(fine, 0.5, sole * 0.5) * f1;
    grad += g.xyz * sc * amp; cav += 0.5 * (1.0 - g.w) * f1 * C.x * mix(1.0, 0.4, sole);
    let f2 = ramp(0.016, 0.005, px);
    if (f2 > 0.0) {
      let g2 = furrow(p * 41.0 + 7.7);
      grad += g2.xyz * 41.0 * 0.00055 * C.x * f2 * fine; cav += 0.35 * (1.0 - g2.w) * f2 * C.x;
    }
  }
  // --- 関節の横皺 ---
  if (s.toe >= 0) {
    let t = P.toes[s.toe]; let q = s.q;
    let wob = vnoised(vec3f(q.x * 1.6, 3.0 * f32(s.toe), q.z * 0.8)).w * 0.16 + vnoised(vec3f(q.x * 6.0, 9.0 * f32(s.toe), q.z * 3.0)).w * 0.035;
    let z = q.z + wob;
    let c1 = exp(-sq((q.z - t.seg.x) / 0.46)); let c2 = exp(-sq((q.z - t.seg.y) / 0.26)) * step(t.seg.y, 50.0) * 0.8;
    // 屈曲で皺は伸び、伸展で深くなる
    let ex = C.y * ramp(0.1, 0.7, nf.y) * ramp(-0.95, -0.1, t.ang.y);
    let fr = 27.0;
    let ph = z * fr;
    let w = pow(0.5 + 0.5 * cos(ph), 5.0);
    let dw = -2.5 * pow(0.5 + 0.5 * cos(ph), 4.0) * sin(ph) * fr;
    let brk = 0.55 + 0.45 * vnoised(vec3f(q.x * 3.5, 2.0 * f32(s.toe), q.z * 7.0)).w;
    let a = (c1 + c2) * s.near * ex * brk * ramp(0.09, 0.03, px);
    grad.z += -dw * 0.0105 * a;
    cav += w * a * 1.9;
  }
  // --- 足裏の皮膚隆線と大きな皺 ---
  if (sole > 0.02 && px < 0.03) {
    let r = p.x * 0.55 + p.z + vnoised(p * 0.6 + 40.0).w * 1.6;
    let gz = cos(r * 105.0) * 105.0 * 0.0006 * sole * ramp(0.03, 0.01, px);
    grad += vec3f(0.55, 0.0, 1.0) * gz;
  }
  // 小さな色素斑
  let mo = worley(p * 0.55 + 13.0); let fr2 = worley(p * 1.9 + 29.0);
  mel += A.w * (0.9 * ramp(0.05, 0.022, mo.x) * step(0.66, mo.z) + 0.28 * ramp(0.10, 0.04, fr2.x) * step(0.70, fr2.z)) * (1.0 - sole);

  var alb = skinAlbedo(mel, hem, yellow);
  if (vm > 0.01) {
    let wq = p * vec3f(0.62, 0.35, 0.30);
    let nq = vnoised(wq + vec3f(vnoised(p * 0.5 + 21.0).w, 0.0, vnoised(p * 0.5 + 57.0).w) * 0.42 + 4.7);
    let a = nq.w * 5.0; let line = exp(-a * a) * ramp(-0.55, 0.25, n1);
    alb *= mix(vec3f(1.0), vec3f(0.66, 0.90, 1.0), line * vm);
  }
  alb *= 1.0 - 0.16 * sat(cav);
  var o: SkinSurf;
  o.albedo = alb;
  // 遠目で見えなくなった皮溝は、つやの広がりとして残す
  o.rough = clamp(B.z + 0.07 * n2 + 0.07 * n3 + 0.05 * n4 + 0.05 * C.x * (1.0 - f1) + 0.07 * sole + 0.05 * heel - 0.07 * B.w * (0.6 + 0.4 * n2) + 0.05 * sat(cav), 0.2, 0.9);
  o.spec = mix(0.75, 1.15, B.w) * (1.0 - 0.45 * sat(cav));
  o.grad = grad;
  o.sss = B.y * mix(1.0, 0.72, max(sole, heel));
  return o;
}
