// 幾何情報を保つ à-trous フィルタ。履歴が溜まるほど弱める
struct AtrousP { step: f32, radius: f32, p1: f32, p2: f32 }
@bind var<uniform> frame: Frame;
@bind var<uniform> ap: AtrousP;
@bind var gA: texture_2d<f32>;
@bind var gN: texture_2d<f32>;
@bind var inD: texture_2d<f32>;
@bind var inS: texture_2d<f32>;
@bind var outD: texture_storage_2d<rgba16float, write>;
@bind var outS: texture_storage_2d<rgba16float, write>;

@compute @workgroup_size(8, 8)
fn main(@builtin(global_invocation_id) g: vec3u) {
  let res = vec2i(frame.res.xy); let px = vec2i(g.xy);
  if (any(px >= res)) { return; }
  let a = textureLoad(gA, px, 0); let n = textureLoad(gN, px, 0);
  let d0 = textureLoad(inD, px, 0); let s0 = textureLoad(inS, px, 0);
  if (a.y < 0.5) { textureStore(outD, px, d0); textureStore(outS, px, s0); return; }
  let len = d0.w;
  let str = sat(1.35 - len / 40.0);
  if (str <= 0.0 || (ap.step > 1.5 && len > 30.0)) { textureStore(outD, px, d0); textureStore(outS, px, s0); return; }
  var sd = d0.rgb; var ss = s0.rgb; var wd = 1.0; var ws = 1.0;
  let kr = array<f32, 3>(1.0, 0.66, 0.16);
  let ls = lum(s0.rgb);
  // 履歴の浅い画素(隠れていた肌が現れた直後など)では、飛び抜けた明るさも周りとならす
  let ks = mix(1.6, 0.35, sat((s0.w - 1.0) / 9.0));
  let R = i32(ap.radius);
  for (var j = -R; j <= R; j++) { for (var i = -R; i <= R; i++) {
    if (i == 0 && j == 0) { continue; }
    let q = px + vec2i(i, j) * i32(ap.step);
    if (any(q < vec2i(0)) || any(q >= res)) { continue; }
    let b = textureLoad(gA, q, 0);
    if (b.y != a.y) { continue; }
    let m = textureLoad(gN, q, 0);
    let k = kr[abs(i)] * kr[abs(j)];
    let wz = exp(-abs(b.x - a.x) / (0.006 * a.x * ap.step * 0.35 + 0.02));
    let nd = max(dot(m.xyz, n.xyz), 0.0);
    let w = k * wz * pow(nd, 24.0) * str;
    let dq = textureLoad(inD, q, 0).rgb; let sq2 = textureLoad(inS, q, 0).rgb;
    sd += dq * w; wd += w;
    let w2 = k * wz * pow(nd, mix(400.0, 60.0, n.w)) * str * exp(-abs(lum(sq2) - ls) / (ks * (ls + lum(sq2)) + 0.05));
    ss += sq2 * w2; ws += w2;
  } }
  textureStore(outD, px, vec4f(sd / wd, len)); textureStore(outS, px, vec4f(ss / ws, s0.w));
}
