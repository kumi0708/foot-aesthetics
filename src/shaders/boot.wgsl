// 長いブーツの筒。脚の革の下地(legT の2番目)から一定の厚みで立ち上げるので、ひざや足首を曲げても脚に付いて動く。
// 下腿の座標で BLB より下は靴の距離場、上はここが受け持ち、境目の少し上までを混ぜて段をなくす
struct BootF { d: f32, last: f32, cut: f32, lace: f32, q: vec3f, turn: f32, zip: f32 }   // q = 閉じて伸ばした筒での位置
// 筒のひざの曲がり。脚から離れた筒はまっすぐ立つ
fn shaftKnee(f: u32) -> vec2f { return kneeV(f) * (1.0 - shoeP[f].z.z); }
fn shaftOf(f: u32, p: vec3f) -> vec3f { return legInv(shoeP[f].sq, shoeP[f].sp, p); }

// 履き口の線。正の側に革はない。q = 伸ばした脚の座標
fn bootCut(f: u32, q: vec3f) -> f32 {
  let k = look.shoeB[f].x; var top = shoeP[f].b.y; let fz = (q.z - KZ) / 4.0; let fr = fz / sqrt(1.0 + 0.6 * fz * fz); let sx = -q.x / 4.5; let side = sx / sqrt(1.0 + 0.6 * sx * sx);
  if (k == 12.0) { top += 0.7 * fr; } else if (k == 19.0) { top += 0.5 * fr; } else if (k == 13.0) { top += 1.1 * fr + 0.5 * side; }
  else if (k == 15.0) { top += 0.7 - 3.0 * exp(-sq(q.x / 1.9)); }
  else if (k == 17.0) { top += 1.8 * fr; } else if (k == 18.0) { top += 0.9 * fr + 1.3 * side; }
  return (q.y - top) * 0.94;
}
fn bootRaw(f: u32, q: vec3f) -> f32 {
  let c = clamp(q, LEG0 + LVOX, LEG0 + LEXT - LVOX); let out = length(q - c);
  let t = textureSampleLevel(legT, lin, (c - LEG0) / LEXT, 0.0).y; let d = select(t, max(out, t - out), out > 0.0 && t > 0.0);
  if (d > 2.5) { return d - 1.3; }
  let D = look.shoeD[f]; var e = bootEase(look.shoeB[f].x, q, D.y);
  // 下ろしていく間は、たるんだ革がしわになって溜まる
  let gone = D.x - shoeP[f].b.y; if (gone > 0.01) { e += 0.55 * slouch(q) * ramp(0.0, 8.0, gone); }
  return d - e;
}
// p = 足の座標, l = 筒の座標
fn bootField(f: u32, p: vec3f, l: vec3f) -> BootF {
  var q = kneeStraight(shaftKnee(f), l); var zip = -1e3; var turn = 0.0;
  if (SHOE_OPEN && shoeP[f].z.x > 0.0) { let R = unroll(shoeP[f].z, shoeP[f].b.w, q); q = R.p; zip = R.cut * 0.94; turn = R.turn; }
  var last = bootRaw(f, q); if (bootTouch(f, l, last)) { last = touching(f, q.y, last, bootRival(f, l)); }
  if (l.y < BLB + 1.6 && last < 1.2) {
    let s = shoeLocal(shoeP[f], p);
    if (shoeIn(s)) { last = mix(textureSampleLevel(shoeT, lin, shoeUV(f, s), 0.0).y, last, ramp(BLB + 0.1, BLB + 1.5, l.y)); }
  }
  let cut = bootCut(f, q); var lace = 1e3;
  if (look.shoeB[f].x == 14.0) { let S = shoeP[f]; lace = laceD(qrot(S.lq, qrot(S.sq, q) + S.sp.xyz) + S.lp.xyz, last, S.lp.w + S.b.y - 0.6); }
  return BootF(min(shoeSheet(last, max(cut, zip), false), lace), last, cut, lace, q, turn, zip);
}
// 履いて落ち着いた筒は、もう片方の脚に押されて肌と同じようにつぶれる
fn bootTouch(f: u32, l: vec3f, d: f32) -> bool { return pose[f].touch.y > 0.5 && shoeP[f].z.z <= 0.0 && l.y > 14.0 && d < 2.6; }
fn bootRival(f: u32, l: vec3f) -> f32 { let d = legRaw(1u - f, rival(f, l), false); return (d - bootSkin(1u - f, legY)) / pose[f].rivT.w; }
// 光線の区間を、境目の下側(below)か上側へ縮める
fn bootClip(lo: vec3f, ld: vec3f, r: vec2f, below: bool) -> vec2f {
  if (abs(ld.y) < 1e-5) { return select(vec2f(1.0, 0.0), r, (lo.y < BLB) == below); }
  let x = (BLB - lo.y) / ld.y; return select(vec2f(max(r.x, x), r.y), vec2f(r.x, min(r.y, x)), (ld.y > 0.0) == below);
}
fn bootMarch(f: u32, o: vec3f, d: vec3f, t0: f32, tmax: f32, steps: i32) -> f32 {
  let top = shoeP[f].b.y; if (shoeP[f].b.z <= 0.0 || top <= BLB) { return -1.0; }
  let lo = shaftOf(f, o); let ld = qrot(qinv(shoeP[f].sq), d); var wide = 0.0; if (SHOE_OPEN) { wide = 11.0 * shoeP[f].z.x; }
  let b = bootClip(lo, ld, legSpanK(shaftKnee(f), lo, ld, max(top + 1.8, KS + KL), 1.7 + wide), false); var t = max(t0, b.x); let te = min(tmax, b.y);
  if (t >= te) { return -1.0; }
  let k = select(0.9, 0.72, look.shoeB[f].x == 16.0 || top < look.shoeD[f].x - 0.01 || wide > 0.0);
  for (var i = 0; i < steps; i++) {
    let h = bootField(f, o + d * t, lo + ld * t).d;
    if (h < 0.003 + 0.02 * sq(max(2.0 * f32(i) / f32(steps) - 1.0, 0.0))) { return max(t + min(h, 0.0), 1e-4); }
    t += max(h * k, 0.012); if (t > te) { return -1.0; }
  }
  return -1.0;
}
// 脚の表面の点が、筒に覆われているか
fn bootOver(f: u32, p: vec3f) -> bool {
  if (shoeP[f].b.z <= 0.0 || (SHOE_OPEN && shoeP[f].z.z > 0.0)) { return false; }
  let l = legOf(f, p); return l.y > 9.0 && kneeStraight(kneeV(f), l).y < shoeP[f].b.y - 0.2;
}
