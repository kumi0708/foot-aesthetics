// 縮小しながら積み重ねる広がりの大きいブルーム
struct BP { dir: vec4f }
@bind var<uniform> bp: BP;
@bind var srcT: texture_2d<f32>;
@bind var lin: sampler;
@bind var outB: texture_storage_2d<rgba16float, write>;
@compute @workgroup_size(8, 8)
fn main(@builtin(global_invocation_id) g: vec3u) {
  let s = vec2f(textureDimensions(outB)); if (any(vec2f(g.xy) >= s)) { return; }
  let uv = (vec2f(g.xy) + 0.5) / s;
  var c = vec3f(0.0); var w = 0.0;
  for (var i = -9; i <= 9; i++) {
    let x = f32(i); let k = 0.75 * exp(-x * x / 6.0) + 0.25 * exp(-x * x / 40.0);
    c += min(textureSampleLevel(srcT, lin, uv + bp.dir.xy * x * bp.dir.z, 0.0).rgb, vec3f(12.0)) * k; w += k;
  }
  textureStore(outB, g.xy, vec4f(c / w, 1.0));
}
