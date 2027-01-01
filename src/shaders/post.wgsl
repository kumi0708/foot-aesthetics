// 表示: ブルーム、露出、ホワイトバランス、フィルム調トーンマッピング
@bind var<uniform> frame: Frame;
@bind var<uniform> look: Look;
@bind var srcT: texture_2d<f32>;
@bind var accT: texture_2d<f32>;
@bind var bloomT: texture_2d<f32>;
@bind var lin: sampler;

@vertex fn vs(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
  return vec4f(f32(i & 1u) * 4.0 - 1.0, f32(i >> 1u) * 4.0 - 1.0, 0.0, 1.0);
}
fn agx(c0: vec3f) -> vec3f {
  // AgX 近似 (Benjamin Wrensch の多項式当てはめ)
  let m = mat3x3f(0.842479062253094, 0.0423282422610123, 0.0423756549057051, 0.0784335999999992, 0.878468636469772, 0.0784336, 0.0792237451477643, 0.0791661274605434, 0.879142973793104);
  var v = clamp((log2(max(m * c0, vec3f(1e-10))) + 12.47393) / 16.5, vec3f(0.0), vec3f(1.0));
  let x2 = v * v; let x4 = x2 * x2;
  v = 15.5 * x4 * x2 - 40.14 * x4 * v + 31.96 * x4 - 6.868 * x2 * v + 0.4298 * x2 + 0.1191 * v - 0.00232;
  // 発色を戻す
  let l = lum(v); v = l + (pow(max(v, vec3f(0.0)), vec3f(look.grade.y)) - l) * look.grade.z;
  let mi = mat3x3f(1.19687900512017, -0.0528968517574562, -0.0529716355144438, -0.0980208811401368, 1.15190312990417, -0.0980434501171241, -0.0990297440797205, -0.0989611768448433, 1.15107367264116);
  return clamp(mi * v, vec3f(0.0), vec3f(1.0));
}
fn bicubic(uv: vec2f) -> vec3f {
  // Catmull-Rom 5タップ。積み上げた画が表示より小さいとき(高密度画面)の拡大で輪郭を保つ
  let s = vec2f(textureDimensions(srcT)); let p = uv * s; let b = floor(p - 0.5) + 0.5; let f = p - b;
  let w0 = f * (-0.5 + f * (1.0 - 0.5 * f)); let w1 = 1.0 + f * f * (-2.5 + 1.5 * f);
  let w2 = f * (0.5 + f * (2.0 - 1.5 * f)); let w3 = f * f * (-0.5 + 0.5 * f);
  let w12 = w1 + w2; let t0 = (b - 1.0) / s; let t3 = (b + 2.0) / s; let t12 = (b + w2 / w12) / s;
  var c = textureSampleLevel(srcT, lin, vec2f(t12.x, t12.y), 0.0).rgb * w12.x * w12.y;
  c += textureSampleLevel(srcT, lin, vec2f(t0.x, t12.y), 0.0).rgb * w0.x * w12.y;
  c += textureSampleLevel(srcT, lin, vec2f(t3.x, t12.y), 0.0).rgb * w3.x * w12.y;
  c += textureSampleLevel(srcT, lin, vec2f(t12.x, t0.y), 0.0).rgb * w12.x * w0.y;
  c += textureSampleLevel(srcT, lin, vec2f(t12.x, t3.y), 0.0).rgb * w12.x * w3.y;
  let w = w12.x * w12.y + w0.x * w12.y + w3.x * w12.y + w12.x * w0.y + w12.x * w3.y;
  return max(c / w, vec3f(0.0));
}
@fragment fn fs(@builtin(position) p: vec4f) -> @location(0) vec4f {
  let out = look.outRes.xy; let uv = p.xy / out;
  var c: vec3f;
  if (all(vec2f(textureDimensions(srcT)) == out)) { c = textureLoad(srcT, vec2i(p.xy), 0).rgb; } else { c = bicubic(uv); }
  let n = frame.misc.z;
  if (frame.lens.z > 0.5) {
    let f = uv * frame.res.xy - 0.5; let b = vec2i(floor(f)); let t = fract(f); let hi = vec2i(frame.res.xy) - 1;
    let a00 = textureLoad(accT, clamp(b, vec2i(0), hi), 0).rgb; let a10 = textureLoad(accT, clamp(b + vec2i(1, 0), vec2i(0), hi), 0).rgb;
    let a01 = textureLoad(accT, clamp(b + vec2i(0, 1), vec2i(0), hi), 0).rgb; let a11 = textureLoad(accT, clamp(b + vec2i(1, 1), vec2i(0), hi), 0).rgb;
    c = mix(c, mix(mix(a00, a10, t.x), mix(a01, a11, t.x), t.y), ramp(8.0, 72.0, n));
  }
  c = mix(c, textureSampleLevel(bloomT, lin, uv, 0.0).rgb, look.grade.w);
  c *= look.expo.x * look.expo.yzw;
  let q = uv - 0.5;
  c *= 1.0 - look.outRes.z * dot(q, q) * 1.6;
  var o = pow(agx(c), vec3f(1.0));
  let gr = (f32(pcg3(vec3u(vec2u(p.xy), 77u)).x) / 4294967296.0 - 0.5);
  o += gr * (look.outRes.w + 1.0 / 255.0);
  return vec4f(o, 1.0);
}
