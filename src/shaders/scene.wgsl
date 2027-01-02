// 距離場ボリュームの標本化とレイマーチング

struct Ray { o: vec3f, d: vec3f }

const VEXT = vec3f(f32(CNX), f32(CNY), f32(CNZ)) * 4.0 * VOX;

fn volUV(f: u32, q: vec3f) -> vec3f {
  let h = 0.5 / (f32(CNX) * 4.0);
  let x = clamp(q.x / VEXT.x, h, 1.0 - h);
  return vec3f((x + f32(f)) * 0.5, q.y / VEXT.y, q.z / VEXT.z);
}
fn coarseUV(f: u32, q: vec3f) -> vec3f {
  let h = 0.5 / f32(CNX);
  let x = clamp(q.x / VEXT.x, h, 1.0 - h);
  return vec3f((x + f32(f)) * 0.5, q.y / VEXT.y, q.z / VEXT.z);
}
@bind var legT: texture_3d<f32>;
fn legOf(f: u32, p: vec3f) -> vec3f { return legInv(pose[f].legQ, pose[f].legP, p); }
// 脚の距離場(下腿の座標)。布は肌のすぐ外に一定の厚みで重なる。箱の外では、距離を大きく見積もらない
fn legD(f: u32, l: vec3f) -> vec2f {
  let q = kneeStraight(pose[f].knee.x, l); let gap = foldGap; legY = q.y; let c = clamp(q, LEG0 + LVOX, LEG0 + LEXT - LVOX); let out = length(q - c);
  let t = textureSampleLevel(legT, lin, (c - LEG0) / LEXT, 0.0).x; let d = select(t, max(out, t - out), out > 0.0 && t > 0.0);
  let e = select(d, min(d, gap + 0.25), d > 0.0);   // 折り重なった反対側の肉を、飛び越えない
  return vec2f(e, e - select(0.0, LEGCLOTH, look.texC[f].w > 0.5));
}
// p は足ローカル。x = 皮膚, y = 布の外包
// 継ぎ目より上の点が、下腿の側に属するか。傾いた継ぎ目の間では、外にある方の面を採る
fn onLeg(f: u32, p: vec3f, l: vec3f) -> bool {
  if (l.y <= LCUT) { return false; } let e = seamTilt(f); if (e <= 0.0 || l.y > seamY(e, l)) { return true; }
  return legD(f, l).x < footD(f, p).x;
}
fn volD(f: u32, p: vec3f) -> vec2f {
  if (p.y > 9.5 || pose[f].knee.w > 0.0) { let l = legOf(f, p); if (onLeg(f, p, l)) { return legD(f, l); } }
  return footD(f, p);
}
fn footD(f: u32, p: vec3f) -> vec2f {
  let q = p - pose[f].vol.xyz;
  let c = textureSampleLevel(coarseT, lin, coarseUV(f, q), 0.0).xy;
  let m = min(c.x, c.y);
  if (m > 0.24) { return c - 0.14; }
  if (max(c.x, c.y) < -0.24) { return c + 0.14; }
  return textureSampleLevel(fineT, lin, volUV(f, q), 0.0).xy;
}

// 手動の三次 B-spline。ハードウェア補間の 8bit 重みでは光沢に縞が出るため、法線だけは厳密に求める
fn volGrad(f: u32, p: vec3f, ch: u32) -> vec4f {
  if (p.y > 9.5 || pose[f].knee.w > 0.0) { let l = legOf(f, p); if (onLeg(f, p, l)) { return legGrad(f, l); } }
  let q = (p - pose[f].vol.xyz) / VOX - 0.5;
  let b = floor(q); let t = q - b;
  let wx = bsw(t.x); let wy = bsw(t.y); let wz = bsw(t.z);
  let dx = bswd(t.x); let dy = bswd(t.y); let dz = bswd(t.z);
  let hi = vec3i(i32(CNX) * 4 - 1, i32(CNY) * 4 - 1, i32(CNZ) * 4 - 1);
  var g = vec4f(0.0);
  for (var k = 0; k < 4; k++) { for (var j = 0; j < 4; j++) {
    var a = 0.0; var ad = 0.0;
    for (var i = 0; i < 4; i++) {
      let c = clamp(vec3i(b) + vec3i(i, j, k) - 1, vec3i(0), hi);
      let v = textureLoad(fineT, vec3i(c.x + i32(f) * i32(CNX) * 4, c.yz), 0)[ch];
      a += wx[i] * v; ad += dx[i] * v;
    }
    g += vec4f(ad * wy[j] * wz[k], a * dy[j] * wz[k], a * wy[j] * dz[k], a * wy[j] * wz[k]);
  } }
  return vec4f(g.xyz / VOX, g.w);
}

fn boxHit(o: vec3f, d: vec3f, lo: vec3f, hi: vec3f) -> vec2f {
  let inv = 1.0 / select(d, vec3f(1e-6), abs(d) < vec3f(1e-6));
  let a = (lo - o) * inv; let b = (hi - o) * inv;
  let mn = min(a, b); let mx = max(a, b);
  return vec2f(max(max(mn.x, mn.y), mn.z), min(min(mx.x, mx.y), mx.z));
}

fn legGrad(f: u32, l: vec3f) -> vec4f {
  let a = pose[f].knee.x; let sl = kneeStraight(a, l); let g = legGradS(sl, 0u);
  return vec4f(qrot(pose[f].legQ, kneeTurn(a, sl, g.xyz)), g.w);
}
// 伸ばした脚の座標での勾配。ch: 0 = 肌, 1 = 革の下地
fn legGradS(sl: vec3f, ch: u32) -> vec4f {
  let q = (sl - LEG0) / LVOX - 0.5; let b = floor(q); let t = q - b;
  let wx = bsw(t.x); let wy = bsw(t.y); let wz = bsw(t.z); let dx = bswd(t.x); let dy = bswd(t.y); let dz = bswd(t.z);
  let hi = vec3i(LDIM) - 1; var g = vec4f(0.0);
  for (var k = 0; k < 4; k++) { for (var j = 0; j < 4; j++) {
    var e = 0.0; var ed = 0.0;
    for (var i = 0; i < 4; i++) { let v = textureLoad(legT, clamp(vec3i(b) + vec3i(i, j, k) - 1, vec3i(0), hi), 0)[ch]; e += wx[i] * v; ed += dx[i] * v; }
    g += vec4f(ed * wy[j] * wz[k], e * dy[j] * wz[k], e * wy[j] * dz[k], e * wy[j] * wz[k]);
  } }
  return vec4f(g.xyz / LVOX, g.w);
}
// 足の距離場を読むのは、下腿の継ぎ目より下の区間だけ。[t0, t1] をその範囲へ縮める
fn belowCut(f: u32, lo: vec3f, ld: vec3f, r: vec2f) -> vec2f {
  let e = seamTilt(f); let h = LCUT + 0.02; let y = lo.y - e * (9.0 - lo.z); let v = ld.y + e * ld.z; if (abs(v) < 1e-5) { return select(vec2f(1.0, 0.0), r, y < h); }
  let x = (h - y) / v; return select(vec2f(max(r.x, x), r.y), vec2f(r.x, min(r.y, x)), v > 0.0);
}
// 脚との交差。曲がったひざの上と下を別々の箱で囲み、両方を覆う区間を進む
fn legSpan(f: u32, lo: vec3f, ld: vec3f, top: f32, pad: f32) -> vec2f { return legSpanK(pose[f].knee.x, lo, ld, top, pad); }
fn legSpanK(a: f32, lo: vec3f, ld: vec3f, top: f32, pad: f32) -> vec2f {
  let w4 = vec4f(-pad, pad, -pad, pad); let S = shape.legBox[0] + w4; let T = shape.legBox[1] + w4; let hi = min(top, LEG0.y + LEXT.y - 0.3);
  var o = lo; var d = ld; var back = S.z; var up = KS + KL;
  if (a >= 0.01) {
    // 太ももの側は、曲げ終わりから先だけを、太ももに沿う座標で囲む
    let c = cos(a); let s = sin(a); let R = KL / a; let y = lo.y - KS; let w = R - KZ + lo.z;
    o = vec3f(lo.x, KS + KL + y * c - w * s, KZ - R + y * s + w * c); d = vec3f(ld.x, ld.y * c - ld.z * s, ld.y * s + ld.z * c);
    back = min(back, KZ - R * (1.0 - c) - (KZ - T.z) * c); up = KS + (R + T.w - KZ) * select(s, 1.0, c < 0.0); if (c < 0.0) { back = min(back, KZ - R + (R + T.w - KZ) * c); }
  }
  let A = boxHit(lo, ld, vec3f(S.x, LCUT, back), vec3f(S.y, up + 0.3, S.w));
  let B = boxHit(o, d, vec3f(T.x, KS + KL - 0.5, T.z), vec3f(T.y, hi, T.w));
  if (A.x > A.y || A.y < 0.0) { return B; } if (B.x > B.y || B.y < 0.0) { return A; }
  return vec2f(min(A.x, B.x), max(A.y, B.y));
}
fn marchLeg(f: u32, lo: vec3f, ld: vec3f, t0: f32, t1: f32, ch: u32, steps: i32, top: f32) -> f32 {
  let bx = legSpan(f, lo, ld, top, 0.0);
  var t = max(t0, bx.x); let te = min(t1, bx.y); if (t >= te) { return -1.0; } let hi = min(top, LEG0.y + LEXT.y - 0.3); var near = 1.0;
  for (var i = 0; i < steps; i++) {
    let v = legD(f, lo + ld * t); let h = max(select(v.x, v.y, ch == 1u), legY - hi);
    if (h < 0.0015) { if (h < 0.0 && i > 0) { t += h; } return max(t, 1e-4); }
    t += max(h * 0.94, 0.006); near = h;
    if (t > te) { if (ch == 1u && t1 <= bx.y) { return te; } return -1.0; }
  }
  return select(-1.0, t, near < 0.04);   // 面すれすれで歩数を使い切った光線は、当たりとみなす
}

// 足1本との交差。戻り値は足ローカルの距離(cm)、外れたら負
fn marchFoot(f: u32, o: vec3f, d: vec3f, t0: f32, t1: f32, ch: u32, steps: i32, top: f32) -> f32 {
  let lq = legOf(f, o); let ld = qrot(qinv(pose[f].legQ), d);
  let leg = marchLeg(f, lq, ld, t0, t1, ch, steps, top);
  let a = marchLow(f, o, d, t0, select(t1, leg, leg > 0.0), ch, steps, lq, ld, t1);
  return select(leg, a, a > 0.0);
}
fn marchLow(f: u32, o: vec3f, d: vec3f, t0: f32, t1: f32, ch: u32, steps: i32, lq: vec3f, ld: vec3f, full: f32) -> f32 {
  let lo = pose[f].vol.xyz;
  let bx = belowCut(f, lq, ld, boxHit(o, d, lo + 0.1, lo + VEXT - 0.1));
  var t = max(t0, bx.x); let te = min(t1, bx.y);
  if (t >= te) { return -1.0; }
  var pd = 1.0;
  for (var i = 0; i < steps; i++) {
    let v = footD(f, o + d * t);
    let h = select(v.x, v.y, ch == 1u);
    if (h < 0.0012) {
      if (h < 0.0 && i > 0) { t += h; }
      return max(t, 1e-4);   // 形状の内側から始まる光線も「遮蔽あり」として扱う
    }
    t += max(h * 0.92, 0.004);
    if (t > te) {
      // 布は皮膚のすぐ外にあるので、終点(皮膚)に届いたなら必ず布を通っている
      if (ch == 1u && full <= bx.y) { return te; }
      return -1.0;
    }
    pd = h;
  }
  return select(-1.0, t, pd < 0.05);
}
