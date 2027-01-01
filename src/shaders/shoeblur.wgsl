// 木型の平滑化。張った革は足の骨や趾の細かな凹凸を拾わず、なめらかな面でつなぐ
@bind var<uniform> shape: Shape;
@bind var<uniform> look: Look;
@bind var<storage, read> tab: array<f32>;
@bind var<storage, read> disp: array<vec4f>;
@bind var<storage, read> poseShoe: array<FootPose, 2>;
@bind var rawT: texture_3d<f32>;
@bind var lin: sampler;
@bind var shoeOut: texture_storage_3d<rgba16float, write>;
struct Slice { z: vec4u }
@bind var<uniform> sl: Slice;
@compute @workgroup_size(8, 8, 4)
fn main(@builtin(global_invocation_id) g0: vec3u) {
  let g = g0 + vec3u(0u, 0u, sl.z.x); let f = g.x / SNX;
  var v = textureLoad(rawT, g, 0);
  if (abs(v.y) < 1.5) {
    let q = SHOE0 + (vec3f(f32(g.x % SNX), f32(g.y), f32(g.z)) + 0.5) * SVOX;
    var s = 0.0; var w = 0.0;
    for (var k = -2; k <= 2; k++) { for (var j = -2; j <= 2; j++) { for (var i = -2; i <= 2; i++) {
      let o = vec3f(f32(i), f32(j), f32(k)); let c = exp(-dot(o, o) * 0.28);
      s += textureSampleLevel(rawT, lin, shoeUV(f, q + o * 0.30), 0.0).y * c; w += c;
    } } }
    v.y = mix(v.y, s / w, ramp(1.5, 0.9, abs(v.y)));
  }
  textureStore(shoeOut, g, v);
}
