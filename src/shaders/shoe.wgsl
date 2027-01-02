// 靴: 物理で落ち着いた足の外包を「木型」とし、その外側に甲革・底・ヒール・ストラップを組み立てる。
// 座標は靴ローカル(静止立位の足ローカルと同じ)。S = (種類, ヒール差, 前底厚, ヒール幅), U = (幅, つま先, ストラップ, サイズ)
// k = 焼き込み用の区分(底側の区分 + 帯なら 8)
struct ShoeD { d: f32, last: f32, reg: f32, k: f32, cut: f32, solid: f32 }   // reg: 0 甲革 1 中敷 2 本底 3 ヒール 4 ストラップ 5 飾り

fn uni(a: ShoeD, d: f32, reg: f32) -> ShoeD { if (d < a.d) { return ShoeD(d, a.last, reg, a.k, a.cut, a.solid); } return a; }

// 履き口: 負の側に革がある
fn topline(kind: u32, p: vec3f, I: f32, zh: f32, H: f32) -> f32 {
  let h = p.y - I; let x = p.x - 0.35;
  if (kind > 10u) { return -6.0; }   // 長いブーツは、脚の側の筒へそのまま続く
  if (kind == 7u) { return h - 11.2 - 0.5 * sin(p.z * 0.5); }                             // ショートブーツ
  if (kind == 6u) { return smin(h - 6.4 - 0.10 * abs(p.z - 5.0) * step(p.z, 5.0), 12.3 - p.z, 1.6); }   // スニーカー
  var vz = 18.3; var back = 5.0; var side = 2.5;
  back -= 1.0 * ramp(9.5, 12.0, H);   // 足が立つ高いヒールでは、踵の革を低くして足の出入りを妨げない
  if (kind == 5u) { vz = 18.6; back = 4.4; side = 2.2; }
  if (kind == 1u) { vz = 18.6; side = 2.3; }
  let t = sat((p.z - zh) / (vz - zh));
  let T = mix(back, side, ramp(0.0, 0.55, t)) + 0.9 * ramp(0.4, 0.95, t);
  let throat = vz + 0.2 - 0.115 * x * x;   // 横の革の高さをほぼ保ったまま、前端を丸い U 字で閉じる
  // 平面で見た開口。甲の低い足でも左右の革が甲の上で閉じない
  let zc = 0.5 * (vz + zh - 1.4); let u = vec2f(x / 2.35, (p.z - zc) / (vz - zc));
  let hole = (1.0 - pow(pow(abs(u.x), 2.2) + pow(abs(u.y), 2.2), 1.0 / 2.2)) * 2.35;
  // 土踏まずの壁は内側へくびれて開口の中に入る。甲が高く閉じる心配のない後ろ側では、開口で壁を削らない
  let d = smax(smin(h - T, throat - p.z, 2.4), smin(hole, h - 1.7 - 5.0 * ramp(15.5, 12.5, p.z), 0.5), 1.1);
  // 10cm を超えるヒールでは、すねが履き口より前へ出る。革が足首を登らないよう高さでも断つ
  if (H < 9.05) { return d; }
  return smax(d, h - mix(7.5, 4.3, ramp(9.0, 11.0, H)) - 8.0 * ramp(vz - 3.0, vz - 7.0, p.z), 0.4);
}

// つま先の箱。平面形は超楕円、断面は丸いドーム。陰関数を勾配で割って距離に直す
fn toeBox(p: vec3f, I: f32, zt: f32, U: f32, W0: f32, hgt: f32) -> f32 {
  let W = W0 * mix(0.55, 1.0, ramp(9.0, 17.0, p.z)); let L = zt - 15.5;
  let e = mix(2.9, 1.7, U); let a = mix(2.1, 1.45, U); let c = 2.4;
  let t = max(p.z - 15.5, 0.0) / L; let cx = mix(-0.1, 0.95, sq(sat(t)));
  let h = hgt * mix(1.0, 0.86, sat(t));
  let x = abs(p.x - cx) / W; let y = max(p.y - I + 0.1, 0.0) / h;
  let N = pow(x, a) + pow(t, e) + pow(y, c) - 1.0;
  let g = vec3f(a * pow(max(x, 0.02), a - 1.0) / W, c * pow(y, c - 1.0) / h, e * pow(t, e - 1.0) / L);
  return smax(N / max(length(g), 0.16), 9.5 - p.z, 1.0);
}

fn shoeSDF(f: u32, P: FootPose, p0: vec3f) -> ShoeD {
  let S = look.shoeB[f]; let U = look.shoeC[f];
  let kind = u32(S.x); let H = S.y; let plat = S.z; let zh = heelZ(H);
  let p = vec3f(p0.x / U.x, p0.yz);
  let I = insoleY(p.z, H, plat);
  // 中底の傾きのぶん、高さの差は実距離より大きく出る
  let tilt = 1.0 / length(vec2f(1.0, (insoleY(p.z + 0.2, H, plat) - insoleY(p.z - 0.2, H, plat)) / 0.4));
  let sandal = kind == 3u || kind == 9u || kind == 10u;
  if (!sandal) { span = 1.7; }   // 木型は趾の谷を写さない
  lastForm = true;
  var hull = footSDF(f, p).hull;
  // 張った革は腱や趾の谷へ落ち込まない。左右の点がともに内側なら、その間も内側とみなす
  // 範囲の端で急に切り替えると、そこで革に段が付く
  let taut = ramp(8.5, 11.5, p.z) * ramp(23.0, 21.0, p.z) * ramp(0.3, 1.3, p.y - I);
  if (taut > 0.0 && abs(hull) < 1.6) {
    let h0 = hull;
    for (var i = 0; i < 4; i++) {
      let s = vec3f(0.4 + 0.42 * f32(i), 0.0, 0.0);
      hull = smin(hull, smax(footSDF(f, p + s).hull, footSDF(f, p - s).hull, 0.15) + 0.02, 0.12);
    }
    hull = mix(h0, hull, taut);
  }
  let tall = kind > 10u; let L = legInv(poseShoe[f].legQ, poseShoe[f].legP, p);
  if (tall) {
    // 革は踵からアキレス腱のくびれへ落ち込まず、ふくらはぎの下までなめらかに渡る
    let A = vec3f(0.0, H + plat + 3.3, zh + 2.75); let B = qrot(poseShoe[f].legQ, vec3f(0.0, 15.5, 3.95)) + poseShoe[f].legP.xyz;
    let c = segDist(p, A, B); hull = smin(hull, c.x - mix(2.45, 2.0, c.y) + 3.0 * sq(ramp(7.5, 13.5, L.y)), 2.0);
    if (L.y > 5.0) { hull -= bootEase(S.x, L, look.shoeD[f].y); }
  }
  let toeU = select(U.y, 0.12 * U.y, kind == 6u || sandal) * select(1.0, 0.3, kind == 13u || kind == 14u);
  let zt = select(mix(25.3, 27.0, U.y), select(25.7, 25.0, sandal), kind == 6u || sandal) - select(0.0, 0.5, kind == 5u);
  // --- 木型 ---
  // 踵の革は、丸い踵に沿って下で巻き込ませず、いちばん張り出す高さの輪郭をほぼ垂直に底まで下ろす
  let rear = ramp(zh + 5.5, zh + 1.5, p.z);
  if (!sandal && rear > 0.0 && p.y < I + 2.0) {
    let full = footSDF(f, vec3f(p.x, I + 1.9, p.z)).hull + 0.10 * sq((I + 2.0 - p.y) / 2.0);
    hull = mix(hull, smin(hull, full, max(0.3 * sat(I + 2.0 - p.y), 0.01)), rear);
  }
  var last = hull;
  if (!sandal) {
    let b = toeBox(p, I, zt, toeU, 4.05, select(3.3, 3.75, kind == 6u));
    last = smin(last, b, 1.9);
  }
  // 中底より下には広がらない
  let lastC = smax(last, I - 0.05 - p.y, 0.25);
  var r = ShoeD(1e3, lastC, 0.0, 1e3, 1e3, 1e3); var cut = 1e3; var strap = 1e3;
  // --- 底の平面形: 中底のすぐ上の断面を写す ---
  let seat = select(0.0, 1.3 * ramp(zh + 5.5, zh + 1.5, p.z), !sandal);   // 革を下ろした踵の輪郭に底を合わせる
  let pf = vec3f(p.x, max(I + 0.55 + seat, 0.75), p.z);
  var out = footSDF(f, pf).hull;
  if (p.y < I + select(1.0, 2.6, kind == 6u)) {
    // 底の輪郭も革と同じく均し、骨の出っ張りを写さない
    let o0 = out; out = 0.28 * out + 0.18 * (footSDF(f, pf + vec3f(0.0, 0.0, 0.7)).hull + footSDF(f, pf - vec3f(0.0, 0.0, 0.7)).hull + footSDF(f, pf + vec3f(0.0, 0.0, 1.4)).hull + footSDF(f, pf - vec3f(0.0, 0.0, 1.4)).hull);
    // 踵の丸い後端は均すと縮むため、そのまま使う
    out = mix(o0, out, ramp(5.5, 9.5, p.z));
  }
  {
    // 横アーチの下で底に穴が開かないよう、中央を芯で埋める
    out = smin(out, length(vec2f(p.x, p.z - clamp(p.z, zh + 0.6, 19.0))) - 1.9, 0.6);
    // スニーカーと厚底は、ふまずを絞らずに底をつなぐ
    if (kind == 6u) { out = smin(out, length(vec2f(p.x + 0.3, p.z - clamp(p.z, 3.4, 18.0))) - 3.05, 1.6); }
    out = smin(out, toeBox(vec3f(p.x, I, p.z), I, zt, toeU, select(4.05, 4.3, sandal), 3.0), 1.0);
  }
  // スニーカーの甲革は底の縁まで下ろし、ふまずの脇に隙間を残さない
  if (kind == 6u) { last = smin(last, max(out + 0.02 + 0.16 * sq(max(p.y - I, 0.0)), p.y - I - 2.4), 0.9); r.last = smax(last, I - 0.05 - p.y, 0.25); }
  var th = select(0.32, 0.5, kind == 10u); if (kind == 14u) { th = plat - 0.05; } var bot = I - th; var ext = 0.10;
  if (kind == 6u) { bot = 0.55 * sq(sat((p.z - 20.5) / 6.0)) + 0.25 * sq(sat((3.0 - p.z) / 3.0)); ext = 0.24; }
  if (kind == 14u) { bot += 0.35 * sq(sat((p.z - 20.0) / 6.0)); ext = 0.20; }
  if (kind == 8u) { bot = min(0.45 * sq(sat((p.z - 19.0) / 6.0)), I - 0.3); ext = 0.14; }
  if (kind == 5u || kind == 10u) { bot = min(bot, 0.25 * sq(sat((p.z - 19.5) / 6.0))); ext = 0.12; }
  let slabTop = p.y - (I + select(-0.03, 0.22 + 0.30 * ramp(20.0, 25.0, p.z) + 0.16 * ramp(6.0, 1.0, p.z), kind == 6u && out > -0.25));
  let flare = select(0.0, 0.16 * sat((I - p.y) / 3.0), kind == 8u || kind == 6u);
  let slab = smax(out - ext - flare, max(slabTop * tilt, bot - p.y) * 0.96, 0.10);
  // 足の載る上面は中敷として区別する
  r = uni(r, slab, select(2.0, 1.0, kind != 6u && p.y > I - 0.2 / tilt && out < -0.05));
  // --- ヒール ---
  if (kind == 1u || kind == 2u || kind == 3u || kind == 4u || kind == 9u || kind == 7u || tall) {
    let topY = insoleY(zh + 1.2, H, plat) - 0.15; let h = sat(p.y / topY);
    let flat = kind == 13u || kind == 14u; let block = kind == 2u || kind == 7u || kind == 9u || kind == 11u || flat || kind == 15u || kind == 16u;
    let rt = select(0.42, select(select(select(1.55, 1.75, kind == 9u), 2.30, flat), 1.80, kind == 15u), block) * S.w;
    // 細いヒールは下半分をほぼ同じ太さに保ち、上で踵の幅へ広がる。後ろの線は踵からまっすぐ下ろす
    let r0 = mix(rt, 2.45, select(0.20 * h + 0.80 * pow(h, 3.6), 0.45 * h + 0.55 * h * h, block));
    let rx = r0; let rz = r0 * select(1.0, 0.92, block);
    let zb = zh - 2.5 + select(0.40, 0.95, kind == 15u) * (1.0 - h);   // ウエスタンは後ろを斜めに削ぐ
    let cz = zb + rz;
    let q = vec2f(p.x / rx, (p.z - cz) / rz);
    var ql = length(q);
    if (block) { let e = mix(3.2, 2.05, ramp(0.2, 1.0, h)); ql = pow(pow(abs(q.x), e) + pow(abs(q.y), e), 1.0 / e); }   // 上ほど丸く、踵の輪郭に合わせる
    // 前面(ふまず側)は平らに落とす
    var hd = (ql - 1.0) * min(rx, rz) * 0.82;
    hd = smax(hd, p.z - (cz + rz * 0.62 + 1.1 * pow(h, 5.0)), 0.25);
    hd = smax(hd, max(p.y - topY - 0.6 * sat((p.z - zh) * 0.0), -p.y) * 0.95, 0.05);
    hd = smax(hd, p.y - (I - 0.16), 0.05);
    // 上端は踵の輪郭からはみ出さない
    hd = smax(hd, out - 0.10 - select(1.2 * ramp(0.95, 0.4, h), 1.0 - h, block), 0.25);
    r = uni(r, hd, 3.0);
  }
  // --- 甲革 ---
  let K = topline(kind, p, I, zh, H) * tilt;
  if (!sandal) {
    var keep = K;
    if (kind == 4u || (kind == 8u)) {
      // オープントゥ: 先端に楕円の開口
      let q = vec3f((p.x - 1.2) / 2.6, (p.y - I - 1.1) / 1.35, (p.z - 26.4) / 5.0);
      keep = smax(keep, (1.0 - length(q)) * 1.2, 0.25);
    }
    if (kind == 6u) { keep = smax(keep, -max(abs(p.x - 0.5) - 1.05 - 0.03 * (17.0 - p.z), max(8.0 - p.z, p.z - 16.9)), 0.2); }
    r.k = keep;
    cut = keep;
    if (kind == 6u) {
      // 舌革と靴ひも
      let tg = smax(abs(hull - 0.20) - 0.10, smax(smax(abs(p.x - 0.5) - 1.7, p.y - I - 8.4, 0.9), max(9.0 - p.z, p.z - 17.0), 0.1), 0.1);
      r = uni(r, tg, 1.0);
      let u = (p.z - 11.6) / 0.98; let n = clamp(round(u), 0.0, 5.0); let dz = (u - n) * 0.98;
      let lx = p.x - 0.5; let sl0 = select(1.0, -1.0, (i32(n) & 1) == 0);
      let l1 = length(vec2f((dz + 0.16 * lx * sl0) * 0.98, last - 0.40)) - 0.13; let l2 = length(vec2f((dz - 0.16 * lx * sl0) * 0.98, last - 0.30)) - 0.13;
      let lace = max(min(l1, l2), abs(lx) - 1.75);
      r = uni(r, max(lace, 11.0 - p.z) * 0.85, 5.0);
    }
    if (kind == 14u) { r = uni(r, max(laceD(p, last, L.y + 99.0), I + 2.4 - p.y), 5.0); }
    if (kind == 5u) {
      let bc = vec3f(0.35, 0.0, 18.55); let q = vec3f(p.x - bc.x, last - 0.28, p.z - bc.z);
      let lobe = length(vec3f((abs(q.x) - 0.62) / 0.62, q.y / 0.15, q.z / (0.17 + 0.32 * sat(abs(q.x) / 1.2)))) - 1.0;
      r = uni(r, smin(lobe * 0.14, length(q) - 0.17, 0.08), 5.0);
    }
  }
  // --- ストラップ ---
  if (sandal || (U.z > 0.55 && (kind == 1u || kind == 2u || kind == 4u || kind == 8u || kind == 5u))) {
    let l = legLocal(P, p); let sw = mix(0.22, 0.62, U.z);
    if (kind != 10u) {
      // 足首と、踵を支える後ろの縦帯
      let ys = 9.3 - 0.10 * (l.z - 5.0);
      strap = min(strap, abs(l.y - ys) - sw * 0.7);
      let side = abs(p.x) - 0.75 - 0.10 * l.y;
      if (sandal) { strap = min(strap, smax(side, max(l.y - ys, p.z - zh - 1.6), 0.1)); }
      // 甲革のある靴では、縦帯の下の角を残さず、履き口へ丸くつなぐ
      else { strap = smin(strap, max(smax(side, p.z - zh - 1.6, 1.6), l.y - ys), 0.5); cut = smin(cut, strap, 1.2); }
      // 尾錠
      r = uni(r, max(abs(max(abs(l.y - ys) - sw * 0.7 - 0.10, abs(l.z - 6.2) - 0.42)) - 0.06, max(abs(hull - 0.26) - 0.07, l.x)), 6.0);
    }
    if (kind == 10u) {
      // 鼻緒と甲の交差帯
      let c = abs(p.x - 1.35) * 0.55; let v = p.z - 20.6 + c * 1.9 + 0.12 * c * c;
      // 斜めの帯なので、傾きで割って距離に直す(過大な距離は光線が帯を飛び越える原因になる)
      strap = min(strap, max((abs(v) - sw * 0.75) / length(vec2f(1.0, 0.55 * (1.9 + 0.24 * c))), 9.8 - p.z));
      strap = min(strap, max(abs(p.z - 11.0 - 0.45 * (p.y - I - 4.5)) - sw * 0.8, p.y - I - 7.5));
      r = uni(r, max(length(vec2f(p.x - 1.42, p.z - 20.4)) - 0.13, max(p.y - I - 2.2, I - 0.1 - p.y)), 4.0);
    } else if (sandal) {
      // 甲の高い所ほど前へ寄せ、後ろの縁が上で尖らないようにする
      let band = abs(p.z - 17.5 + 0.10 * p.x + 0.035 * p.x * p.x - 0.42 * (p.y - I - 1.4)) - mix(0.35, 1.05, U.z);
      // 高いヒールでは、すねも同じ前後位置に来る。趾の上の帯だけを残す
      strap = min(strap, select(band, max(band, p.y - I - mix(7.5, 4.6, ramp(9.0, 10.2, H))), H > 9.05));
    }
  }
  // --- 甲革と帯: 木型に沿う一定厚の薄板を、切り取り線(cut)で断つ ---
  r.solid = r.d; let tag = r.reg + select(0.0, 8.0, sandal);   // 甲革のある靴の帯は甲革の続きとみなし、内張りを途切れさせない
  r.cut = max(min(cut, strap), I - 0.12 - p.y);
  r = uni(r, shoeSheet(r.last, r.cut, kind == 6u), select(0.0, 4.0, sandal));
  // 中敷: 底の上面で足側に見える面
  if (r.reg == 2.0 && p.y > I - 0.12 && kind != 6u && (sandal || r.last < 0.08)) { r.reg = 1.0; }
  // 内張り
  if (r.reg == 0.0 && last < 0.10) { r.reg = 1.0; }
  r.d *= min(U.x, 1.0) * 0.95; r.k = tag;
  return r;
}
