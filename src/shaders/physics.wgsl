// 26骨+脛骨の剛体を XPBD で解く。足ごとに1起動で、細かいサブステップを直列に進める。
// 姿勢は直接書き換えず、筋腱アクチュエーターと脛骨の仮想駆動力で目標へ近づける。
const NB = 27u;
const NJ = 40u;
const NC = 13u;
const NK = 12u;
const DEG = 0.01745329;

struct Body { p: vec4f, q: vec4f, v: vec4f, w: vec4f }   // p.w = 逆質量
struct Goal { piv: f32, 
  leg: vec3f, lift: f32,      // 脛骨の並進目標
  pitch: f32, roll: f32,      // 下腿の傾き
  ankle: f32, inv: f32,       // 底屈+, 内反+
  load: f32, spread: f32,
  mtp: array<f32, 5>, pip: array<f32, 5>,
}
@bind var<uniform> mo: Motion;
@bind var<uniform> shape: Shape;
@bind var<uniform> look: Look;
@bind var<storage, read> tab: array<f32>;
@bind var<storage, read> disp: array<vec4f>;
@bind var<storage, read> skel: array<vec4f>;
@bind var<storage, read_write> bodies: array<Body, 66>;   // 骨 27×2、目標のつなぎ 6×2
@bind var<storage, read> shoeP: array<ShoePose, 2>;
@bind var<storage, read_write> pose: array<FootPose, 2>;
@bind var<storage, read_write> diag: array<vec4f>;

var<workgroup> B: array<Body, 27>;
var<private> hipBack: f32;   // 着脱で骨盤が後ろへ移った距離
var<private> GS: array<Body, 6>;
const GAIT_T = 1.25;     // 歩行の1周期(秒)。physics.ts の GAIT と同じ値
const STRIDE = 80.0;     // 1周期で進む距離(cm)
const WALKV = 1.2e-5;     // 歩行中の脛骨の上下の柔らかさ。足底は軌道どおりに床へ着くので、荷重で沈む分だけを許す
const STANCE = 0.62;     // 足が床に着いている割合

fn ease(x: f32) -> f32 { let t = sat(x); return t * t * t * (t * (6.0 * t - 15.0) + 10.0); }
fn wave(x: f32) -> f32 { return 0.5 - 0.5 * cos(x * TAU); }

// 区間 [a, b] で 0 → 1 へ、始まりと終わりの速さと加速度が 0 になるように進む
fn seg(t: f32, a: f32, b: f32) -> f32 { return ease((t - a) / (b - a)); }
// --- 歩行の足底の転がり。ベクトルは (高さ, 前後) ---
fn rot2(r: vec2f, a: f32) -> vec2f { let c = cos(a); let s = sin(a); return vec2f(r.x * c - r.y * s, r.x * s + r.y * c); }
// 足底の傾き(踵が上がる向きが正)。踵でやわらかく着き、平らに載せ、踵を高く上げて送り出す
fn walkTilt(ph: f32) -> f32 {
  let x = fract(ph); return (-13.0 * (1.0 - seg(x, 0.0, 0.17)) + 62.0 * seg(x, 0.30, 0.665) - 75.0 * seg(x, 0.62, 0.94)) * DEG;
}
// 転がる円の中心。靴では、前底と、ヒールの先端の小さな丸みが床に触れる。中心の高さが半径になる
fn walkBall(flat: f32) -> vec2f { return vec2f(1.2, 16.6); }
fn walkHeel(flat: f32) -> vec2f { return mix(vec2f(2.6, 2.8), vec2f(0.5, 16.2 - 13.4 * cos(flat)), sat(flat * 8.0)); }
// 平らに載せた時の足関節。ヒールの高さに応じて母趾球を支点に立つ
fn walkFlat(flat: f32) -> vec2f { let b = vec2f(1.0, 16.4); return b + rot2(vec2f(6.6, 5.6) - b, flat); }
fn walkRoll(tilt: f32, flat: f32, base: vec2f) -> vec2f {
  let C = select(walkBall(flat), walkHeel(flat), tilt < 0.0); return C + rot2(base - C, tilt) + vec2f(0.0, C.x * tilt);
}
// 趾先が床をこすらないために必要な、母趾球の高さ
fn toeClear(tilt: f32, m: f32) -> f32 { return 5.4 * sin(clamp(tilt - m, 0.0, 1.5)); }

// モデル立ち。r = 0 は体重をのせてまっすぐ伸ばす脚、1 はひざをゆるめて踵を浮かせ、もう一方へ寄せる脚。
// すねが内外へ傾く分は足部で打ち消し、足底を床と平行に保つ
// 高いヒールでは趾がすでに反っているので、踵をさらに上げる量を控える
fn modelPose(f: u32, g0: Goal, r: f32, w: f32) -> Goal {
  let high = sat(mo.shoe[f].x / 9.0) * step(0.5, mo.shoe[f].w) * sat(mo.shoe[f].z);
  var g = g0; let tilt = mix(0.50, 0.06, high) * r * w;
  g.pitch = mix(-0.015, 0.25, r) * w; g.ankle = tilt - g.pitch; g.roll = mix(0.018, -0.055, r) * w; g.inv = g.roll;
  g.leg = vec3f(mix(0.5, 1.7, r), 0.0, mix(-1.0, 4.2, r)) * w; g.load = mix(1.0, mix(1.5, 0.3, r), w);
  // 入れ替わる途中は左右のすねが並ぶので、少し開いてふくらはぎどうしをよける
  let mid = 4.0 * r * (1.0 - r) * w; g.leg.x -= 1.0 * mid; g.roll += 0.02 * mid; g.inv = g.roll;
  for (var i = 0; i < 5; i++) { g.pip[i] = -0.05 * r * w; }
  return g;
}

// 動作ごとの目標。時刻は CPU が速さを掛けて積み上げた位相(秒)で、動作を選んだ時に 0 から始まる
fn goalFor(f: u32) -> Goal {
  var g: Goal;
  let t = mo.time; let a = mo.amount; let mode = u32(mo.mode);
  let s0 = f32(f); let mir = select(1.0, -1.0, f == 1u);   // 左足は鏡像なので、世界の左右を足の内外へ直す
  g.load = 1.0; g.piv = 1.0;
  if (mode == 0u) { g = modelPose(f, g, s0, a); }   // 大きさには、着脱の時に揃えて立つための度合いが入る
  else if (mode == 1u) { g.ankle = 58.0 * DEG * a; g.inv = 0.05 * a; }
  else if (mode == 2u) {
    // 重心を前へ移してから上がり、上で保ち、上がる時よりゆっくり降ろす。左右はわずかにずれる
    let c = fract((t - 0.05 * s0) / 4.6) * 4.6; let up = seg(c, 0.35, 1.55) - seg(c, 2.25, 4.0);
    let lean = seg(c, 0.0, 0.6) - seg(c, 3.2, 4.4);
    g.ankle = 50.0 * DEG * a * up * (1.0 - 0.03 * s0); g.pitch = 0.045 * a * lean; g.inv = 0.07 * a * up;
    for (var i = 0; i < 5; i++) { g.pip[i] = -0.10 * a * up; }
  }
  else if (mode == 3u) {
    // 片足を浮かせて足首を回す。趾は力を抜き、底屈に少し遅れて付いてくる
    if (f == 0u) {
      let on = seg(t, 0.0, 1.2); let p = (t - 0.6) * 0.27 * TAU;
      g.lift = 6.5 * on; g.load = 1.0 - seg(t, 0.0, 0.5); g.piv = 1.0 - on; g.leg.z = 5.0 * on; g.pitch = -0.20 * on;
      g.ankle = on * (0.34 + 0.40 * a * cos(p)); g.inv = on * 0.30 * a * sin(p);
      for (var i = 0; i < 5; i++) { let q = cos(p - 0.5 - 0.05 * f32(i)); g.mtp[i] = on * (0.06 - 0.13 * a * q); g.pip[i] = -on * 0.06 * (1.0 + a * q); }
    } else { g.load = 1.0 + 0.5 * seg(t, 0.0, 0.6); g.leg.x = 0.5 * seg(t, 0.0, 0.8); }
  } else if (mode == 4u) {
    // 5本がほぼ揃って床をつかみ、ほどけてから軽く反って戻る。小趾側がわずかに先に動く
    for (var i = 0; i < 5; i++) {
      let c = fract((t - 0.045 * f32(4 - i) - 0.06 * s0) / 4.2 + 0.02) * 4.2;
      let w = seg(c, 0.3, 1.25) - seg(c, 1.75, 2.65); let r = seg(c, 2.35, 3.0) - seg(c, 3.2, 4.0);
      let k = select(1.0, 0.72, i == 0);
      g.mtp[i] = (0.24 * w + 0.20 * r) * a; g.pip[i] = (-1.0 * k * w + 0.05 * r) * a;
    }
  } else if (mode == 5u) {
    // 母趾と小趾から開き、少し保って、力を抜いて戻す
    let c = fract((t - 0.05 * s0) / 4.0) * 4.0; g.spread = (seg(c, 0.2, 1.2) - seg(c, 2.0, 3.4)) * a;
    for (var i = 0; i < 5; i++) { g.mtp[i] = 0.13 * g.spread; g.pip[i] = 0.06 * g.spread; }
  }
  else if (mode == 6u) {
    // 歩行。足底の傾きから、踵と母趾球が床を転がる時の足関節の位置を求める。足底が平らな間は傾きの速さが 0 なので、
    // 支点が踵から母趾球へ移っても速さは折れない。遊脚は、離地と接地の位置・速さ・加速度につないだ5次の曲線で運ぶ。
    // 接地の瞬間の足は、高さも前後も床と同じ速さになっている
    let ph = fract(t / GAIT_T + 0.5 * s0 + 0.28); let w = mo.gait; let k = (0.45 + 0.55 * a) * w; let L = STRIDE * k;
    let sh = mo.shoe[f]; let H = select(0.0, sh.x, sh.w > 0.5) * sh.z; let tall = sat(H / 12.0);
    let kt = k * mix(1.0, 0.52, tall); let flat = asin(sat(H / 13.4));
    let base = walkFlat(flat);
    let tilt = walkTilt(ph) * kt; var at: vec2f;
    if (ph < STANCE) { at = walkRoll(tilt, flat, base) + vec2f(0.0, L * (0.30 - ph)); }
    else {
      let d = 0.004; let sw = 1.0 - STANCE; let u = (ph - STANCE) / sw;
      let t0 = walkTilt(STANCE - d) * kt; let t1 = walkTilt(STANCE) * kt; let t2 = walkTilt(STANCE + d) * kt;
      let v = (t2 - t0) / (2.0 * d) * sw; let acc = (t2 - 2.0 * t1 + t0) / (d * d) * sw * sw;
      // 転がる円の中心から見た足関節。傾きで1回・2回微分すると、離地の速さと加速度になる
      let C = walkBall(flat); let r = rot2(base - C, t1);
      let p0 = walkRoll(t1, flat, base) + vec2f(0.0, L * (0.30 - STANCE));
      let v0 = vec2f(-r.y, r.x + C.x) * v + vec2f(0.0, -L * sw); let a0 = vec2f(-r.y, r.x + C.x) * acc - r * v * v;
      let p1 = walkRoll(walkTilt(0.0) * kt, flat, base) + vec2f(0.0, L * 0.30); let v1 = vec2f(0.0, -L * sw);
      let u2 = u * u; let u3 = u2 * u; let u4 = u3 * u; let u5 = u4 * u;
      // 足は床の近くを通って前へ出る。後半は早めに下ろし、踵を床すれすれに滑り込ませる。高いままだと宙を漂って見える
      let e = 4.0 * u * (1.0 - u); let up = sqrt(w);   // 歩き始めと止まり際の小さな一歩でも、足先が床をこすらない高さを残す
      at = p0 * (1.0 - 10.0 * u3 + 15.0 * u4 - 6.0 * u5) + v0 * (u - 6.0 * u3 + 8.0 * u4 - 3.0 * u5) + a0 * (0.5 * u2 - 1.5 * u3 + 1.5 * u4 - 0.5 * u5)
        + v1 * (-4.0 * u3 + 7.0 * u4 - 3.0 * u5) + p1 * (10.0 * u3 - 15.0 * u4 + 6.0 * u5) + vec2f((2.2 + 2.2 * tall) * up * e * e * e * (1.0 - 0.62 * (1.0 - 0.6 * tall) * seg(u, 0.38, 0.80)) + 1.7 * up * (seg(ph, 0.625, 0.715) - seg(ph, 0.74, 0.92)), 0.0);
    }
    // 立っている時の足関節からのずれとして渡す
    g.piv = 0.0; g.lift = at.x - base.x; g.leg.z = at.y - base.y;
    let c1 = ph * TAU;
    let shin = (10.5 - 19.12 * cos(c1) - 13.59 * sin(c1) - 7.44 * cos(2.0 * c1) + 6.02 * sin(2.0 * c1) + 1.22 * cos(3.0 * c1) + 1.83 * sin(3.0 * c1)) * 0.95 * DEG * k;
    g.pitch = shin; g.ankle = tilt - shin;
    // 趾は離地まで床に残り、力を抜いて戻る
    let re = seg(ph, 0.64, 0.84); let m = 0.98 * max(tilt, 0.0) * (1.0 - re) + 9.0 * DEG * k * re * (1.0 - seg(ph, 0.84, 1.0));
    for (var i = 0; i < 5; i++) { g.mtp[i] = m; g.pip[i] = -0.07 * k * seg(ph, 0.5, 0.68) * (1.0 - seg(ph, 0.72, 0.95)); }
    // 一本の線の上へ足を運ぶ。遊脚は相手の足首をよけて外を回り、ひざは寄せたまま。すねが内外へ傾く分は足部で打ち消し、足底を床と平行に保つ
    let out = mix(mo.grabF.w, mix(2.5, 5.5, seg(ph, 0.62, 0.81) - seg(ph, 0.80, 0.99)), w);
    g.leg.x = mo.grabF.w - out;
    // 骨盤は、体重を受ける脚の上へ左右に移る。両脚を同じ向きへ傾けるので、足どうしの間隔は変わらない
    g.roll = mix(0.0, clamp((4.5 - out) / 36.0, -0.06, 0.06) + 0.024 * cos(c1 - 0.30 * TAU), w);
    g.inv = g.roll + 3.5 * DEG * k * (seg(ph, 0.60, 0.74) - seg(ph, 0.98 - 0.16, 1.0));
    let on = seg(ph, 0.0, 0.16) - seg(ph, 0.44, 0.62); g.load = mix(1.0, 0.9 * on, ramp(0.0, 0.04, w));   // 小さな一歩でも、浮いている足には体重をかけない
    g.lift -= 0.22 * on * w;   // 体重で足底がわずかに沈み、床に落ち着く
  } else if (mode == 7u) {
    // 重心の移動: モデル立ちの支える脚を、左右で静かに入れ替える。片方のひざがゆるみ切る前に、もう一方が伸び始める
    let c = fract(t / 7.0) * 7.0; let m = seg(c, 0.9, 3.1) - seg(c, 4.4, 6.6);
    g = modelPose(f, g, select(m, 1.0 - m, f == 1u), (0.45 + 0.55 * a) * mo.step.z);
  } else if (mode == 8u) {
    // バレエのタンデュ: 踵から母趾球へ床を押して前へ滑らせ、甲と趾を伸ばし、同じ道を戻る。左右交互
    let c = fract(t / 13.0 + 0.5 * s0) * 13.0;
    let demi = seg(c, 0.3, 1.7) - seg(c, 4.9, 6.4); let ext = seg(c, 1.1, 2.7) - seg(c, 3.9, 5.5);
    g.pitch = -0.34 * ext * a; let tilt = (0.62 * demi + 0.22 * ext) * a; g.ankle = tilt - g.pitch;
    let m = mix(tilt * 0.95, -0.26 * a, seg(ext, 0.35, 1.0)); g.leg.z = 8.5 * ext * a; g.leg.x = 0.8 * ext * a; g.inv = -0.05 * ext * a;
    g.lift = toeClear(tilt, m) * 0.97 + 0.5 * ext * a; g.load = 1.0 - seg(c, 0.5, 1.5) + seg(c, 5.3, 6.4);
    for (var i = 0; i < 5; i++) { g.mtp[i] = m - tilt * 0.92; g.pip[i] = -0.10 * ext * a; }
  } else if (mode >= 11u) {
    // 座る・正座・体育座り。母趾球を中心に足底を傾けた時の足首の位置を、立っている時からのずれとして渡す
    let A = mo.seatA[f]; let C = mo.seatB[f]; let sh = mo.shoe[f]; let flat = select(0.0, asin(sat(sh.x / 13.4)), sh.w > 0.5) * sh.z;
    let b = walkBall(flat); let base = walkFlat(flat); let at = b + rot2(base - b, A.z) + A.yx;
    g.piv = 0.0; g.lift = at.x - base.x; g.leg = vec3f(C.z, 0.0, at.y - base.y); g.pitch = A.w; g.ankle = A.z - A.w; g.roll = C.w; g.inv = C.w; g.load = C.y;
    for (var i = 0; i < 5; i++) { g.mtp[i] = C.x; }
  } else if (mode == 9u) {   // 10 は両足をそろえて立つ
    g.ankle = mo.man.x + mo.man.w * 0.95; g.spread = mo.man.z; g.leg.x = mo.man2.x * 1.5 * mir;
    g.load = 1.0 + 0.7 * mo.man2.x * mir;
    for (var i = 0; i < 5; i++) { g.mtp[i] = max(-mo.man.y, 0.0) * 0.6 - max(mo.man.y, 0.0) * 0.15; g.pip[i] = -max(mo.man.y, 0.0); }
  }
  return g;
}

// 目標が不連続に変わったら(動作の切り替えなど)、その差を覚えて時間とともに減らし、姿勢を途切れさせない。
// bodies の末尾に、足ごとに6つ: p = 直前の目標, q = その変化, v = 残っている差, w = 差の速さ
const RECOIL = 600.0;
const SWITCH_HL = 0.17;   // 差が半分になる時間(秒)
fn packGoal(g: Goal) -> array<vec4f, 6> {
  return array<vec4f, 6>(vec4f(g.leg, g.lift), vec4f(g.pitch, g.roll, g.ankle, g.inv), vec4f(g.load, g.spread, g.piv, 0.0),
    vec4f(g.mtp[0], g.mtp[1], g.mtp[2], g.mtp[3]), vec4f(g.mtp[4], g.pip[0], g.pip[1], g.pip[2]), vec4f(g.pip[3], g.pip[4], mo.seatC.w, 0.0));
}
fn unpackGoal(v: array<vec4f, 6>) -> Goal {
  var g: Goal; g.leg = v[0].xyz; g.lift = v[0].w; g.pitch = v[1].x; g.roll = v[1].y; g.ankle = v[1].z; g.inv = v[1].w;
  g.load = max(v[2].x, 0.0); g.spread = v[2].y; g.piv = sat(v[2].z);
  g.mtp = array<f32, 5>(v[3].x, v[3].y, v[3].z, v[3].w, v[4].x); g.pip = array<f32, 5>(v[4].y, v[4].z, v[4].w, v[5].x, v[5].y);
  return g;
}
fn blendGoal(f: u32, raw: Goal, keep: bool) -> Goal {
  let r = packGoal(raw); var o = r; let y = 1.3862944 / mix(SWITCH_HL, 0.30, sat(mo.gait * 1.5)); let e = exp(-y * mo.dt); let old = mo.man2.y < 0.5;
  let turn = bodies[2u * NB + f * 6u + 5u].p.z != mo.seatC.w;   // 座る動作の出入りでは、小さな差も必ずつなぐ
  for (var i = 0u; i < 6u; i++) {
    var S = bodies[2u * NB + f * 6u + i]; let lim = select(vec4f(0.08), select(vec4f(0.6), vec4f(0.15), i == 2u), i == 0u || i == 2u);
    if (!old) { S = Body(r[i], vec4f(0.0), vec4f(0.0), vec4f(0.0)); }
    let jump = (abs(r[i] - S.p - S.q) > lim) | vec4<bool>(turn && old);
    var x = select(S.v, S.v + S.p - r[i], jump); var v = select(S.w, S.w + S.q / mo.dt, jump);
    let j = v + x * y; x = e * (x + j * mo.dt); v = e * (v - j * y * mo.dt);
    o[i] = r[i] + x;
    if (keep) { GS[i] = Body(r[i], select(r[i] - S.p, vec4f(0.0), jump), x, v); }
  }
  return unpackGoal(o);
}

// 靴を脱ぐ足の軌道。前足部を基準にした (踵の上がり, 趾先の下がり, 高さ, 前後) を、等間隔の通過点で表す。
// 通過点は、足と靴の重なりが最も小さくなる抜き方を総当たりで探して決めた。
// 踵を抜きながら斜面に沿って引き、趾が履き口まで来たら引き上げ、踵の革を越えて後ろへ降ろす
const NWAY = 11u;
const WKA = -4.0; const WKB = 0.0; const WKC = 0.0; const WKD = 0.5;
const WHIGH = array<vec4f, 11>(vec4f(0.0), vec4f(9.0, 0.0, 1.4, -1.2), vec4f(18.0, 10.0, 3.1, -2.6), vec4f(25.0, 26.0, 5.8, -4.1), vec4f(26.0, 20.0, 9.6, -5.2), vec4f(25.0, 16.0, 14.0, -7.4), vec4f(26.0, 15.0, 17.2, -11.8), vec4f(24.0, 14.0, 17.4, -19.0), vec4f(12.0, 8.0, 12.0, -26.5), vec4f(2.0, 2.0, 4.0, -31.5), vec4f(0.0, 0.0, 0.0, -33.0));
const WLOW = array<vec4f, 11>(vec4f(0.0), vec4f(12.0, 0.0, 0.5, -1.3), vec4f(22.0, 2.0, 1.6, -3.6), vec4f(26.0, 6.0, 2.8, -6.6), vec4f(27.0, 8.0, 4.2, -10.0), vec4f(27.0, 8.0, 5.8, -13.5), vec4f(26.0, 8.0, 6.6, -17.5), vec4f(20.0, 6.0, 6.4, -22.0), vec4f(10.0, 3.0, 4.4, -27.0), vec4f(2.0, 0.0, 1.5, -31.5), vec4f(0.0, 0.0, 0.0, -33.0));
const WFLAT = array<vec4f, 11>(vec4f(0.0), vec4f(6.0, 0.0, 0.5, -1.6), vec4f(6.0, 0.0, 1.2, -4.0), vec4f(3.0, 0.0, 2.1, -6.5), vec4f(2.0, 0.0, 2.8, -9.5), vec4f(4.0, 0.0, 3.0, -13.0), vec4f(6.0, 0.0, 3.4, -17.0), vec4f(6.0, 0.0, 3.6, -21.5), vec4f(4.0, 0.0, 3.0, -26.5), vec4f(1.0, 0.0, 1.2, -31.0), vec4f(0.0, 0.0, 0.0, -33.0));
const WBOOT = array<vec4f, 11>(vec4f(0.0), vec4f(9.0, 0.0, 1.2, -0.3), vec4f(18.0, 18.0, 2.8, -1.4), vec4f(30.0, 38.0, 5.2, -3.4), vec4f(39.0, 56.0, 9.0, -5.0), vec4f(38.0, 60.0, 13.6, -5.2), vec4f(20.0, 34.0, 18.4, -6.8), vec4f(15.0, 4.0, 21.6, -14.0), vec4f(8.0, 4.0, 16.0, -24.5), vec4f(2.0, 2.0, 5.0, -31.0), vec4f(0.0, 0.0, 0.0, -33.0));
// 12cm のヒール。はじめから足がほぼ立っているので、踵を上げずに趾を伏せて真上へ抜く
const WSTEEP = array<vec4f, 11>(vec4f(0.0), vec4f(4.0, 22.0, 0.9, -0.1), vec4f(7.0, 48.0, 2.8, -0.4), vec4f(9.0, 60.0, 5.8, -1.2), vec4f(10.0, 58.0, 9.6, -2.0), vec4f(10.0, 56.0, 13.8, -3.0), vec4f(6.0, 52.0, 17.6, -6.5), vec4f(-6.0, 42.0, 19.2, -12.5), vec4f(-4.0, 22.0, 16.5, -22.5), vec4f(0.0, 5.0, 6.0, -30.5), vec4f(0.0, 0.0, 0.0, -33.0));
// 4cm の低いブーティ。斜面が緩いぶん、足を大きく立てながら後ろへ寄せて抜く
const WBOOTLOW = array<vec4f, 11>(vec4f(0.0), vec4f(11.0, 8.0, 1.2, -1.2), vec4f(25.0, 14.0, 3.0, -3.3), vec4f(37.0, 20.0, 5.2, -5.9), vec4f(42.0, 40.0, 7.8, -8.4), vec4f(48.0, 45.0, 12.4, -9.0), vec4f(50.0, 42.0, 18.0, -10.6), vec4f(42.0, 15.0, 18.4, -16.5), vec4f(20.0, 8.0, 13.5, -25.0), vec4f(4.0, 2.0, 4.5, -31.0), vec4f(0.0, 0.0, 0.0, -33.0));
fn wayKey(f: u32, i0: i32) -> vec4f {
  let i = u32(clamp(i0, 0, i32(NWAY) - 1)); let B = look.shoeB[f];
  if (B.x == 10.0) { return WFLAT[i]; }
  let up = ramp(2.0, 6.0, f32(i)) * ramp(10.0, 7.0, f32(i));
  if (isBoot(B.x)) {
    var b = mix(WBOOT[i], WBOOTLOW[i], clamp((9.0 - B.y) / 5.0, 0.0, 1.4));
    // 長いブーツは後ろが開いているので、筒の前の面から離しながら後ろへ抜く
    if (look.shoeD[f].x > 1.0) { let m = ramp(1.0, 4.5, f32(i)) * ramp(9.5, 7.0, f32(i)); b += m * vec4f(WKB, WKC, WKD, WKA); }
    return b;
  }
  var k = mix(mix(WLOW[i], WHIGH[i], min(B.y / 9.0, 1.0)), WSTEEP[i], sat((B.y - 9.0) / 3.0));
  k.z += up * select(select(0.0, 3.8, B.x == 6.0), 3.0, shoeRing(B, look.shoeC[f].z));
  if (B.x == 6.0) { k.w -= 1.3 * up; k.y += 8.0 * up; }   // 舌革を避ける
  // 前足部は、中底の坂より下を通らない
  if (i < 6u) { k.z = max(k.z, insoleY(16.4 + k.w, B.y, 0.0) - insoleY(16.4, B.y, 0.0) + 0.25 * f32(min(i, 2u))); }
  return k;
}
fn doffWay(f: u32, u: f32) -> vec4f {
  let x = sat(u) * f32(NWAY - 1u); let i = i32(min(floor(x), f32(NWAY - 2u))); let t = x - f32(i);
  let a = wayKey(f, i - 1); let b = wayKey(f, i); let c = wayKey(f, i + 1); let d = wayKey(f, i + 2);
  let r = 0.5 * (2.0 * b + (c - a) * t + (2.0 * a - 5.0 * b + 4.0 * c - d) * t * t + (3.0 * b - a - 3.0 * c + d) * t * t * t);
  return r * vec4f(DEG, DEG, 1.0, 1.0);
}

// 着脱中の片足の目標。u = 道筋の進み, worn = 靴の傾斜に載っている度合い, tilt = 足底の傾き
struct Way { u: f32, worn: f32, tilt: f32, toe: f32, lift: f32, z: f32 }
fn carryOf(f: u32) -> f32 { return select(1.0 - mo.step.y, mo.step.y, f == 0u); }
fn wayOf(f: u32) -> Way {
  let sh = mo.shoe[f]; if (sh.w < 0.5) { return Way(0.0, 0.0, 0.0, 0.0, 0.0, 0.0); }
  // 長いブーツは、筒を足首まで下ろし終えるまで足を動かさない
  let u = select(1.0 - sh.z, max(0.9 - sh.z, 0.0) / 0.9, look.shoeD[f].x > 1.0); let W = doffWay(f, u);
  let worn = 1.0 - ease((u - 0.72) / 0.26);
  // 体重の載っていない後ろ足は、つま先で床に触れて踵を上げておく。載るにつれて踵を下ろす
  let up = 22.0 * DEG * mo.step.x * ramp(0.72, 0.95, u) * (1.0 - ease((carryOf(f) - 0.15) / 0.75));
  return Way(u, worn, asin(sat(sh.x / 13.4)) * worn + W.x + up, W.y, W.z, W.w);
}
// 両足の足首の位置と体重の配分から骨盤を置き、股関節・ひざ・足首がつながるすねの傾きを求める
const SHIN = 40.0; const THIGH = 39.5; const HIPZ = 6.0;   // finalize.wgsl と同じ値
fn stepAnkle(f: u32, a: vec2f) -> vec2f {
  let w = wayOf(f); let b = vec2f(1.0, 16.4); return b + rot2(a - b, w.tilt) + vec2f(w.lift + mo.shoe[f].y * step(0.5, mo.shoe[f].w) * w.worn, w.z);
}
// ここで配列を使うと、着脱していない時の趾の形まで変わる(コンパイラの最適化が本体の側で変わるため)。値は1つずつ持つ
fn stepPitch(f: u32, a: vec2f) -> f32 {
  let L = (SHIN + THIGH) * 0.992; let hz = HIPZ + hipBack; let p0 = stepAnkle(0u, a); let p1 = stepAnkle(1u, a);
  let h0 = p0.x + sqrt(max(L * L - sq(hz - p0.y), 400.0)); let h1 = p1.x + sqrt(max(L * L - sq(hz - p1.y), 400.0));
  let D = vec2f(smin(h0, h1, 3.0), hz) - select(p0, p1, f == 1u); let d = min(length(D), L);
  return clamp(atan2(D.y, D.x) + acos(clamp((SHIN * SHIN + d * d - THIGH * THIGH) / (2.0 * SHIN * d), -1.0, 1.0)), -0.6, 1.1);
}

// 1ステップの間は変わらない関節の目標と作用点。反復の前に一度だけ用意する
struct Joint { qt: vec4f, ra: vec3f, a: u32, rb: vec3f, b: u32, al: f32, ao: f32, ap: f32, act: f32 }
var<private> J: Joint;
var<workgroup> P0: array<vec3f, 27>;
var<workgroup> Q0: array<vec4f, 27>;
var<workgroup> PN: array<f32, 40>;      // 接触力
var<workgroup> TN: array<vec4f, 40>;    // 腱の張力(種類別), w = 関節の角度誤差
var<workgroup> MP: array<f32, 40>;      // 接触のめり込み

fn applyRot(i: u32, dw: vec3f) {
  let q = B[i].q;
  B[i].q = normalize(q + 0.5 * vec4f(dw * q.w + cross(dw, q.xyz), -dot(dw, q.xyz)));
}
fn solvePoint(a: u32, b: u32, ra: vec3f, rb: vec3f, d: vec3f, alpha: f32, lim: f32) -> f32 {
  // d = 直したいずれ (b 側 - a 側)
  let c = length(d); if (c < 1e-7) { return 0.0; }
  let n = d / c;
  let ca = cross(ra, n); let cb = cross(rb, n);
  let w = B[a].p.w + B[a].w.w * dot(ca, ca) + B[b].p.w + B[b].w.w * dot(cb, cb);
  let l = min(c / (w + alpha), lim);
  B[a].p += vec4f(n * l * B[a].p.w, 0.0); applyRot(a, ca * l * B[a].w.w);
  B[b].p -= vec4f(n * l * B[b].p.w, 0.0); applyRot(b, -cb * l * B[b].w.w);
  return l;
}

// 40並列。1つの起動が骨・関節・腱・接触をそれぞれ1つ受け持ち、同じ骨に触れない組(色)ごとに順に解く
@compute @workgroup_size(40)
fn main(@builtin(workgroup_id) wid: vec3u, @builtin(local_invocation_index) k: u32) {
  let f = wid.x;
  let nj = u32(skel[0].y); let nc = u32(skel[0].z); let nk = u32(skel[0].w);
  let bo = 4u; let jo = bo + NB; let co = jo + NJ * 2u; let ko = co + NC * 2u;
  let ankleC = skel[1].xyz;
  let fit = mo.man2.z > 0.5; var g = goalFor(f); g.leg.z += mo.plant[f]; g.lift += mo.plant[f + 2u]; if (!fit) { g = blendGoal(f, g, k == 0u); }
  let sh = mo.shoe[f];
  // 靴を履いている間は、中底の傾斜に合わせて足関節の目標を底屈側へずらす
  let heelA = select(0.0, asin(sat(sh.x / 13.4)), sh.w > 0.5 && sh.z > 0.001);
  // 歩行の足関節は、靴の傾斜を足すだけで床と合う
  g.ankle = mix(max(g.ankle, g.ankle * 0.45 + heelA * step(0.5, sh.w)), g.ankle + heelA, max(mo.gait, mo.seatC.w));
  if (sh.w > 0.5 && sh.z > 0.9) {
    // 趾は底より下へは曲げられず、甲革や鼻緒に押さえられた靴では反りと曲げも小さくなる
    let k = mix(select(1.0, 0.35, sh.w > 1.5), 1.0, mo.gait);
    for (var i = 0; i < 5; i++) { g.mtp[i] = max(g.mtp[i] * k, -0.04); if (sh.w > 1.5) { g.pip[i] *= 0.6; } }
  }
  var worn = sh.z;
  let doff = sh.w > 0.5 && sh.z < 0.999; var tilt = 0.0;
  if (doff) {
    // 着脱: 靴の開口部を通る軌道に沿って足を動かす(履くときは逆順)
    let Y = wayOf(f); let u = Y.u; let sole0 = g.ankle + g.pitch; let w = max(1.0 - ease(u / 0.08), ease((u - 0.92) / 0.08));
    for (var i = 0; i < 5; i++) { g.mtp[i] = g.mtp[i] * w - Y.toe; g.pip[i] *= w; }
    g.lift = g.lift * w + Y.lift; g.leg.z += Y.z; g.leg.x -= 0.5 * ramp(0.03, 0.12, u) * ramp(1.0, 0.8, u); g.inv *= w; g.roll *= w; g.pitch *= w; g.spread *= w;
    worn = Y.worn; tilt = Y.tilt + (sole0 - heelA) * w;
    g.ankle = tilt - g.pitch; g.load *= max(1.0 - ease(u / 0.05), ease((u - 0.95) / 0.05));
  }
  // 着脱の間は、骨盤を支える足の上へ運び、両脚をそこからつなぐ。体を寄せた分だけ、すねも横へ傾く
  if (!fit) {
    hipBack = mix(wayOf(1u).z, wayOf(0u).z, mo.step.y);
    if (mo.step.x > 0.0) {
      let k = mo.step.x; let c = carryOf(f); let u = wayOf(f).u;
      // 足が靴の中にある間は、履き口に当たらないよう、すねの傾きを控える
      let inside = ramp(0.02, 0.16, u) * ramp(0.58, 0.40, u); let q = stepPitch(f, ankleC.yz); let p = mix(g.pitch, q - 0.5 * inside * max(q, 0.0), k); g.ankle += g.pitch - p; g.pitch = p;
      let r = 0.085 * (c - 0.5) * k * (1.0 - inside); g.roll += r; g.inv += r; g.load *= mix(1.0, 0.04 + 1.7 * c * c, k);
    }
  }
  // 前足部を支点にした踵上げの割合。蹴り出しから遊脚へは連続的に移す
  // 足底の傾き = すねの傾き + 足関節の角度。踵が上がる向きが正
  let flatA = select(0.0, heelA, sh.w > 0.5) * worn; let sole = g.ankle + g.pitch;
  let toeUp = select(mix(flatA, max(sole, flatA), g.piv), tilt, doff);
  // つま先が上がる向きの傾きは、踵の接地点を支点にする
  let heelTip = select(min(sole - flatA, 0.0) * g.piv, 0.0, doff);

  if (k < NB) {
    B[k] = bodies[f * NB + k];
    if (mo.man2.y > 0.5) {
      let im = skel[bo + k].w; let r = select(select(1.5, 2.2, k < 13u), 6.0, k == 0u);
      B[k] = Body(vec4f(skel[bo + k].xyz, im), vec4f(0.0, 0.0, 0.0, 1.0), vec4f(0.0), vec4f(0.0, 0.0, 0.0, im / (0.5 * r * r)));
    }
  }
  workgroupBarrier();

  // 脛骨の目標: 前足部を支点に踵が上がった分だけ、足関節の位置を運ぶ
  let ball = vec3f(0.0, 1.0, 16.4);
  let qf = qaxis(vec3f(1.0, 0.0, 0.0), toeUp);
  let flatC = ball + qrot(qf, ankleC - ball); let heelP = vec3f(flatC.x, 0.0, flatC.z - 2.6);
  let ankleGoal = heelP + qrot(qaxis(vec3f(1.0, 0.0, 0.0), heelTip), flatC - heelP) + g.leg + vec3f(0.0, g.lift + sh.y * step(0.5, sh.w) * worn, 0.0);
  let qLeg = qmul(qaxis(vec3f(1.0, 0.0, 0.0), g.pitch), qaxis(vec3f(0.0, 0.0, 1.0), g.roll));
  let legGoal = ankleGoal + qrot(qLeg, skel[bo].xyz - ankleC);

  let ns = u32(mo.substeps); let h = mo.dt / f32(ns); let ih2 = 1.0 / (h * h);
  let soft = mix(3.0, 0.35, mo.muscle);
  // 高いヒールで支えた足は土踏まずが伸びている。体重が抜けて靴から浮く瞬間に、ばねのように戻らないよう速さを抑える
  let recoil = select(0.0, mo.step.x * ramp(0.92, 0.98, sh.z) * ramp(0.4, 0.15, carryOf(f)), !fit && sh.w > 1.5);
  let damp = exp(-h * (mix(1.0, 16.0, mo.damping) + RECOIL * recoil));
  var jt = 0u; var ten = vec3f(0.0); var angErr = 0.0; var maxPen = 0.0; var press = 0.0;
  if (k < nj) {
    let j0 = skel[jo + k * 2u]; let j1 = skel[jo + k * 2u + 1u];
    let a = u32(j0.x); let b = u32(j0.y); let ty = u32(j0.z) / 8u; let toe = u32(j0.z) % 8u;
    jt = ty; var qt = vec4f(0.0, 0.0, 0.0, 1.0); var al = j1.w; var stiffOff = 1.0;
    if (ty == 1u) { qt = qaxis(vec3f(1.0, 0.0, 0.0), g.ankle); al *= soft; }
    else if (ty == 2u) { qt = qaxis(vec3f(0.0, 0.0, 1.0), -g.inv); al *= soft; }
    else if (ty == 3u) {
      let sp = (1.6 - f32(toe)) * 0.10 * g.spread;
      // 荷重中に踵が上がると、趾は床に残り MTP 関節が受動的に背屈する
      let up = g.mtp[toe] + toeUp * 0.92;
      qt = qmul(qaxis(vec3f(0.0, 1.0, 0.0), sp), qaxis(vec3f(1.0, 0.0, 0.0), -up)); al *= soft; stiffOff = 0.08;
    } else if (ty == 4u) { qt = qaxis(vec3f(1.0, 0.0, 0.0), -g.pip[toe]); al *= soft; stiffOff = 0.08; }
    else if (ty == 5u) { qt = qaxis(vec3f(1.0, 0.0, 0.0), -g.pip[toe] * 0.6); al *= soft; stiffOff = 0.08; }
    J = Joint(qt, j1.xyz - skel[bo + a].xyz, a, j1.xyz - skel[bo + b].xyz, b, al * ih2, al * stiffOff * ih2, j0.w * ih2, select(0.0, 1.0, ty == 0u));
  }
  // 腱: 目標の足関節角での付着部間距離 = 筋の収縮長
  let tk = min(k, nk - 1u); let c0 = skel[ko + tk * 3u]; let ta = u32(c0.x); let tb = u32(c0.y); let tty = u32(c0.z);
  let pa = skel[ko + tk * 3u + 1u].xyz; let pb = skel[ko + tk * 3u + 2u];
  let qa = qmul(qaxis(vec3f(1.0, 0.0, 0.0), g.ankle), qaxis(vec3f(0.0, 0.0, 1.0), -g.inv));
  let L = select(pb.w * 1.004, distance(pa, ankleC + qrot(qa, pb.xyz - ankleC)), tty < 2u);
  let ta0 = pa - skel[bo + ta].xyz; let tb0 = pb.xyz - skel[bo + tb].xyz;
  // 着脱中の足は、滑らかな中底の上を滑る。摩擦が強いと坂で止まり、靴を押しのけてしまう
  // 履き終わりと着地では、ふだんの接地へなめらかに戻す
  let glide = select(0.0, ramp(1.0, 0.94, sh.z) * ramp(0.07, 0.20, sh.z), doff); // 着いたばかりの素足は、体重を受け取る間に足裏が平らへなじむ。強くかかったままだと、遅れて急に沈む
  let soak = select(0.0, mo.step.x * ramp(0.04, 0.2, carryOf(f)) * ramp(0.90, 0.72, carryOf(f)), !fit && sh.w > 0.5 && sh.z < 0.03);
  // モデル立ちから足をそろえる間は、床に引っかからず静かに寄せる。前に残ったまま抜き始めると、一気に戻って弾ける
  let free = select(0.0, mo.step.x * ramp(0.0, 0.2, mo.step.z), !fit);
  let grip = mix(1.0, 0.06, max(glide, max(soak, free)));
  // 接触点
  let ck = min(k, nc - 1u); let k0 = skel[co + ck * 2u]; let k1 = skel[co + ck * 2u + 1u]; let cb = u32(k0.x); let cr = k1.xyz - skel[bo + cb].xyz;

  // 座る動作では、床に立てた趾が押し返されて裏返ることがある。ばねでは戻れない角度(約100度)まで外れた趾は、付け根から順に正しい向きへ置き直す
  if (mo.seatC.w > 0.0) {
    for (var c = 3u; c < 6u; c++) {
      if (k < nj && jt == c) {
        let q = qmul(B[J.a].q, J.qt);
        if (abs(dot(q, B[J.b].q)) < 0.64) { B[J.b].q = q; B[J.b].p = vec4f(B[J.a].p.xyz + qrot(B[J.a].q, J.ra) - qrot(q, J.rb), B[J.b].p.w); B[J.b].v = B[J.a].v; B[J.b].w = vec4f(0.0, 0.0, 0.0, B[J.b].w.w); }
      }
      workgroupBarrier();
    }
  }
  for (var s = 0u; s < ns; s++) {
    if (k < NB) {
      P0[k] = B[k].p.xyz; Q0[k] = B[k].q;
      var acc = vec3f(0.0, -mo.gravity * 100.0, 0.0);
      if (k == 0u) { acc = vec3f(0.0, -mo.load * 34.0 * mo.gravity * 100.0 * g.load * B[0].p.w, 0.0); }
      let v = (B[k].v.xyz + acc * h) * damp;
      B[k].p += vec4f(v * h, 0.0);
      applyRot(k, B[k].w.xyz * damp * h);
    }
    workgroupBarrier();
    // 外力(ドラッグ)。最も近い骨へ力として加える
    if (i32(mo.grab.w) == i32(f)) {
      if (k == 0u) {
        var bi = 0u; var bd = 1e9;
        for (var i = 1u; i < NB; i++) { let d = distance(B[i].p.xyz, mo.grab.xyz); if (d < bd) { bd = d; bi = i; } }
        let r = mo.grab.xyz - B[bi].p.xyz; let dx = mo.grabF.xyz * h * h * 0.12;
        B[bi].p += vec4f(dx, 0.0); applyRot(bi, cross(r, dx) * 0.25);
      }
      workgroupBarrier();
    }
    for (var it = 0u; it < 3u; it++) {
      // 脛骨の仮想駆動。立脚中の上下は弱く保持し、荷重を足に受けさせる
      if (k == 0u) {
        let d = legGoal - B[0].p.xyz; let im = B[0].p.w;
        let kv = mix(mix(6e-7, 7e-4, sat(g.load)), WALKV, mo.gait); let kh = mix(mix(6e-7, 6e-6, sat(g.load)), 4e-7, mo.gait);
        let al = vec3f(kh, kv, kh) * ih2;
        B[0].p += vec4f(d * im / (im + al), 0.0);
        let dq = qmul(qLeg, qinv(B[0].q)); let e = 2.0 * dq.xyz * sign(dq.w + 1e-9);
        applyRot(0u, e * B[0].w.w / (B[0].w.w + 2e-8 * ih2));
      }
      workgroupBarrier();
      // 腱・腱膜(引張のみ)
      for (var c = 0u; c < TCOL; c++) {
        if (k < nk && TC[tk] == c) {
          let ra = qrot(B[ta].q, ta0); let rb = qrot(B[tb].q, tb0);
          let d = (B[tb].p.xyz + rb) - (B[ta].p.xyz + ra); let l = length(d);
          if (l > L) {
            let lam = solvePoint(ta, tb, ra, rb, d * (1.0 - L / l), c0.w * ih2 * soft, 1e9) * ih2;
            ten[min(tty, 2u)] = max(ten[min(tty, 2u)], lam);
          }
        }
        workgroupBarrier();
      }
      // 関節
      for (var c = 0u; c < JCOL; c++) {
        if (k < nj && JC[k] == c) {
          let a = J.a; let b = J.b;
          // 角度拘束: 関節軸(x)は筋、ほかの軸は靭帯が硬く支える
          let des = qmul(B[a].q, J.qt);
          let dq = qmul(B[b].q, qinv(des)); let e = 2.0 * dq.xyz * sign(dq.w + 1e-9);
          let ax = qrot(B[a].q, vec3f(1.0, 0.0, 0.0));
          let ex = ax * dot(e, ax); let eo = e - ex;
          let wa = B[a].w.w; let wb = B[b].w.w;
          let c = ex / (wa + wb + J.al) + eo / (wa + wb + J.ao);
          applyRot(b, -c * wb); applyRot(a, c * wa);
          if (s == ns - 1u) { angErr = max(angErr, length(e) * J.act); }
          let ra = qrot(B[a].q, J.ra); let rb = qrot(B[b].q, J.rb);
          let d = (B[b].p.xyz + rb) - (B[a].p.xyz + ra);
          solvePoint(a, b, ra, rb, d, J.ap, 1e9);
        }
        workgroupBarrier();
      }
      // 接触と摩擦
      for (var c = 0u; c < CCOL; c++) {
        if (k < nc && CC[ck] == c) {
          let b = cb; let r0 = qrot(B[b].q, cr); let x = B[b].p.xyz + r0;
          var dep = boneGround(sh, shoeP[f], x, k1.z) + k0.y - x.y; press = 0.0;
          // 急な坂では上下のずれが実際の深さより大きく出る。着脱中は少しずつ押し返し、足を弾かない
          dep = mix(dep, min(dep * 0.4, 0.04), glide);
          if (dep > 0.0) {
            let n = vec3f(0.0, 1.0, 0.0); let cn = cross(r0, n); let w = B[b].p.w + B[b].w.w * dot(cn, cn);
            let l = dep / (w + k0.z * mix(1.8, 0.5, mo.tissue) * select(1.0, 0.28, sh.w > 0.5) * ih2);
            B[b].p += vec4f(n * l * B[b].p.w, 0.0); applyRot(b, cn * l * B[b].w.w);
            press = l * ih2; if (s == ns - 1u) { maxPen = max(maxPen, dep); }
            let xo = P0[b] + qrot(Q0[b], cr); let r1 = qrot(B[b].q, cr);
            var dt = B[b].p.xyz + r1 - xo; dt.y = 0.0; dt.z += mo.man2.w * h;   // 歩行中は床が後ろへ流れる
            let dl = length(dt);
            if (dl > 1e-7) {
              let nt = dt / dl; let ct = cross(r1, nt); let wt = B[b].p.w + B[b].w.w * dot(ct, ct);
              let lt = min(dl / wt, mo.friction * 1.4 * grip * l);
              B[b].p -= vec4f(nt * lt * B[b].p.w, 0.0); applyRot(b, -ct * lt * B[b].w.w);
            }
          }
        }
        workgroupBarrier();
      }
    }
    if (k < NB) {
      B[k].v = vec4f((B[k].p.xyz - P0[k]) / h, 0.0);
      let dq = qmul(B[k].q, qinv(Q0[k]));
      B[k].w = vec4f(2.0 * dq.xyz * sign(dq.w + 1e-9) / h, B[k].w.w);
      // 速度の上限。外力を強く掛けても発散させない
      let vl = length(B[k].v.xyz); if (vl > 400.0) { B[k].v *= 400.0 / vl; }
      let wl = length(B[k].w.xyz); if (wl > 60.0) { B[k].w = vec4f(B[k].w.xyz * 60.0 / wl, B[k].w.w); }
    }
    workgroupBarrier();
  }
  storageBarrier();
  if (k < NB) { bodies[f * NB + k] = B[k]; }
  if (k == 0u && !fit) { for (var i = 0u; i < 6u; i++) { bodies[2u * NB + f * 6u + i] = GS[i]; } }
  PN[k] = press; TN[k] = vec4f(ten, angErr); MP[k] = maxPen;
  workgroupBarrier();
  if (k != 0u) { return; }
  finish(f, nj, nc, g.ankle);
}

// 診断値の集計と、SDF の変形に使う関節角の書き出し
fn finish(f: u32, nj: u32, nc: u32, ankle: f32) {
  let bo = 4u; let jo = bo + NB; var ten = vec4f(0.0); var maxPen = 0.0; var pn: array<f32, 13>;
  for (var k = 0u; k < 40u; k++) { ten = max(ten, TN[k]); maxPen = max(maxPen, MP[k]); }
  for (var k = 0u; k < nc; k++) { pn[k] = PN[k]; }
  // 残留する関節のずれ(診断)
  var jerr = 0.0;
  for (var k = 0u; k < nj; k++) {
    let j0 = skel[jo + k * 2u]; let j1 = skel[jo + k * 2u + 1u]; let a = u32(j0.x); let b = u32(j0.y);
    let d = (B[b].p.xyz + qrot(B[b].q, j1.xyz - skel[bo + b].xyz)) - (B[a].p.xyz + qrot(B[a].q, j1.xyz - skel[bo + a].xyz));
    if (j0.w == 0.0) { jerr = max(jerr, length(d)); }
  }
  var spd = 0.0;
  for (var i = 0u; i < NB; i++) { spd = max(spd, length(B[i].v.xyz)); }
  extract(f, vec4f(sat(ten.y * 4e-5), 0.0, 0.0, 0.0));
  var tot = 0.0; for (var k = 0u; k < nc; k++) { tot += pn[k]; }
  let o = f * 8u;
  diag[o] = vec4f(jerr, maxPen, spd, tot / 981.0);
  diag[o + 1u] = ten;
  diag[o + 2u] = vec4f(pn[0], pn[1], pn[2], pn[3]); diag[o + 3u] = vec4f(pn[4], pn[5], pn[6], pn[7]);
  diag[o + 4u] = vec4f(pn[8], pn[9], pn[10], pn[11]); diag[o + 5u] = vec4f(pn[12], B[0].p.y, B[2].p.y, ankle);
  diag[o + 6u].x = B[0].p.z;
}

fn legAt(P: FootPose, l: vec3f) -> vec3f { return P.legP.xyz + qrot(P.legQ, l); }
fn relPitch(a: u32, b: u32) -> vec2f {
  // 相対回転を (上向きピッチ, ヨー) に分ける
  let q = qmul(qinv(B[a].q), B[b].q);
  let z = qrot(q, vec3f(0.0, 0.0, 1.0));
  return vec2f(atan2(z.y, z.z), atan2(z.x, length(z.yz)));
}
// 剛体の状態から、SDF の変形に使う関節角を取り出す
fn extract(f: u32, t: vec4f) {
  let bo = 4u;
  let qc = B[2].q;
  pose[f].bodyQ = qc;
  let mb = relPitch(2u, 10u).x;
  pose[f].bodyP = vec4f(B[2].p.xyz - qrot(qc, skel[bo + 2u].xyz), mb);
  pose[f].legQ = B[0].q;
  pose[f].legP = vec4f(B[0].p.xyz - qrot(B[0].q, skel[bo].xyz), t.x);
  for (var i = 0u; i < 5u; i++) {
    let r = pose[f].toes[i];
    let m = relPitch(8u + i, 13u + i);
    let rest = shape.toeRest[i];
    var a = vec4f(rest.x + m.x, rest.y, rest.z, rest.w + m.y);
    if (i == 0u) { a.y += relPitch(13u, 22u).x; }
    else { a.y += relPitch(13u + i, 17u + i).x; a.z += relPitch(17u + i, 22u + i).x; }
    pose[f].toes[i].ang = clamp(a, vec4f(-1.1, -1.9, -1.3, -0.6), vec4f(1.5, 0.5, 0.4, 0.6));
  }
  // ボリュームは足とともに動かす。格子の刻みに合わせて標本化のちらつきを防ぐ
  let anchor = B[2].p.xyz - skel[bo + 2u].xyz;
  var low = B[2].p.y - 3.0;
  for (var i = 0u; i < 5u; i++) { low = min(low, B[22u + i].p.y - 1.2); }
  let c = vec3f(anchor.x, max(low, 0.0), anchor.z);
  let st = VOX * 4.0;
  pose[f].vol = vec4f(vec3f(-6.4, -0.6, -2.2) + round(c / st) * st, hipBack);
  pose[f].knee = vec4f(pose[f].knee.x, mo.seatC[f], mo.seatC.z, mo.seatC.w);
  if (mo.seatC.w > 0.0) {
    // 座る動作では足が裏返ることもあるので、足と足首を囲む箱の中央に置く
    let P = pose[f]; let e = P.bodyP.xyz + qrot(P.bodyQ, vec3f(0.0, 2.5, 0.0)); var lo = min(e, legAt(P, vec3f(0.0, 15.0, 5.0))); var hi = max(e, legAt(P, vec3f(0.0, 15.0, 5.0)));
    for (var i = 0u; i < 5u; i++) { lo = min(lo, B[22u + i].p.xyz); hi = max(hi, B[22u + i].p.xyz); }
    let m = 0.5 * (lo + hi) - 0.5 * vec3f(f32(CNX), f32(CNY), f32(CNZ)) * st;
    pose[f].vol = vec4f(round(vec3f(0.5 * (lo.x + hi.x) - 6.4, m.yz) / st) * st, hipBack);
  }
}
