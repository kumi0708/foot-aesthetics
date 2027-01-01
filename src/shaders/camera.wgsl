// 画素を通る視線
fn cameraRay(px: vec2f) -> Ray {
  let ndc = (px * frame.res.zw) * vec2f(2.0, -2.0) + vec2f(-1.0, 1.0);
  let a = frame.invViewProj * vec4f(ndc, 0.0, 1.0);
  let b = frame.invViewProj * vec4f(ndc, 1.0, 1.0);
  var o = frame.camPos.xyz; var d = normalize(b.xyz / b.w - a.xyz / a.w);
  // 撮影時は絞り面上で視点を散らし、実際のレンズと同じボケを積分する
  if (frame.lens.x > 0.0 && frame.lens.z > 0.5) {
    let h = vec3f(pcg3(vec3u(vec2u(px), u32(frame.misc.x)))) / 4294967296.0;
    let fd = frame.lens.y / max(dot(d, frame.camF.xyz), 0.2);
    let foc = o + d * fd;
    let r = sqrt(h.x) * frame.lens.x; let a2 = h.y * TAU;
    o += (frame.camR.xyz * cos(a2) + frame.camU.xyz * sin(a2)) * r;
    d = normalize(foc - o);
  }
  return Ray(o, d);
}
