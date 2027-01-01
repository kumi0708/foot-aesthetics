// 皮下散乱: Burley の正規化拡散プロファイルを、接平面上の円盤で重点的に標本化する
@bind var<uniform> frame: Frame;
@bind var gA: texture_2d<f32>;
@bind var gN: texture_2d<f32>;
@bind var gM: texture_2d<f32>;
@bind var inD: texture_2d<f32>;
@bind var outD: texture_storage_2d<rgba16float, write>;

fn prof(r: f32, d: vec3f) -> vec3f { return (exp(-r / d) + exp(-r / (3.0 * d))) / (8.0 * PI * d * max(r, 1e-3)); }

@compute @workgroup_size(8, 8)
fn main(@builtin(global_invocation_id) g: vec3u) {
  let res = vec2i(frame.res.xy); let px = vec2i(g.xy);
  if (any(px >= res)) { return; }
  let c = textureLoad(inD, px, 0);
  let a = textureLoad(gA, px, 0); let sss = textureLoad(gM, px, 0).z;
  let pxs = a.x * frame.camPos.w;
  if (sss < 0.03 || (a.y != 2.0 && a.y != 3.0) || pxs > 0.12) { textureStore(outD, px, c); return; }
  // 平均自由行程(cm)。赤が最も深く広がる
  let d = vec3f(0.115, 0.042, 0.022) * sss;
  let dm = d.x;
  let N = 16;
  let h = vec3f(pcg3(vec3u(g.xy, u32(frame.misc.x)))) / 4294967296.0;
  let n0 = textureLoad(gN, px, 0).xyz;
  var s = vec3f(0.0); var w = vec3f(0.0);
  for (var i = 0; i < N; i++) {
    let u = (f32(i) + h.x) / f32(N);
    // 混合指数分布から半径を選ぶ
    let uu = fract(u * 4.0); let r = select(-log(1.0 - uu * 0.995) * 3.0 * dm, -log(1.0 - uu * 0.995) * dm, u < 0.25);
    let th = TAU * (f32(i) * 0.61803399 + h.y);
    let q = px + vec2i(round(vec2f(cos(th), sin(th)) * r / pxs));
    if (any(q < vec2i(0)) || any(q >= res)) { continue; }
    let b = textureLoad(gA, q, 0);
    if (b.y != 2.0 && b.y != 3.0) { continue; }
    if (b.z != a.z) { continue; }
    let dz = b.x - a.x; let rr = sqrt(r * r + dz * dz);
    let pdf = (0.25 * exp(-r / dm) / dm + 0.25 * exp(-r / (3.0 * dm)) / dm) / (TAU * max(r, 1e-3));
    let nn = 0.35 + 0.65 * sat(dot(textureLoad(gN, q, 0).xyz, n0));
    let k = prof(max(rr, pxs * 0.5), d) / max(pdf, 1e-5) * nn;
    s += textureLoad(inD, q, 0).rgb * k; w += k;
  }
  let o = select(c.rgb, s / max(w, vec3f(1e-5)), w > vec3f(1e-4));
  textureStore(outD, px, vec4f(o, c.w));
}
