// 靴とジュエリーのレイ交差
// 粗い距離場での距離。箱の外は 0 を返して細かい側へ任せる
fn shoeFar(f: u32, q: vec3f) -> f32 {
  let u = (q - SHOE0) / SEXT; if (any(u < vec3f(0.0)) || any(u > vec3f(1.0))) { return 0.0; }
  let h = 0.5 / f32(SNX / 4u); return textureSampleLevel(shoeC, lin, vec3f((clamp(u.x, h, 1.0 - h) + f32(f)) * 0.5, u.yz), 0.0).x;
}
fn shoeMarch(f: u32, o: vec3f, d: vec3f, tmax: f32) -> f32 { return shoeMarchN(f, o, d, 0.0, tmax, 56); }
fn shoeMarchN(f: u32, o: vec3f, d: vec3f, t0: f32, tmax: f32, steps: i32) -> f32 {
  let S = shoeP[f]; if (S.a.y < 0.5) { return -1.0; }
  // 靴全体の包含箱。屈曲を見込んで少し広げる
  let lo = qrot(qinv(S.q), o - S.p.xyz); let ld = qrot(qinv(S.q), d);
  var side = 0.0; if (SHOE_OPEN) { side = select(0.0, 5.0, S.o.y > 0.0) + 1.8 * abs(S.o.x); } var rear = 1.5 * step(0.001, abs(S.o.x)); if (HAS_BOOT && SHOE_OPEN && S.z.x > 0.0) { side += 4.0; rear += 5.0; } let bx = boxHit(lo, ld, SHOE0 * S.a.z - vec3f(side, 2.5, rear), (SHOE0 + SEXT) * S.a.z + vec3f(side, 3.5, 0.0));
  var t = max(t0, bx.x); var te = min(tmax, bx.y);
  if (HAS_BOOT && S.b.y > BLB) {   // 筒が立っている間、境目より上は boot.wgsl が受け持つ
    let c = bootClip(shaftOf(f, o), qrot(qinv(S.sq), d), vec2f(t, te), true); t = c.x; te = c.y;
  }
  if (t >= te) { return -1.0; }
  let mid = 0.10 + 0.5 * select(0.075, 0.16, look.shoeB[f].x == 6.0); var pt = t; var ps = 0.0;
  let n = select(steps, steps * 2, SHOE_OPEN && S.o.y > 0.0);   // 開いた帯の境目では細かく刻むので、歩数を足す
  for (var i = 0; i < n; i++) {
    let q = shoeLocal(S, o + d * t);
    var far = shoeFar(f, q);
    // 左右へ開いた帯は元の距離場と違う場所にある。変形の境目を一歩で越えない
    var gap = 1e3; if (SHOE_OPEN && S.o.y > 0.0) { gap = max(openGap, 0.05) * S.a.z; far = min(far, gap); }
    if (far > 0.35) { t += (far - 0.16) * S.a.z; ps = 0.0; if (t > te) { return -1.0; } continue; }
    var h = 0.35; var sd = 0.0;
    if (shoeIn(q)) { let e = shoeDist(f, q); h = min(e.x, far + 0.20) * S.a.z; sd = e.y - mid; }
    let open = SHOE_OPEN && q.y > 39.0; if (open) { h = gap; }
    // 革すれすれに進む光線は歩数を使い切って抜けてしまう。残りが少なくなるほど、当たりとみなす幅を広げる
    if (!open && h < 0.004 + 0.03 * sq(max(2.0 * f32(i) / f32(n) - 1.0, 0.0))) { return max(t + min(h, 0.0), 1e-4); }   // 行き過ぎた分は表面まで戻す
    // 薄い革を1歩で飛び越えたら、芯の位置を二分法で求め、そこに革があれば表面まで戻る
    if (ps * sd < 0.0) {
      var a = pt; var b = t;
      for (var k = 0; k < 6; k++) { let m = 0.5 * (a + b); if ((shoeDist(f, shoeLocal(S, o + d * m)).y - mid) * ps > 0.0) { a = m; } else { b = m; } }
      if (shoeDist(f, shoeLocal(S, o + d * b)).x < 0.0) {
        a = pt;
        for (var k = 0; k < 8; k++) { let m = 0.5 * (a + b); if (shoeDist(f, shoeLocal(S, o + d * m)).x > 0.004) { a = m; } else { b = m; } }
        return max(b, 1e-4);
      }
    }
    pt = t; ps = sd;
    t += max(min(h, gap) * 0.85, 0.012);
    if (t > te) { return -1.0; }
  }
  return -1.0;
}
