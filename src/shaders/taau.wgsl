// 時間方向の高解像化。毎フレーム少しずつずらして撮った内部解像度の標本を、動きに沿って表示解像度へ積み上げる
@bind var<uniform> frame: Frame;
@bind var srcT: texture_2d<f32>;
@bind var mvT: texture_2d<f32>;
@bind var hist: texture_2d<f32>;   // a = これまでに積んだ標本の重み
@bind var lin: sampler;
@bind var outC: texture_storage_2d<rgba16float, write>;

fn tm(c: vec3f) -> vec3f { return c / (1.0 + lum(c)); }
fn itm(c: vec3f) -> vec3f { return c / max(1.0 - lum(c), 1e-3); }
// Catmull-Rom 5タップ。動きに沿って読み直すたびに起きるぼけを抑える
fn history(uv: vec2f, s: vec2f) -> vec3f {
  let p = uv * s; let b = floor(p - 0.5) + 0.5; let f = p - b;
  let w0 = f * (-0.5 + f * (1.0 - 0.5 * f)); let w1 = 1.0 + f * f * (-2.5 + 1.5 * f);
  let w2 = f * (0.5 + f * (2.0 - 1.5 * f)); let w3 = f * f * (-0.5 + 0.5 * f);
  let w12 = w1 + w2; let t0 = (b - 1.0) / s; let t3 = (b + 2.0) / s; let t12 = (b + w2 / w12) / s;
  var c = textureSampleLevel(hist, lin, t12, 0.0).rgb * w12.x * w12.y;
  c += textureSampleLevel(hist, lin, vec2f(t0.x, t12.y), 0.0).rgb * w0.x * w12.y + textureSampleLevel(hist, lin, vec2f(t3.x, t12.y), 0.0).rgb * w3.x * w12.y;
  c += textureSampleLevel(hist, lin, vec2f(t12.x, t0.y), 0.0).rgb * w12.x * w0.y + textureSampleLevel(hist, lin, vec2f(t12.x, t3.y), 0.0).rgb * w12.x * w3.y;
  return max(c / (w12.x * w12.y + (w0.x + w3.x) * w12.y + w12.x * (w0.y + w3.y)), vec3f(0.0));
}

@compute @workgroup_size(8, 8)
fn main(@builtin(global_invocation_id) g: vec3u) {
  let s = vec2f(textureDimensions(outC)); if (any(vec2f(g.xy) >= s)) { return; }
  let res = vec2i(frame.res.xy); let uv = (vec2f(g.xy) + 0.5) / s; let ratio = s.x * frame.res.z;
  // 内部画素 q の標本は q + 0.5 + jitter の位置で撮られている
  let pi = uv * frame.res.xy - frame.jitter.xy; let b = vec2i(floor(pi));
  var cs: array<vec3f, 9>; var l: array<f32, 9>;
  for (var i = 0; i < 9; i++) { cs[i] = tm(textureLoad(srcT, clamp(b + vec2i(i % 3, i / 3) - 1, vec2i(0), res - 1), 0).rgb); l[i] = lum(cs[i]); }
  // 明るさの勾配から輪郭の向きを求め、沿う向きには広く、横切る向きには狭く読む。1枚だけでも階段が目立たない
  let gr = vec2f(l[2] + 2.0 * l[5] + l[8] - l[0] - 2.0 * l[3] - l[6], l[6] + 2.0 * l[7] + l[8] - l[0] - 2.0 * l[1] - l[2]);
  let gl = length(gr); let e = gr / max(gl, 1e-4); let edge = sat(gl * 2.5 - 0.15);
  let ka = mix(1.8, 2.6, edge); let kt = mix(1.8, 0.25, edge);
  var m1 = vec3f(0.0); var m2 = vec3f(0.0); var mw = 0.0; var wide = vec3f(0.0); var ww = 0.0; var near = vec3f(0.0); var wn = 0.0;
  for (var i = 0; i < 9; i++) {
    let c = cs[i]; let d = vec2f(b + vec2i(i % 3, i / 3) - 1) + 0.5 - pi; let d2 = dot(d, d);
    // 範囲は画素の中心に近い標本を重く見て測る。輪郭の外側まで肌の色を許すと、脚の動きに遅れたはみ出しが残る
    let mk = exp(-d2); m1 += c * mk; m2 += c * c * mk; mw += mk;
    let da = dot(d, e); let k = exp(-da * da * ka - (d2 - da * da) * kt); wide += c * k; ww += k;
    // 表示画素のすぐ近くで撮れた標本だけを、細部として積む
    let n = exp(-d2 * ratio * ratio * 1.1); near += c * n; wn += n;
  }
  m1 /= mw; let sg = sqrt(max(m2 / mw - m1 * m1, vec3f(0.0))); wide /= ww;
  let mv = textureLoad(mvT, clamp(b, vec2i(0), res - 1), 0).xy; let hu = uv + mv;
  var o = wide; var W = 0.3;
  if (frame.camR.w > 0.5 && all(hu > vec2f(0.0)) && all(hu < vec2f(1.0))) {
    let mo = sat(length(mv * s) * 2.0);
    var h: vec3f; if (mo > 0.01) { h = history(hu, s); } else { h = textureSampleLevel(hist, lin, hu, 0.0).rgb; }
    h = tm(h); let k = mix(2.5, 0.7, mo); let hc = clamp(h, m1 - sg * k, m1 + sg * k);
    if (frame.misc.w < 5.0) { o = mix(hc, wide, 0.3); }   // 設定を変えた直後は、前の材質を早く入れ替える
    else {
      // 近傍から大きく外れた履歴は、隠れていた面が現れた印なので積み直す
      W = min(textureSampleLevel(hist, lin, hu, 0.0).a, mix(7.0, mix(2.5, 1.5, edge), mo)) * (1.0 - 0.85 * sat(lum(abs(h - hc)) * 6.0));
      let wf = mix(0.35 * exp(-W) + 0.02, 1.0, edge * mo);
      o = (hc * W + near + wide * wf) / (W + wn + wf); W += wn + wf;
    }
  }
  textureStore(outC, g.xy, vec4f(itm(o), W));
}
