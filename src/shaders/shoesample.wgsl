const SNX = 112u; const SNY = 256u; const SNZ = 288u; const SVOX = 0.1;
const SHOE0 = vec3f(-5.6, -0.15, -1.2); const SEXT = vec3f(11.2, 25.6, 28.8);
// p.w = 屈曲角, a = (装着率, 状態(1 = 甲革, 2 = 帯だけの靴), 尺度, 前底高), o = (履き口の広がり, 足首の帯の開き角, ヒール差, 前底厚)
// 長いブーツ: lq, lp = すねについて動く革を靴の座標へ戻す変換(lp.w = 足裏の高さ), b = (すねについて動く度合い, 履き口の高さ, 足首側の革を断つ中底からの高さ, 下ろした筒のたるみ)
struct ShoePose { q: vec4f, p: vec4f, a: vec4f, o: vec4f, lq: vec4f, lp: vec4f, b: vec4f }

// 着脱中の靴の変形の逆写像。履き口を広げ、尾錠を外した足首の帯を、後ろの縦帯を軸に左右へ開く
fn closeShoe(o: vec4f, q: vec3f, upper: bool) -> vec3f {
  // h = 中底からの高さ, hb = 踵の座面からの高さ(帯はこの高さで一様に動かし、帯の形を崩さない)
  let h = q.y - insoleY(q.z, o.z, o.w); let hb = q.y - o.z - o.w; let zh = heelZ(o.z); var r = q;
  if (o.y > 0.0) {
    // 踵の後ろの縦帯は、足に押されて後ろへしなる。甲革のある靴では、革より上に出た部分だけがしなる
    let lean = max(hb - select(0.8, 3.0, upper), 0.0);
    r.z += o.y * select(0.42 * lean, 0.60 * lean * lean / (lean + 1.0), upper) * ramp(zh + 11.0, zh + 8.0, q.z);
    // 縦帯(中央)は動かさず、その両脇を軸に左右の半分を外へ開く。帯の面は前下がり
    // 軸は帯の内側の面に置く。離れた所で回すと付け根が裂ける。高いヒールほど帯の面が立つので、軸も高さに沿って傾ける
    let hr = hb - ringH(o.z); let up = 1.1 * ramp(9.0, 12.0, o.z); let tilt = atan(0.045 * o.z + HINGEK * ramp(9.3, 12.0, o.z));
    let ax = vec2f(cos(tilt), sin(tilt)); let e = vec2f(hr - up, r.z - zh - 0.65 - (0.42 - 0.0133 * o.z) * o.z + 2.77 * ramp(10.7, 12.0, o.z));
    let along = dot(e, ax); let v = vec2f(abs(q.x) - HINGEX, dot(e, vec2f(-ax.y, ax.x)));
    let lv = length(v); var top = hr + 0.7 + (0.15 + 0.12 * ramp(9.0, 12.0, o.z)) * lv;
    // 甲革のある靴では、踵の履き口より上だけを開く。縁の革を帯と一緒に持っていかない
    if (upper) { top = min(top, hb - min(5.5, ringH(o.z) - 0.45) + 0.15 * max(lv - 1.5, 0.0)); }
    if (v.x < 0.0 && v.y < HINGEW) { openGap = max(min(-v.x, HINGEW - v.y), -top * 0.9); }   // 縦帯は動かないので、その外か、帯の高さへ出るまで進んでよい
    else {
      openGap = abs(top) * 0.9;
      if (top > 0.0) {
        let s = select(-1.0, 1.0, q.x > 0.0); let c = cos(o.y); let n = sin(o.y);
        let w = vec2f(v.x * c - v.y * n, v.x * n + v.y * c);
        openGap = min(openGap, length(vec2f(max(v.x, 0.0), max(v.y - HINGEW, 0.0))));   // 縦帯までの距離
        // 開いた帯の間には何もないので、範囲の外の座標を返す
        if (v.x < 0.0) { return vec3f(0.0, 40.0, 0.0); }
        if (w.y > -0.7) {   // 帯の厚みのぶん、軸より後ろまで含める
          openGap = min(openGap, abs(w.x + HINGEX));
          if (w.x < -HINGEX) { return vec3f(0.0, 40.0, 0.0); }
          let g = along * ax + w.y * vec2f(-ax.y, ax.x) - e;
          r = vec3f((w.x + HINGEX) * s, q.y + g.x, r.z + g.y);
        } else { openGap = min(openGap, min(-0.7 - w.y, v.x)); }
      }
    }
  }
  // o.x の符号: 正 = 浅い靴(両脇が広がる), 負 = 足首を包む靴(踵の丸みは保ち、その上のくびれが開く)
  let shaft = o.x < 0.0; let k = 1.0 / (1.0 + abs(o.x) * select(ramp(0.5, 3.8, h), ramp(2.2, 7.0, h), shaft)); let zc = zh + select(4.5, 3.4 + 0.28 * o.z, shaft);
  return vec3f(r.x * k, r.y, zc + (r.z - zc) * k);
}
const BLB = 14.0;   // 長いブーツで、足首側の距離場と脚の側の筒を切り替える高さ(下腿の座標)
const HINGEX = 1.7; const HINGEW = 0.6; const HINGEK = 0.5;   // 開く軸の位置と、中央に残す部分の奥行き
// closeShoe が書く、変形の境目までの距離。光線が開いた帯を飛び越えないための歩幅の上限
var<private> openGap: f32 = 1e3;
// shoeLocal が書く、長いブーツの足首側の革を断つ線。筒を下ろした後だけ正の側が現れる
var<private> volCut: f32 = -1e3;
// 足首の帯の中心の高さ(踵の座面から)。踵が上がるほど足首は前へ倒れ、座面からは低くなる
fn ringH(H: f32) -> f32 { return 2.8 + 6.5 * sqrt(max(1.0 - sq(H / 13.4), 0.0)) - 0.149 * H; }

// 前足部の屈曲の逆写像。反った底の上では、曲げの中心が甲の中に来る。底に近い層だけを円弧で曲げ、
// それより上は足部と同じ向きに積み上げて、すねや甲の前で写像が折り返さないようにする
fn unbendSole(sv: vec2f, s0: f32, len: f32, a: f32, strap: bool) -> vec2f {
  let x = sv.x - s0; if (x <= 0.0 || abs(a) < 1e-3) { return sv; }
  if (a > 0.0) {
    let R = len / a; let vm = min(2.4, 0.55 * R); let r = R - vm; let xe = r * sin(a);
    var s = len + (x - xe) / cos(a); var y = R - r * cos(a) + (x - xe) * tan(a);
    if (x < xe) { let k = x / r; s = asin(k) * R; y = R - r * sqrt(1.0 - k * k); }
    if (sv.y > y) {
      // 甲に掛かる帯は、底ではなく足部に付いて動く。甲の高さではまだ曲がっていないので、曲げる前の位置へ戻す
      let w = select(0.0, ramp(vm, vm + 2.5, sv.y) * ramp(5.5, 2.5, x), strap);
      return mix(vec2f(s0 + s, vm + sv.y - y), sv, w);
    }
  }
  return unbend(sv, s0, len, a);
}
// 下ろした筒の縁を測る高さ。縁は中底の坂に沿って前ほど低く、抜ける足のすねに当たらない
fn mouthH(q: vec3f, H: f32, plat: f32) -> f32 { let s = insoleY(q.z, H, plat); return q.y - s - 0.15 * max(H + plat - s, 0.0); }
// 足ローカル → 靴ローカル。前足部の屈曲を元へ戻し、サイズの倍率を外す
fn shoeLocal(S: ShoePose, p: vec3f) -> vec3f {
  var q = qrot(qinv(S.q), p - S.p.xyz);
  let zy = unbendSole(vec2f(q.z, q.y - S.a.w), 14.6, 3.4, S.p.w, S.a.y > 1.5);
  var r = vec3f(q.x, zy.y + S.a.w, zy.x) / S.a.z; volCut = -1e3;
  if (S.b.z > 0.0) {
    // 足首を境に、革の付き従う相手を足からすねへなめらかに替える。足首を曲げても筒が脚から離れない
    let u = (qrot(S.lq, p) + S.lp.xyz) / S.a.z; r = mix(r, u, S.b.x * ramp(5.5, 12.0, u.y - S.lp.w));
    let h = mouthH(r, S.o.z, S.o.w); if (S.o.w > 0.0) { volCut = (h - S.b.z) * 0.9; }
    if (S.b.w > 0.0) {
      // 下ろした筒は、足首のまわりでたるむ
      let a = atan2(r.z - 5.5, r.x); let k = S.b.w * ramp(S.b.z - 7.5, S.b.z - 5.0, h) * ramp(S.b.z - 0.2, S.b.z - 1.6, h) * (0.5 + 0.5 * sin(r.y * 3.1 + 1.1 * sin(a * 2.0 + 0.6) + 0.5 * sin(a * 3.0)));
      r = vec3f(r.x * (1.0 - 0.13 * k), r.y, 5.5 + (r.z - 5.5) * (1.0 - 0.10 * k));
    }
  }
  if (SHOE_OPEN && abs(S.o.x) + S.o.y > 0.001) { return closeShoe(S.o, r, S.a.y < 1.5); }
  return r;
}
fn shoeUV(f: u32, q: vec3f) -> vec3f {
  let u = (q - SHOE0) / SEXT; let h = 0.5 / f32(SNX);
  return vec3f((clamp(u.x, h, 1.0 - h) + f32(f)) * 0.5, u.y, u.z);
}
fn shoeIn(q: vec3f) -> bool { let u = (q - SHOE0) / SEXT; return all(u > vec3f(0.003)) && all(u < vec3f(0.997)); }
// 薄板(甲革・帯)の距離。縁はわずかに玉縁状に厚い
fn shoeSheet(last: f32, cut: f32, thick: bool) -> f32 {
  let tk = select(0.075, 0.16, thick) + 0.025 * exp(-sq(cut / 0.10));
  return smax(abs(last - 0.10 - tk * 0.5) - tk, cut, 0.06);
}
