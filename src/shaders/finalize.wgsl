@bind var<uniform> frame: Frame;
@bind var<uniform> shape: Shape;
@bind var<storage, read> tab: array<f32>;
@bind var<storage, read> disp: array<vec4f>;
@bind var<storage, read_write> pose: array<FootPose, 2>;
// ひざの曲がり。両脚は1つの骨盤につながっている。支えている脚(股関節へ届く高さが低い方)がほぼ伸びる高さに骨盤を置き、
// それぞれのひざから股関節の向きへ太ももを向ける。歩行で足を振り出す脚や、立ち姿でゆるめた脚は、自然にひざが曲がる
// vol.w = 着脱で足を引いた時に、骨盤が後ろへ移った距離
const THIGH = 39.5; const HIPZ = 6.0;   // physics.wgsl と同じ値
fn kneeAt(f: u32) -> vec3f { return pose[f].legP.xyz + qrot(pose[f].legQ, vec3f(0.0, KS + KL * 0.5, KZ)); }
fn hipZ(f: u32) -> f32 { return HIPZ + pose[f].vol.w - frame.foot[f].y / frame.footS[f].x; }
fn reach(f: u32) -> f32 { let k = kneeAt(f); return k.y + sqrt(max(THIGH * THIGH - sq(k.z - hipZ(f)), 400.0)); }
fn kneeAngle(f: u32) -> f32 {
  let hip = smin(reach(0u), reach(1u), 1.2) - 0.05;
  let k = kneeAt(f); let h = qrot(qinv(pose[f].legQ), vec3f(0.0, hip - k.y, hipZ(f) - k.z));
  let a = atan2(-h.z, h.y); return min(0.5 * (a + sqrt(a * a + 0.004)), 1.35);
}

@compute @workgroup_size(1)
fn main(@builtin(global_invocation_id) g: vec3u) {
  let f = g.x; let P = pose[f];
  for (var i = 0u; i < 5u; i++) {
    let n = shape.nail[i];
    let c = bodyForward(P, toeForward(P.toes[i], vec3f(0.0, shape.nailH[i].x * 0.85, n.x + 0.25 * n.y)));
    pose[f].nailC[i] = vec4f(c, length(vec2f(n.y * 1.55, n.z)) + 0.25);
  }
  // 座る動作では、太ももの向きを CPU が決める
  let K = P.knee; let up = qrot(P.legQ, vec3f(0.0, 1.0, 0.0)); var a = kneeAngle(f); if (K.w > 0.0) { a = mix(a, clamp(atan2(up.z, up.y) + K.y, 0.02, 3.0), K.z); }
  pose[f].knee.x = a;
  let T = shape.legBox[1]; let r = 0.25 * (T.y - T.x + T.w - T.z) * frame.footS[f].x; let z = mix(KZ, 0.5 * (T.z + T.w), 0.8);
  pose[f].lap[0] = vec4f(fromFoot(f, pose[f].legP.xyz + qrot(P.legQ, kneeBent(a, vec3f(-1.0, LAPHEM, z)))), r * 1.01);
  pose[f].lap[1] = vec4f(fromFoot(f, pose[f].legP.xyz + qrot(P.legQ, kneeBent(a, vec3f(-1.6, 85.0, z)))), r * 1.22);
}
