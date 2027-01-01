// ワールド ⇔ 足ローカル。foot[f] = (x, z, yaw, 鏡像符号)、footS[f].x = 尺度
fn toFoot(f: u32, p: vec3f) -> vec3f {
  let w = frame.foot[f]; let c = cos(w.z); let s = sin(w.z);
  let q = p - vec3f(w.x, 0.0, w.y);
  return vec3f((q.x * c - q.z * s) * w.w, q.y, q.x * s + q.z * c) / frame.footS[f].x;
}
fn dirToFoot(f: u32, d: vec3f) -> vec3f {
  let w = frame.foot[f]; let c = cos(w.z); let s = sin(w.z);
  return vec3f((d.x * c - d.z * s) * w.w, d.y, d.x * s + d.z * c);
}
fn dirFromFoot(f: u32, d: vec3f) -> vec3f {
  let w = frame.foot[f]; let c = cos(w.z); let s = sin(w.z);
  let x = d.x * w.w;
  return vec3f(x * c + d.z * s, d.y, -x * s + d.z * c);
}
fn fromFoot(f: u32, p: vec3f) -> vec3f {
  let w = frame.foot[f];
  return dirFromFoot(f, p * frame.footS[f].x) + vec3f(w.x, 0.0, w.y);
}
