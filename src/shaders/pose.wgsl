// 姿勢から派生する量(爪の包含球など)を GPU 上で確定する
// toeLocal の順写像: 趾ローカル → 足部静止座標
fn toeForward(t: ToePose, q: vec3f) -> vec3f {
  let w = t.seg.w * ramp(-0.5, 2.5, q.z); let c = cos(w); let s = sin(w);
  let lx = q.x * c - q.y * s; let ly = q.x * s + q.y * c;
  var sv = vec2f(q.z, ly);
  sv = bend(sv, t.seg.y - 0.35, 0.7, t.ang.z);
  sv = bend(sv, t.seg.x - 0.5, 1.0, t.ang.y);
  sv = bend(sv, -0.75, 1.9, t.ang.x);
  let cy = cos(t.ang.w); let sy = sin(t.ang.w);
  return t.base.xyz + vec3f(lx * cy + sv.x * sy, sv.y, -lx * sy + sv.x * cy);
}
// bodyLocal の順写像
fn bodyForward(P: FootPose, b: vec3f) -> vec3f {
  let zy = bend(vec2f(b.z, b.y - 2.0), 7.0, 5.0, P.bodyP.w);
  return qrot(P.bodyQ, vec3f(b.x, zy.y + 2.0, zy.x)) + P.bodyP.xyz;
}
