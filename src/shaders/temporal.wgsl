// 拡散・鏡面それぞれの時間蓄積。動きベクトルで追従し、形状が合わない履歴は捨てる
@bind var<uniform> frame: Frame;
@bind var gA: texture_2d<f32>;
@bind var gN: texture_2d<f32>;
@bind var gM: texture_2d<f32>;
@bind var gAp: texture_2d<f32>;
@bind var gNp: texture_2d<f32>;
@bind var curD: texture_2d<f32>;
@bind var curS: texture_2d<f32>;
@bind var hisD: texture_2d<f32>;
@bind var hisS: texture_2d<f32>;
@bind var outD: texture_storage_2d<rgba16float, write>;
@bind var outS: texture_storage_2d<rgba16float, write>;

@compute @workgroup_size(8, 8)
fn main(@builtin(global_invocation_id) g: vec3u) {
  let res = vec2i(frame.res.xy); let px = vec2i(g.xy);
  if (any(px >= res)) { return; }
  let a = textureLoad(gA, px, 0); let n = textureLoad(gN, px, 0);
  let cd = textureLoad(curD, px, 0).rgb; let cs = textureLoad(curS, px, 0).rgb;
  if (a.y < 0.5) { textureStore(outD, px, vec4f(0.0)); textureStore(outS, px, vec4f(0.0)); return; }
  let mv = textureLoad(gM, px, 0).xy;
  let pp = vec2f(px) + mv * frame.res.xy;
  let b = floor(pp); let f = pp - b;
  var sd = vec4f(0.0); var ss = vec4f(0.0); var w = 0.0;
  for (var j = 0; j < 2; j++) { for (var i = 0; i < 2; i++) {
    let q = vec2i(b) + vec2i(i, j);
    if (any(q < vec2i(0)) || any(q >= res)) { continue; }
    let pa = textureLoad(gAp, q, 0);
    if (pa.y != a.y || abs(pa.x - a.x) > 0.02 * a.x + 0.3) { continue; }
    if (dot(textureLoad(gNp, q, 0).xyz, n.xyz) < 0.7) { continue; }
    let k = (select(1.0 - f.x, f.x, i == 1)) * (select(1.0 - f.y, f.y, j == 1));
    sd += textureLoad(hisD, q, 0) * k; ss += textureLoad(hisS, q, 0) * k; w += k;
  } }
  // 床の映り込みは床の模様と一緒には流れない。視点だけで決まる位置から履歴を読む
  var fresh = cs; let refl = a.y == 1.0 && frame.jitter.z > 0.5; var moveS = length(mv * frame.res.xy);
  if (refl) {
    let ndc = ((vec2f(px) + 0.5) * frame.res.zw) * vec2f(2.0, -2.0) + vec2f(-1.0, 1.0); let e = frame.invViewProj * vec4f(ndc, 1.0, 1.0);
    let c = frame.prevViewProj * vec4f(frame.camPos.xyz + normalize(e.xyz / e.w - frame.camPos.xyz) * a.x, 1.0); let was = (c.xy / c.w - vec2f(-1.0, 1.0)) * vec2f(0.5, -0.5) * frame.res.xy - 0.5;
    moveS = length(was - vec2f(px)); let q = vec2i(round(was)); var hs = vec4f(cs, 1.0);
    if (all(q >= vec2i(0)) && all(q < res) && textureLoad(gAp, q, 0).y == 1.0) { hs = textureLoad(hisS, q, 0); }
    ss = hs * w; if (w <= 0.05) { fresh = mix(hs.rgb, cs, 0.15); }
  }
  var len = 1.0; var od = cd; var os = fresh;
  if (w > 0.05) {
    sd /= w; ss /= w;
    len = min(sd.w + 1.0, frame.misc.w);
    // 鏡面は視点依存なので、動いている間だけ履歴を近傍の範囲へ抑える
    var m1 = vec3f(0.0); var m2 = vec3f(0.0);
    // 同じ面の画素だけで範囲を測る。背景の黒を混ぜると、輪郭のつやだけ履歴が削られて粒とぎざつきになる
    let R = select(1, 2, frame.jitter.z > 0.5); var nn = 0.0;
    for (var j = -R; j <= R; j++) { for (var i = -R; i <= R; i++) {
      let q = clamp(px + vec2i(i, j), vec2i(0), res - 1); let b = textureLoad(gA, q, 0); if (b.y != a.y || b.z != a.z) { continue; }
      let c = textureLoad(curS, q, 0).rgb; m1 += c; m2 += c * c; nn += 1.0;
    } }
    m1 /= nn; let sg = sqrt(max(m2 / nn - m1 * m1, vec3f(0.0)));
    let mvl = moveS;
    // 設定や体型を変えた直後は、前の輪郭の強い光が残らないよう同じ範囲へ抑える
    let k = select(mix(select(100.0, 1.6, frame.misc.w < 5.0), 1.6, sat(mvl * 0.5)), 2.2, refl);
    let hs = clamp(ss.rgb, m1 - sg * k - 0.01, m1 + sg * k + 0.01);
    // 動作中は影の移動に追従できるよう、履歴が現在の近傍から離れすぎたら短縮する
    if (frame.jitter.z > 0.5) {
      var a1 = 0.0; var a2 = 0.0; var an = 0.0;
      for (var j = -2; j <= 2; j++) { for (var i = -2; i <= 2; i++) {
        let q = clamp(px + vec2i(i, j) * 2, vec2i(0), res - 1); if (textureLoad(gA, q, 0).y != a.y) { continue; }
        let l = lum(textureLoad(curD, q, 0).rgb); a1 += l; a2 += l * l; an += 1.0;
      } }
      a1 /= an; let sd1 = sqrt(max(a2 / an - a1 * a1, 0.0)) / sqrt(an);
      let dev = abs(lum(sd.rgb) - a1) / (sd1 * 3.0 + 0.04 * a1 + 1e-3);
      len = min(len, mix(10.0, 2.5, sat(dev - 1.0)));
    }
    od = mix(sd.rgb, cd, 1.0 / len);
    os = mix(hs, cs, 1.0 / min(len, mix(frame.misc.w, 14.0, sat(mvl))));
  }
  textureStore(outD, px, vec4f(od, len)); textureStore(outS, px, vec4f(os, len));
}
