// 合成と、静止時の逐次積分
@bind var<uniform> frame: Frame;
@bind var<uniform> look: Look;
@bind var gA: texture_2d<f32>;
@bind var gC: texture_2d<f32>;
@bind var gM: texture_2d<f32>;
@bind var dT: texture_2d<f32>;
@bind var sT: texture_2d<f32>;
@bind var outC: texture_storage_2d<rgba16float, write>;
@bind var outM: texture_storage_2d<rgba16float, write>;
@bind var accIn: texture_2d<f32>;
@bind var accOut: texture_storage_2d<rgba32float, write>;

fn backdrop(px: vec2f) -> vec3f {
  let uv = px * frame.res.zw;
  let c = (uv - vec2f(look.bgB.w, 0.42)) * vec2f(frame.res.x * frame.res.w, 1.0);
  return mix(look.bgA.rgb, look.bgB.rgb, ramp(0.0, 1.05, length(c)));
}
fn shade(px: vec2i) -> vec3f {
  let a = textureLoad(gA, px, 0);
  let bg = backdrop(vec2f(px) + 0.5);
  if (a.y < 0.5) { return bg; }
  let c = textureLoad(gC, px, 0);
  var col = textureLoad(dT, px, 0).rgb * c.rgb * (1.0 - c.w) + textureLoad(sT, px, 0).rgb;
  if (a.y == 1.0) {
    // 床は奥で背景へ溶ける。引いた視点では、照明機材より手前の床も同じように溶かす
    let c = length(frame.camPos.xyz); col = mix(col, bg, max(ramp(look.bgA.w * 0.45, look.bgA.w, a.x - max(c - 110.0, 0.0)), ramp(c - 120.0, c - 175.0, a.x) * ramp(125.0, 160.0, c)));
  }
  return col;
}
@compute @workgroup_size(8, 8)
fn main(@builtin(global_invocation_id) g: vec3u) {
  let res = vec2i(frame.res.xy); let px = vec2i(g.xy);
  if (any(px >= res)) { return; }
  let c = shade(px);
  if (frame.lens.z > 0.5) {
    // 静止時: 雑音を含む素の標本を平均し、真の積分値へ収束させる
    let n = frame.misc.z;
    let p = select(textureLoad(accIn, px, 0).rgb, vec3f(0.0), n < 0.5);
    let r = mix(p, min(c, vec3f(60.0)), 1.0 / (n + 1.0));
    textureStore(accOut, px, vec4f(r, 1.0));
    return;
  }
  // 近傍の最も手前の動きを採用し、輪郭の残像を防ぐ
  var zb = 1e9; var mv = vec2f(0.0);
  for (var j = -1; j <= 1; j++) { for (var i = -1; i <= 1; i++) {
    let q = clamp(px + vec2i(i, j), vec2i(0), res - 1);
    let z = textureLoad(gA, q, 0).x; if (z < zb) { zb = z; mv = textureLoad(gM, q, 0).xy; }
  } }
  textureStore(outC, px, vec4f(c, 1.0)); textureStore(outM, px, vec4f(mv, 0.0, 0.0));
}
