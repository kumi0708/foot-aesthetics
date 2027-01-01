// 間接光と映り込み: 1バウンスの拡散、クリアコートと金属の反射、宝石の内部追跡。直接光の結果に加えて書き出す
@bind var dirD: texture_2d<f32>;
@bind var dirS: texture_2d<f32>;

@compute @workgroup_size(8, 8)
fn main(@builtin(global_invocation_id) g0: vec3u) {
  let g = g0 + vec3u(0u, u32(frame.strip.x), 0u);   // 静止画では画面を横の帯に分けて計算する
  let res = vec2u(frame.res.xy);
  if (any(g.xy >= res)) { return; }
  let a = textureLoad(gA, g.xy, 0); let id = u32(a.y);
  if (id == 0u) { textureStore(diffOut, g.xy, vec4f(0.0)); textureStore(specOut, g.xy, vec4f(0.0)); return; }
  seed = vec3u(g.xy, u32(frame.misc.x) * 64u + 32u);
  let ndc = ((vec2f(g.xy) + 0.5 + frame.jitter.xy) * frame.res.zw) * vec2f(2.0, -2.0) + vec2f(-1.0, 1.0);
  let e = frame.invViewProj * vec4f(ndc, 1.0, 1.0);
  let rd = normalize(e.xyz / e.w - frame.camPos.xyz);
  let gn = textureLoad(gN, g.xy, 0); let gc = textureLoad(gC, g.xy, 0); let gm = textureLoad(gM, g.xy, 0); let gk = textureLoad(gK, g.xy, 0);
  let p = frame.camPos.xyz + rd * a.x;
  let v = -rd;
  var n = gn.xyz; let nv0 = dot(n, v);
  if (nv0 < 0.02) { n = normalize(n + v * (0.02 - nv0)); }
  let nv = max(dot(n, v), 0.02);
  let rough = gn.w; let al = max(rough * rough, 0.002); let metal = gc.w; let f = u32(a.z);
  let dielectric = select(0.04, 0.028, id == 2u) * gm.w;
  let f0 = mix(vec3f(dielectric), gc.rgb, metal);
  let coat = gk.x; let coatA = max(sq(gk.y), 0.0006);
  let eps = 0.02 + 0.0006 * a.x;
  let o = p + n * eps;
  var D = textureLoad(dirD, g.xy, 0).rgb; var S = textureLoad(dirS, g.xy, 0).rgb;
  let mirror = rough < 0.2 && metal > 0.5;
  if (HAS_JEWEL && id == 6u) {
    // 宝石: 拡散を持たず、内部追跡の結果だけを返す
    let q = toFoot(f, p); let part = u32(gk.w); let G = jewelD(f, part, q, true); let tint = max(gc.rgb, vec3f(0.02));
    textureStore(diffOut, g.xy, vec4f(0.0, 0.0, 0.0, 1.0));
    if (G.mat != 1.0) { textureStore(specOut, g.xy, vec4f(envL(n) * 0.5, 1.0)); return; }
    let C = min(gemShade(f, G, tint, q, dirToFoot(f, gn.xyz), dirToFoot(f, rd)), vec3f(30.0));
    textureStore(specOut, g.xy, vec4f(select(vec3f(0.0), C, C == C), 1.0)); return;
  }
  let coatF = 0.04 + 0.96 * pow(1.0 - nv, 5.0);

  // --- 間接光 ---
  {
    let u = rnd2(); let r = sqrt(u.x); let ph = u.y * TAU;
    let d = basis(n) * vec3f(r * cos(ph), r * sin(ph), sqrt(max(1.0 - u.x, 0.0)));
    let h = trace(o, d, 60.0, !FAST);
    var L = envL(d);
    if (h.id != 0u) { L = shadeHit(h, o, d); }
    D += min(L, vec3f(8.0));
    if (!mirror) {
      let rf = reflect(-v, n);
      let amb = select(envL(normalize(mix(rf, n, al))), L * 0.8, h.id != 0u);
      S += amb * envBRDF(f0, rough, nv);
    }
  }
  // --- 鏡面: クリアコートまたは金属 ---
  if (coat > 0.001 || mirror) {
    let aa = select(coatA, al, mirror && coat < 0.001);
    let b = basis(n); let lv = transpose(b) * v;
    let h = b * vndf(lv, aa, rnd2());
    let d = reflect(-v, h);
    if (dot(d, n) > 0.0) {
      let hit = trace(o, d, 90.0, true);
      let soft = FAST && id == 1u; var L = envL(d);
      // 足から離れた床に照明器具の四角い形が写り込まないよう、遠い所では照明の映り込みを消す
      let near = select(1.0, ramp(52.0, 26.0, length(p.xz - vec2f(0.0, 10.0))), id == 1u);
      if (soft) { L += min(lightsSoft(o, reflect(-v, n), 1.3 * aa), vec3f(40.0)) * near; } else { L += lightsSeen(o, d) * near; }
      if (hit.id != 0u) { L = shadeHit(hit, o, d); }
      L = min(L, vec3f(40.0));
      let F = select(vec3f((0.04 + 0.96 * pow(sat(1.0 - dot(v, h)), 5.0)) * coat), fres(f0, dot(v, h)), mirror && coat < 0.001);
      S = S * max(1.0 - coat * coatF, 0.0) + L * F;
      if (mirror && coat >= 0.001) { S += L * f0; }
    } 
  }
  D *= max(1.0 - coat * coatF, 0.0);
  D = select(vec3f(0.0), D, D == D); S = select(vec3f(0.0), S, S == S);
  textureStore(diffOut, g.xy, vec4f(D, 1.0));
  textureStore(specOut, g.xy, vec4f(S, 1.0));
}
