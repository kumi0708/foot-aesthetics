@bind var<uniform> shape: Shape;
@bind var<storage, read> tab: array<f32>;
@bind var<storage, read> disp: array<vec4f>;
@bind var<storage, read_write> pose: array<FootPose, 2>;
@compute @workgroup_size(1)
fn main(@builtin(global_invocation_id) g: vec3u) {
  let f = g.x; let P = pose[f];
  for (var i = 0u; i < 5u; i++) {
    let n = shape.nail[i];
    let c = bodyForward(P, toeForward(P.toes[i], vec3f(0.0, shape.nailH[i].x * 0.85, n.x + 0.25 * n.y)));
    pose[f].nailC[i] = vec4f(c, length(vec2f(n.y * 1.55, n.z)) + 0.25);
  }
}
