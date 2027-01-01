// すねから太ももまでの距離場。骨に沿って真っすぐ伸ばした形を、体形が変わった時に一度だけ、下腿の座標で焼く。ひざの曲げは読む側で加える
@bind var<storage, read> tab: array<f32>;
@bind var<uniform> shape: Shape;
@bind var<storage, read> pose: array<FootPose, 2>;
@bind var<storage, read> disp: array<vec4f>;
@bind var legOut: texture_storage_3d<VOLFMT, write>;

fn bump(p: vec3f, c: vec3f, r: vec3f) -> f32 { let q = (p - c) / r; return exp(-dot(q, q)); }

@compute @workgroup_size(4, 4, 4)
fn main(@builtin(global_invocation_id) g: vec3u) {
  let l = LEG0 + (vec3f(g) + 0.5) * LVOX;
  var d = 0.0;
  if (l.y < 41.0) { d = loft(1u, l.x, l.z, l.y).d; }
  if (l.y > 35.0) {
    var t = loft(7u, l.x, l.z, l.y).d;
    // ひざ: 膝蓋骨と、その下の腱、左右のくぼみ、裏側のくぼみ、内側の筋のふくらみ
    let m = shape.tendon.z; let q = l - vec3f(0.0, 0.0, shape.tendon.w);
    t = smin(t, ellipsoid(q - vec3f(-0.05, 48.3, 7.72 + 0.34 * m), vec3f(1.95, 2.3, 1.35)), 1.5);
    t = smin(t, ellipsoid(q - vec3f(0.05, 43.1, 7.48 + 0.22 * m), vec3f(1.1, 2.2, 1.2)), 1.8);
    t += 0.24 * m * (bump(q, vec3f(3.0, 47.2, 8.0), vec3f(1.1, 2.4, 1.8)) + bump(q, vec3f(-3.0, 47.2, 8.0), vec3f(1.1, 2.4, 1.8)));
    t += 0.15 * m * bump(q, vec3f(0.0, 51.6, 9.5), vec3f(1.8, 1.1, 1.5));
    t += 0.20 * bump(l, vec3f(0.1, 46.3, 0.8), vec3f(1.9, 3.4, 1.6));
    t -= 0.12 * m * bump(q, vec3f(2.9, 52.6, 7.8), vec3f(1.7, 2.9, 1.9));
    d = mix(d, t, ramp(35.0, 41.0, l.y));
  }
  textureStore(legOut, g, vec4f(d, 0.0, 0.0, 0.0));
}
