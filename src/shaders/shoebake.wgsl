@bind var<uniform> shape: Shape;
@bind var<uniform> look: Look;
@bind var<storage, read> tab: array<f32>;
@bind var<storage, read> disp: array<vec4f>;
@bind var<storage, read> poseShoe: array<FootPose, 2>;
@bind var shoeOut: texture_storage_3d<rgba16float, write>;
struct Slice { z: vec4u }
@bind var<uniform> sl: Slice;
@compute @workgroup_size(8, 8, 4)
fn main(@builtin(global_invocation_id) g0: vec3u) {
  let g = g0 + vec3u(0u, 0u, sl.z.x);
  let f = g.x / SNX;
  let p = SHOE0 + (vec3f(f32(g.x % SNX), f32(g.y), f32(g.z)) + 0.5) * SVOX;
  let r = shoeSDF(f, poseShoe[f], p);
  textureStore(shoeOut, g, vec4f(r.solid, r.last, min(r.cut, 50.0), r.k));
}
