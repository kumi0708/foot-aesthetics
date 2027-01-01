// 粗い距離場を、実際の距離を超えない値へ直す。木型や履き口の式は面から離れると距離を大きく見積もり、
// そのままでは光線が薄い革の縁を飛び越える。「近くの点の値 + その点までの距離」の最小を取り、面に近い正しい値を広げる
@bind var<uniform> look: Look;
@bind var<uniform> shape: Shape;
@bind var<storage, read> tab: array<f32>;
@bind var<storage, read> disp: array<vec4f>;
@bind var<storage, read> poseShoe: array<FootPose, 2>;
@bind var farT: texture_3d<f32>;
@bind var shoeOut: texture_storage_3d<rgba16float, write>;
struct Slice { z: vec4u }
@bind var<uniform> sl: Slice;
@compute @workgroup_size(4, 4, 4)
fn main(@builtin(global_invocation_id) g: vec3u) {
  let nx = i32(SNX / 4u); let dim = vec3i(nx, i32(SNY / 4u), i32(SNZ / 4u)); let f = i32(g.x) / nx;
  let c = vec3i(i32(g.x) - f * nx, vec2i(g.yz)); let st = i32(sl.z.x);
  // 全段で届く範囲(22 マス)に面が無ければ、少なくともその距離だけは離れている
  var d = min(textureLoad(farT, g, 0).x, 22.0 * SVOX * 4.0 * 0.9);
  for (var k = -2; k <= 2; k++) { for (var j = -2; j <= 2; j++) { for (var i = -2; i <= 2; i++) {
    let o = vec3i(i, j, k) * st; let p = c + o;
    if (any(p < vec3i(0)) || any(p >= dim)) { continue; }
    // 格子の上の折れ線は直線より長いので、1割短く見積もる
    d = min(d, max(textureLoad(farT, vec3i(p.x + f * nx, p.yz), 0).x, 0.0) + length(vec3f(o)) * SVOX * 4.0 * 0.9);
  } } }
  textureStore(shoeOut, g, vec4f(d, 0.0, 0.0, 0.0));
}
