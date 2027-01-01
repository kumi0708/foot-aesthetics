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
var<private> GS: array<Body, 6>;
const GAIT_T = 1.2;      // 歩行の1周期(秒)。physics.ts の GAIT と同じ値
const STRIDE = 62.0;     // 1周期で進む距離(cm)

fn ease(x: f32) -> f32 { let t = sat(x); return t * t * t * (t * (6.0 * t - 15.0) + 10.0); }
fn wave(x: f32) -> f32 { return 0.5 - 0.5 * cos(x * TAU); }

// 区間 [a, b] で 0 → 1 へ、始まりと終わりの速さと加速度が 0 になるように進む
fn seg(t: f32, a: f32, b: f32) -> f32 { return ease((t - a) / (b - a)); }
// 周期の中の10点を滑らかにつなぐ(角度は度)
fn gait(k: array<f32, 10>, ph: f32) -> f32 {
  var t = k; let x = fract(ph) * 10.0; let i = i32(floor(x)); let u = x - f32(i);
  let a = t[(i + 9) % 10]; let b = t[i % 10]; let c = t[(i + 1) % 10]; let d = t[(i + 2) % 10];
  return 0.5 * (2.0 * b + (c - a) * u + (2.0 * a - 5.0 * b + 4.0 * c - d) * u * u + (3.0 * b - a - 3.0 * c + d) * u * u * u);
}
// 趾先が床をこすらないために必要な、母趾球の高さ
fn toeClear(tilt: f32, m: f32) -> f32 { return 5.4 * sin(clamp(tilt - m, 0.0, 1.5)); }

// 動作ごとの目標。時刻は CPU が速さを掛けて積み上げた位相(秒)で、動作を選んだ時に 0 から始まる
fn goalFor(f: u32) -> Goal {
  var g: Goal;
  let t = mo.time; let a = mo.amount; let mode = u32(mo.mode);
  let s0 = f32(f); let mir = select(1.0, -1.0, f == 1u);   // 左足は鏡像なので、世界の左右を足の内外へ直す
  g.load = 1.0; g.piv = 1.0;
  if (mode == 1u) { g.ankle = 58.0 * DEG * a; g.inv = 0.05 * a; }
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
    // 歩行: すねと足底の傾きは、平地歩行の計測で知られる推移に沿わせる(周期の0=踵接地, 0.62=離地)。
    // 床が後ろへ流れる座標で解くので、立脚中の足は床と同じ速さで下がる
    let ph = fract(t / GAIT_T + 0.5 * s0 + 0.28); let w = mo.gait; let k = (0.45 + 0.55 * a) * w; let L = STRIDE * a * w;
    let shin = gait(array<f32, 10>(-15.0, -8.0, -1.0, 6.0, 12.0, 21.0, 36.0, 41.0, 20.0, -7.0), ph) * DEG * k;
    let tilt = gait(array<f32, 10>(-17.0, -2.0, 0.0, 0.0, 2.0, 15.0, 45.0, 55.0, 25.0, -8.0), ph) * DEG * k;
    g.pitch = shin; g.ankle = tilt - shin;
    let st = 0.62; var m = tilt * 0.95;
    if (ph < st) { g.leg.z = L * (0.30 - ph); }
    else {
      let u = (ph - st) / (1.0 - st); let v = -(1.0 - st); let u3 = u * u * u;
      let h0 = 1.0 - u3 * (10.0 - 15.0 * u + 6.0 * u * u);
      // 位置と速さを、離地の直前と接地の直後につなぐ
      g.leg.z = L * ((0.30 - st) * h0 + 0.30 * (1.0 - h0) + v * (u - u3 * (6.0 - 8.0 * u + 3.0 * u * u)) + v * (-u3 * (4.0 - 7.0 * u + 3.0 * u * u)));
      g.leg.x = -0.5 * w * sin(PI * u) * sin(PI * u);
      m = mix(m, 0.20 * k, ease(u * 1.6));
      g.lift = w * (1.5 + 0.9 * a) * sq(4.0 * u * (1.0 - u)) * 0.9 + toeClear(tilt, m);
    }
    for (var i = 0; i < 5; i++) { g.mtp[i] = m - max(tilt, 0.0) * 0.92; }
    g.load = mix(1.0, gait(array<f32, 10>(0.35, 1.1, 1.05, 0.9, 1.0, 1.15, 0.35, 0.0, 0.0, 0.0), ph), w);
    g.inv = gait(array<f32, 10>(3.0, -2.5, -3.0, -2.0, 0.0, 3.0, 5.0, 3.0, 2.0, 3.0), ph) * DEG * k;
    g.roll = 0.03 * w * cos((ph - 0.31) * TAU);
  } else if (mode == 7u) {
    // 重心の移動: 体は左右の同じ側へ傾き、荷重の抜けた足は踵が浮く
    let w = sin(t * 0.2 * TAU) * a; let x = w * mir;   // x > 0 で体が内側へ寄り、この足の荷重が抜ける
    g.load = 1.0 - 0.8 * x; g.leg.x = 0.7 * x; g.roll = -0.055 * x; g.inv = -0.04 * x;
    let up = ease((x - 0.15) / 0.85); g.ankle = 0.42 * up; g.pitch = 0.06 * up;
  } else if (mode == 8u) {
    // バレエのタンデュ: 踵から母趾球へ床を押して前へ滑らせ、甲と趾を伸ばし、同じ道を戻る。左右交互
    let c = fract(t / 13.0 + 0.5 * s0) * 13.0;
    let demi = seg(c, 0.3, 1.7) - seg(c, 4.9, 6.4); let ext = seg(c, 1.1, 2.7) - seg(c, 3.9, 5.5);
    g.pitch = -0.34 * ext * a; let tilt = (0.62 * demi + 0.22 * ext) * a; g.ankle = tilt - g.pitch;
    let m = mix(tilt * 0.95, -0.26 * a, seg(ext, 0.35, 1.0)); g.leg.z = 8.5 * ext * a; g.leg.x = 0.8 * ext * a; g.inv = -0.05 * ext * a;
    g.lift = toeClear(tilt, m) * 0.97 + 0.5 * ext * a; g.load = 1.0 - seg(c, 0.5, 1.5) + seg(c, 5.3, 6.4);
    for (var i = 0; i < 5; i++) { g.mtp[i] = m - tilt * 0.92; g.pip[i] = -0.10 * ext * a; }
  } else if (mode == 9u) {
    g.ankle = mo.man.x + mo.man.w * 0.95; g.spread = mo.man.z; g.leg.x = mo.man2.x * 1.5 * mir;
    g.load = 1.0 + 0.7 * mo.man2.x * mir;
    for (var i = 0; i < 5; i++) { g.mtp[i] = max(-mo.man.y, 0.0) * 0.6 - max(mo.man.y, 0.0) * 0.15; g.pip[i] = -max(mo.man.y, 0.0); }
  }
  return g;
}

// 目標が不連続に変わったら(動作の切り替えなど)、その差を覚えて時間とともに減らし、姿勢を途切れさせない。
// bodies の末尾に、足ごとに6つ: p = 直前の目標, q = その変化, v = 残っている差, w = 差の速さ
const SWITCH_HL = 0.17;   // 差が半分になる時間(秒)
fn packGoal(g: Goal) -> array<vec4f, 6> {
  return array<vec4f, 6>(vec4f(g.leg, g.lift), vec4f(g.pitch, g.roll, g.ankle, g.inv), vec4f(g.load, g.spread, g.piv, 0.0),
    vec4f(g.mtp[0], g.mtp[1], g.mtp[2], g.mtp[3]), vec4f(g.mtp[4], g.pip[0], g.pip[1], g.pip[2]), vec4f(g.pip[3], g.pip[4], 0.0, 0.0));
}
fn unpackGoal(v: array<vec4f, 6>) -> Goal {
  var g: Goal; g.leg = v[0].xyz; g.lift = v[0].w; g.pitch = v[1].x; g.roll = v[1].y; g.ankle = v[1].z; g.inv = v[1].w;
  g.load = max(v[2].x, 0.0); g.spread = v[2].y; g.piv = sat(v[2].z);
  g.mtp = array<f32, 5>(v[3].x, v[3].y, v[3].z, v[3].w, v[4].x); g.pip = array<f32, 5>(v[4].y, v[4].z, v[4].w, v[5].x, v[5].y);
  return g;
}
fn blendGoal(f: u32, raw: Goal, keep: bool) -> Goal {
  let r = packGoal(raw); var o = r; let y = 1.3862944 / SWITCH_HL; let e = exp(-y * mo.dt); let old = mo.man2.y < 0.5;
  for (var i = 0u; i < 6u; i++) {
    var S = bodies[2u * NB + f * 6u + i]; let lim = select(vec4f(0.08), select(vec4f(0.6), vec4f(0.15), i == 2u), i == 0u || i == 2u);
    if (!old) { S = Body(r[i], vec4f(0.0), vec4f(0.0), vec4f(0.0)); }
    let jump = abs(r[i] - S.p - S.q) > lim;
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
  if (B.x == 7.0) { return mix(WBOOT[i], WBOOTLOW[i], (9.0 - B.y) / 5.0); }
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
  let fit = mo.man2.z > 0.5; var g = goalFor(f); if (!fit) { g = blendGoal(f, g, k == 0u); }
  let sh = mo.shoe[f];
  // 靴を履いている間は、中底の傾斜に合わせて足関節の目標を底屈側へずらす
  let heelA = select(0.0, asin(sat(sh.x / 13.4)), sh.w > 0.5);
  g.ankle = max(g.ankle, g.ankle * 0.45 + heelA * step(0.5, sh.w));
  if (sh.w > 0.5 && sh.z > 0.9) {
    // 趾は底より下へは曲げられず、甲革や鼻緒に押さえられた靴では反りと曲げも小さくなる
    let k = select(1.0, 0.35, sh.w > 1.5);
    for (var i = 0; i < 5; i++) { g.mtp[i] = max(g.mtp[i] * k, -0.04); if (sh.w > 1.5) { g.pip[i] *= 0.6; } }
  }
  var worn = sh.z;
  let doff = sh.w > 0.5 && sh.z < 0.999; var tilt = 0.0;
  if (doff) {
    // 着脱: 靴の開口部を通る軌道に沿って足を動かす(履くときは逆順)
    let u = 1.0 - sh.z; let w = max(1.0 - ease(u / 0.08), ease((u - 0.92) / 0.08)); let W = doffWay(f, u);
    for (var i = 0; i < 5; i++) { g.mtp[i] = g.mtp[i] * w - W.y; g.pip[i] *= w; }
    g.lift = g.lift * w + W.z; g.leg.z += W.w; g.leg.x -= 0.5 * ramp(0.03, 0.12, u) * ramp(1.0, 0.8, u); g.inv *= w; g.roll *= w; g.pitch *= w; g.spread *= w;
    worn = 1.0 - ease((u - 0.72) / 0.26); tilt = heelA * worn + W.x + (g.ankle - heelA) * w;
    g.ankle = tilt; g.load *= max(1.0 - ease(u / 0.05), ease((u - 0.95) / 0.05));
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
  let damp = exp(-h * mix(1.0, 16.0, mo.damping));
  var ten = vec3f(0.0); var angErr = 0.0; var maxPen = 0.0; var press = 0.0;
  if (k < nj) {
    let j0 = skel[jo + k * 2u]; let j1 = skel[jo + k * 2u + 1u];
    let a = u32(j0.x); let b = u32(j0.y); let ty = u32(j0.z) / 8u; let toe = u32(j0.z) % 8u;
    var qt = vec4f(0.0, 0.0, 0.0, 1.0); var al = j1.w; var stiffOff = 1.0;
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
  let grip = select(1.0, 0.06, doff && sh.z > 0.2 && sh.z < 0.99);
  // 接触点
  let ck = min(k, nc - 1u); let k0 = skel[co + ck * 2u]; let k1 = skel[co + ck * 2u + 1u]; let cb = u32(k0.x); let cr = k1.xyz - skel[bo + cb].xyz;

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
        let kv = mix(6e-7, 7e-4, sat(g.load)); let kh = mix(6e-7, 6e-6, sat(g.load));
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
          if (doff) { dep = min(dep * 0.4, 0.04); }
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
  pose[f].vol = vec4f(vec3f(-6.4, -0.6, -2.2) + round(c / st) * st, 0.0);
}
