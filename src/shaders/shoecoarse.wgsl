// 靴の粗い距離場。光線が靴から離れている間は、大きな元の距離場を読まずに進めるようにする
@bind var<uniform> look: Look;
@bind var<uniform> shape: Shape;
@bind var<storage, read> tab: array<f32>;
@bind var<storage, read> disp: array<vec4f>;
@bind var<storage, read> poseShoe: array<FootPose, 2>;
@bind var shoeT: texture_3d<f32>;
@bind var lin: sampler;
@bind var shoeOut: texture_storage_3d<rgba16float, write>;
@compute @workgroup_size(4, 4, 4)
fn main(@builtin(global_invocation_id) g: vec3u) {
  let nx = SNX / 4u; let f = g.x / nx;
  let q = SHOE0 + (vec3f(f32(g.x % nx), f32(g.y), f32(g.z)) + 0.5) * SVOX * 4.0;
  textureStore(shoeOut, g, vec4f(shoeDist(f, q).x, 0.0, 0.0, 0.0));
}
