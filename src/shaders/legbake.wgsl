// すねから太ももまでの距離場。骨に沿って真っすぐ伸ばした形を、体形が変わった時に一度だけ、下腿の座標で焼く。ひざの曲げは読む側で加える
@bind var<storage, read> tab: array<f32>;
@bind var<uniform> shape: Shape;
@bind var<storage, read> pose: array<FootPose, 2>;
@bind var<storage, read> disp: array<vec4f>;
@bind var legOut: texture_storage_3d<VOLFMT, write>;

// 皮膚の下の骨と筋の起伏。正で盛り上がる(cm)。th は脚の軸まわりの角度で、0 = 内側, 90度 = 前, -90度 = 後ろ
fn muscle(l: vec3f) -> f32 {
  let y = l.y; var h = 0.0;
  let shin = atan2(l.z - 4.5, l.x - 0.1);
  // すね: 脛骨の稜線と、その内側の平らな骨の面、外側の前脛骨筋
  let crest = 82.0 + 5.0 * ramp(20.0, 42.0, y);
  h += band(y, 15.0, 41.5, 3.0) * (0.15 * arc(shin, crest, 11.0) - 0.13 * arc(shin, crest - 34.0, 20.0));
  h += band(y, 23.0, 39.0, 4.0) * (0.13 * arc(shin, crest + 36.0, 18.0) - 0.07 * arc(shin, crest + 66.0, 11.0));
  // ふくらはぎ: 内外二つの頭とその間の溝。下の縁は内側が低い
  let back = band(y, 26.0, 38.0, 4.0);
  h += back * (0.16 * arc(shin, -58.0, 24.0) + 0.12 * arc(shin, -122.0, 22.0) - 0.20 * arc(shin, -92.0, 13.0));
  let edge = 22.5 + 1.8 * ramp(0.6, -0.6, sin(shin + PI * 0.5));
  h -= 0.19 * exp(-sq((y - edge) / 1.9)) * arc(shin, -90.0, 48.0);
  // ひざ裏の左右の腱
  let axis = vec2f(-0.05 - 0.065 * max(y - 50.0, 0.0), 5.0); let thigh = atan2(l.z - axis.y, l.x - axis.x);
  h += band(y, 43.0, 54.0, 3.0) * (0.17 * arc(thigh, -48.0, 12.0) + 0.17 * arc(thigh, -132.0, 12.0) - 0.13 * arc(thigh, -90.0, 24.0));
  // 太もも: 内側広筋、外側広筋、外側の溝、中央の大腿直筋
  h += 0.17 * bump(l, vec3f(3.3, 52.4, 7.6), vec3f(1.9, 3.0, 2.3)) + 0.11 * bump(l, vec3f(-3.4, 55.0, 7.4), vec3f(1.8, 4.0, 2.4));
  h += band(y, 55.0, 90.0, 4.0) * (0.10 * arc(thigh, 92.0, 20.0) - 0.10 * arc(thigh, 184.0, 14.0) - 0.07 * arc(thigh, 52.0, 13.0));
  return h * ramp(14.5, 19.0, y);   // 足首の継ぎ目より下には効かせない
}

@compute @workgroup_size(4, 4, 4)
fn main(@builtin(global_invocation_id) g: vec3u) {
  let l = LEG0 + (vec3f(g) + 0.5) * LVOX;
  var d = 0.0; var s = 0.0;   // s = 革の下地。張った革は、腱や筋の細かな起伏を写さない
  if (l.y < 41.0) { d = loft(1u, l.x, l.z, l.y).d; s = d; }
  if (l.y > 35.0) {
    var t = loft(7u, l.x, l.z, l.y).d;
    let u = smin(t, ellipsoid(l - vec3f(0.0, 46.5, 6.75 + shape.tendon.w), vec3f(2.6, 8.0, 1.8)), 2.6); s = mix(s, u, ramp(35.0, 41.0, l.y));
    // ひざ: 膝蓋骨と、その下の腱、左右のくぼみ、裏側のくぼみ、内側の筋のふくらみ
    let m = shape.tendon.z; let q = l - vec3f(0.0, 0.0, shape.tendon.w);
    t = smin(t, ellipsoid(q - vec3f(-0.05, 48.2, 7.80 + 0.42 * m), vec3f(1.95, 2.2, 1.30)), 0.85);
    t = smin(t, ellipsoid(q - vec3f(0.05, 42.9, 7.52 + 0.28 * m), vec3f(0.95, 2.0, 1.15)), 1.2);
    t += 0.50 * m * (bump(q, vec3f(2.75, 47.4, 8.2), vec3f(1.0, 2.3, 1.8)) + bump(q, vec3f(-2.75, 47.4, 8.2), vec3f(1.0, 2.3, 1.8)));
    t += 0.28 * m * (bump(q, vec3f(1.9, 44.6, 8.6), vec3f(0.9, 1.3, 1.6)) + bump(q, vec3f(-1.9, 44.6, 8.6), vec3f(0.9, 1.3, 1.6)));
    t += 0.22 * m * bump(q, vec3f(0.0, 51.5, 9.5), vec3f(1.8, 1.1, 1.5));
    t += 0.20 * bump(l, vec3f(0.1, 46.3, 0.8), vec3f(1.9, 3.4, 1.6));
    t -= 0.20 * m * bump(q, vec3f(2.9, 52.6, 7.8), vec3f(1.7, 2.9, 1.9));
    d = mix(d, t, ramp(35.0, 41.0, l.y));
  }
  d -= muscle(l) * shape.leg.x + ankleForm(l);
  textureStore(legOut, g, vec4f(d, smin(s, d, 0.25), 0.0, 0.0));
}
