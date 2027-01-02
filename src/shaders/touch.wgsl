// 左右の脚の触れ合い。両脚の軸を結ぶ線の上で肉の重なりを測り、太もも同士が押し返す力と、脚を閉じておく筋の力が
// つり合う所まで太ももを外へ開く。開いた後も残る重なりは、触れた面のつぶれと、その脇のふくらみになる(scene.wgsl の touching)
@bind var<uniform> frame: Frame;
@bind var<uniform> shape: Shape;
@bind var<uniform> look: Look;
@bind var<storage, read> tab: array<f32>;
@bind var<storage, read> disp: array<vec4f>;
@bind var<storage, read_write> pose: array<FootPose, 2>;
@bind var<storage, read> shoeP: array<ShoePose, 2>;
@bind var coarseT: texture_3d<f32>;
@bind var fineT: texture_3d<f32>;
@bind var shoeT: texture_3d<f32>;
@bind var lin: sampler;
const HOLD = 22000.0;    // 脚を閉じておく筋の硬さ。肉の硬さ(深さ1cm・長さ1cmあたり)を 1 とした、太もも1本の回転ばね
const OPEN = 0.14;       // 開く角度の上限(ラジアン)

// 鏡像を、回転の側へ移す
fn mir(s: f32, q: vec4f) -> vec4f { return vec4f(q.x, q.y * s, q.z * s, q.w); }
// 脚 f の座標から、もう片方の脚の座標への変換
fn relate(f: u32) {
  let o = 1u - f; let sf = frame.foot[f].w; let so = frame.foot[o].w; let y = vec3f(0.0, 1.0, 0.0);
  let a = qmul(qaxis(y, frame.foot[f].z), mir(sf, pose[f].legQ)); let b = qmul(qaxis(y, frame.foot[o].z), mir(so, pose[o].legQ));
  pose[f].rivQ = mir(so, qmul(qinv(b), a));
  pose[f].rivT = vec4f(legOf(o, toFoot(o, fromFoot(f, pose[f].legP.xyz))), frame.footS[f].x / frame.footS[o].x);
}
fn axisAt(y: f32) -> vec3f { return vec3f(-0.05 - 0.065 * max(y - 50.0, 0.0), y, mix(3.2, 5.0, ramp(30.0, 46.0, y))); }
// 内側の点から u の向きへ進み、肌(ブーツの中では革)までの長さを求める
fn radius(f: u32, l: vec3f, u: vec3f) -> f32 {
  var t = 0.0; for (var i = 0; i < 7; i++) { t += max(-legRaw(f, l + u * t, false), 0.0) * 0.98; } return t + bootSkin(f, legY);
}
// 高さ y での重なり(cm)。負はすき間。y2 = もう片方の脚での高さ
struct Pen { d: f32, y2: f32 }
fn overlapAt(f: u32, y: f32) -> Pen {
  let o = 1u - f; let a = kneeBent(kneeV(f), axisAt(y)); let r = rival(f, a); let y2 = clamp(kneeStraight(kneeV(o), r).y, 14.0, 73.0);
  let c = kneeBent(kneeV(o), axisAt(y2)); let e = rival(o, c) - a; let D = max(length(e), 1e-3);
  return Pen(radius(f, a, e / D) + radius(o, c, normalize(r - c)) - D, y2);
}
// 押し返す力が太ももを開こうとするモーメント
fn torque(s: f32) -> f32 {
  pose[0].touch.x = s; pose[1].touch.x = s; var t = 0.0;
  for (var y = 46.0; y < 72.0; y += 2.5) { let p = max(overlapAt(0u, y).d, 0.0); t += p * (y - KS) * 2.5; }
  return t;
}

@compute @workgroup_size(1)
fn main() {
  for (var f = 0u; f < 2u; f++) { pose[f].touch = vec4f(0.0, 0.0, 0.0, pose[f].touch.w); relate(f); }
  let t0 = torque(0.0); var s = 0.0;
  if (t0 > 0.0) { var lo = 0.0; var hi = min(t0 / HOLD, OPEN); for (var i = 0; i < 9; i++) { s = 0.5 * (lo + hi); if (torque(s) > HOLD * s) { lo = s; } else { hi = s; } } }
  pose[0].touch.x = s; pose[1].touch.x = s;
  for (var f = 0u; f < 2u; f++) {
    var raw: array<f32, 12>; var near = -1e3;
    for (var i = 0u; i < 12u; i++) { raw[i] = overlapAt(f, 16.0 + 5.0 * f32(i)).d; near = max(near, raw[i]); }
    for (var i = 0u; i < 12u; i++) { pose[f].press[i / 4u][i % 4u] = 0.5 * max(raw[i], 0.0); }
    pose[f].touch.y = select(0.0, 1.0, near > -1.5); pose[f].touch.z = near;
  }
  for (var f = 0u; f < 2u; f++) {
    let P = pose[f].legP.xyz; let Q = pose[f].legQ; let T = shape.legBox[1]; let r = 0.25 * (T.y - T.x + T.w - T.z) * frame.footS[f].x; let z = mix(KZ, 0.5 * (T.z + T.w), 0.8);
    pose[f].lap[0] = vec4f(fromFoot(f, P + qrot(Q, kneeBent(kneeV(f), vec3f(-1.0, LAPHEM, z)))), r * 1.01);
    pose[f].lap[1] = vec4f(fromFoot(f, P + qrot(Q, kneeBent(kneeV(f), vec3f(-1.6, 85.0, z)))), r * 1.22);
  }
}
