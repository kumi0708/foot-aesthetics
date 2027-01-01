// 爪甲の解析的 SDF。趾ローカル座標 q = (横, 上, 軸) で評価し、縁を鋭く保つ
struct NailHit { t: f32, toe: u32, q: vec3f, e: f32, h: f32 }

// 外形: 近位は丸い甘皮線、遠位は丸み(roundness)で変わる自由縁
fn nailOutline(i: u32, f: u32, u: f32, s: f32) -> f32 {
  let a = shape.nail[i];
  let nl = look.nailShape[f];           // x 長さ, y 丸み, z 厚み, w 甘皮
  let w = a.z; let ext = nl.x * a.y;
  let y0 = -a.y; let y1 = a.y * 0.92 + ext;
  let y = s - a.x;
  // 側縁はわずかに先細り
  let hw = w * (1.0 - 0.06 * sq(max(y, 0.0) / y1));
  let side = abs(u) - hw;
  let k = u / w;
  let prox = (y0 + w * cuticleCurve(k)) - y;
  let tipR = mix(0.12, 0.75, nl.y);
  let dist = y - (y1 - tipR * w * k * k * mix(k * k, 1.0, nl.y));
  return smax(smax(side, prox * 0.8, 0.34 * w), dist * 0.86, mix(0.12, 0.35, nl.y) * w);
}
fn nailSDF(i: u32, f: u32, q: vec3f) -> f32 {
  let e = nailOutline(i, f, q.x, q.z);
  let th = shape.nailH[i].w * look.nailShape[f].z;
  let v = q.y - nailTop(i, q.x, q.z);
  // 縁に向かって薄くし、皮膚へ自然に潜り込ませる
  let edge = ramp(0.0, -0.09, e);
  let dv = (abs(v + th * 0.5) - th * 0.5 * mix(0.55, 1.0, edge)) * 0.9;
  return smax(dv, e, 0.028);
}
// 爪は小さな領域に限られるので、包含球を通る光線だけ詳細に進める
fn marchNails(f: u32, o: vec3f, d: vec3f, tmax: f32) -> NailHit {
  var hit = NailHit(-1.0, 0u, vec3f(0.0), 0.0, 0.0);
  var best = tmax;
  for (var i = 0u; i < 5u; i++) {
    let c = pose[f].nailC[i];
    let oc = o - c.xyz;
    let b = dot(oc, d); let h = b * b - dot(oc, oc) + c.w * c.w;
    if (h < 0.0) { continue; }
    let r = sqrt(h);
    var t = max(-b - r, 0.0); let te = min(-b + r, best);
    for (var k = 0; k < 40; k++) {
      if (t > te) { break; }
      let q = toeLocal(pose[f].toes[i], bodyLocal(pose[f], o + d * t));
      let v = nailSDF(i, f, q);
      if (v < 0.0008) {
        best = t; hit = NailHit(t, i, q, nailOutline(i, f, q.x, q.z), 0.0);
        break;
      }
      t += max(v * 0.85, 0.002);
    }
  }
  return hit;
}
fn nailNormal(f: u32, i: u32, p: vec3f) -> vec3f {
  let h = 0.006; let k = vec2f(1.0, -1.0);
  var n = vec3f(0.0);
  for (var j = 0; j < 4; j++) {
    var e = k.xyy; if (j == 1) { e = k.yyx; } else if (j == 2) { e = k.yxy; } else if (j == 3) { e = k.xxx; }
    n += e * nailSDF(i, f, toeLocal(pose[f].toes[i], bodyLocal(pose[f], p + e * h)));
  }
  return normalize(n);
}
