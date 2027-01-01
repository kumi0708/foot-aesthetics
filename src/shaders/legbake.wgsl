// ふくらはぎから膝下までの距離場。すねは剛体で変形しないので、体形が変わった時に一度だけ、下腿の座標で焼く
@bind var<storage, read> tab: array<f32>;
@bind var<uniform> shape: Shape;
@bind var<storage, read> pose: array<FootPose, 2>;
@bind var<storage, read> disp: array<vec4f>;
@bind var legOut: texture_storage_3d<VOLFMT, write>;

@compute @workgroup_size(4, 4, 4)
fn main(@builtin(global_invocation_id) g: vec3u) {
  let l = LEG0 + (vec3f(g) + 0.5) * LVOX;
  textureStore(legOut, g, vec4f(loft(1u, l.x, l.z, l.y).d, 0.0, 0.0, 0.0));
}
