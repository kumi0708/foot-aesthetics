// 被写界深度のプレビュー。内部解像度で計算し、静止すると真のレンズ積分へ置き換わる
@bind var<uniform> frame: Frame;
@bind var srcT: texture_2d<f32>;
@bind var gA: texture_2d<f32>;
@bind var outC: texture_storage_2d<rgba16float, write>;

// 内部解像度の画素で数えた錯乱円の半径
fn coc(z: f32) -> f32 { return min(frame.lens.x * abs(z - frame.lens.y) / max(z, 1.0) / (frame.camPos.w * frame.lens.y), 28.0); }

@compute @workgroup_size(8, 8)
fn main(@builtin(global_invocation_id) g: vec3u) {
  let px = vec2i(g.xy); let res = vec2i(frame.res.xy);
  if (any(px >= res)) { return; }
  let c = textureLoad(srcT, px, 0).rgb;
  let z0 = textureLoad(gA, px, 0).x; let r0 = coc(min(z0, 300.0)); let rm = max(r0, 6.0);
  var s = c; var w = 1.0;
  let j = f32(pcg3(vec3u(g.xy, u32(frame.misc.x))).x) / 4294967296.0; let nt = select(28, 20, frame.jitter.z > 0.5);
  for (var i = 0; i < nt; i++) {
    let r = sqrt((f32(i) + 0.5) / f32(nt)) * rm; let a = f32(i) * 2.39996 + j * TAU;
    // 色と奥行きは同じ画素から読む。間を補間すると、ピントの合った脚の明るい縁が隣の背景へ粒になって漏れる
    let q = clamp(vec2i(floor(vec2f(px) + 0.5 + vec2f(cos(a), sin(a)) * r)), vec2i(0), res - 1); if (all(q == px)) { continue; }
    let z = textureLoad(gA, q, 0).x; let e = length(vec2f(q - px));
    let rc = coc(min(z, 300.0)); let k = ramp(e - 0.5, e + 0.5, select(min(rc, r0 * 1.2), rc, z < z0));
    s += textureLoad(srcT, q, 0).rgb * k; w += k;
  }
  textureStore(outC, px, vec4f(s / w, 1.0));
}
