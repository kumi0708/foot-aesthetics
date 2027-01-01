// 直接光: 矩形面光源の拡散・鏡面と、薄い部位の皮下透過。
// 間接光と一つのシェーダーにまとめると、同時に走れる画素が減って遅くなるため分けている
// 3つの値は時間方向に別々の無理数で進める。同じ幅で進めると、灯の選択と灯の上の位置が画素ごとに固定の組になり、半影に消えない縞が残る
fn ign(p: vec2f) -> f32 { return fract(52.9829189 * fract(dot(p, vec2f(0.06711056, 0.00583715)))); }
fn spread(px: vec2f, n: f32) -> vec3f {
  let k = n - 1024.0 * floor(n / 1024.0);
  // 何百枚も重ねる静止画では、画素どうしの並びは要らない。起点をばらして模様を作らない
  let o = select(hash3(vec3i(vec2i(px), 7)), vec3f(ign(px), ign(px.yx + 17.0), ign(px + 41.0)), FAST);
  return fract(o + floor(k) * vec3f(0.8191725, 0.6710436, 0.5497005));
}
@compute @workgroup_size(8, 8)
fn main(@builtin(global_invocation_id) g0: vec3u) {
  let g = g0 + vec3u(0u, u32(frame.strip.x), 0u);   // 静止画では画面を横の帯に分けて計算する
  let res = vec2u(frame.res.xy);
  if (any(g.xy >= res)) { return; }
  let a = textureLoad(gA, g.xy, 0); let id = u32(a.y);
  if (id == 0u) { textureStore(diffOut, g.xy, vec4f(0.0)); textureStore(specOut, g.xy, vec4f(0.0)); return; }
  seed = vec3u(g.xy, u32(frame.misc.x) * 64u);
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
  let eps = 0.02 + 0.0006 * a.x;
  let o = p + n * eps;
  var D = vec3f(0.0); var S = vec3f(0.0);
  let mirror = rough < 0.2 && metal > 0.5;
  let isSkin = id == 2u;
  // 繊維の異方性反射(周方向に走る糸)
  let cover = gk.z; var T = vec3f(1.0, 0.0, 0.0); var fib = 0.0;
  if (cover > 0.0) { let B2 = basis(gn.xyz); let an = (fract(gk.w) - 0.5) / 0.98 * TAU; T = B2[0] * cos(an) + B2[1] * sin(an); fib = floor(gk.w) / 32.0; }
  if (HAS_JEWEL && id == 6u) { textureStore(diffOut, g.xy, vec4f(0.0)); textureStore(specOut, g.xy, vec4f(0.0)); return; }
  // --- 面光源 ---
  // 動作中は、寄与の見積もりに比例した確率で1灯だけを選び、確率で割って偏りをなくす
  // 隣り合う画素で値が均等に散る並び。少ない標本でも、後段のフィルターで斑にならない
  let even = spread(vec2f(g.xy), frame.misc.x);
  var lw = array<f32, 4>(1.0, 1.0, 1.0, 1.0); var pick = 9u; var inv = 1.0;
  if (FAST) {
    var sum = 0.0;
    for (var i = 0u; i < NL; i++) {
      let r = rect(i); let l = r.c - p; let d2 = dot(l, l); let w = l / sqrt(d2);
      // 鏡面の見積もりも加える。拡散だけで選ぶと、輪郭を光らせる灯がまれにしか選ばれず、白い粒になる。灯の広がりは粗さへ足しておく
      let wl = dot(n, w); let h = normalize(w + v); let aw = min(al + 0.25 * sqrt(r.area / d2), 1.0);
      let gl = PI * sat(wl + 0.1) * ggxD(aw, sat(dot(n, h))) * ggxV(aw, nv, max(wl, 0.05)) * lum(fres(f0, sat(dot(w, h))));
      lw[i] = select(lum(r.col) * r.area / d2 * sat(-dot(w, r.n)) * (sat(wl + 0.12) + 0.03 + 0.25 * step(0.05, gm.z) + min(gl, 8.0)), 0.0, r.area < 1.0); sum += lw[i];
    }
    var x = even.x * sum; for (var i = 0u; i < NL; i++) { if (lw[i] > 0.0) { pick = i; if (x < lw[i]) { break; } } x -= lw[i]; }
    if (pick < 4u) { inv = sum / max(lw[pick], 1e-6); }
  }
  for (var i = 0u; i < NL; i++) {
    if (FAST && i != pick) { continue; }
    var r = rect(i); if (r.area < 1.0) { continue; } r.col *= inv;
    let u = fract(even.yz + f32(i) * 0.37) * 2.0 - 1.0;
    let lp = r.c + r.u * u.x + r.v * u.y;
    let lv = lp - p; let d2 = dot(lv, lv); let ld = sqrt(d2); let l = lv / ld;
    let cl = -dot(l, r.n); if (cl <= 0.0) { continue; }
    let E = r.col * boxFall(u) * cl * r.area / max(d2, 1.0);
    let nl = dot(n, l);
    if (nl > 0.0) {
      let vis = shadow(o, l, ld, true);
      if (vis > 0.0) {
        D += E * nl / PI;
        if (!mirror) {
          let h = normalize(l + v); let nh = sat(dot(n, h)); let lh = sat(dot(l, h));
          var s = ggxD(al, nh) * ggxV(al, nv, nl) * fres(f0, lh);
          if (isSkin) {
            // 皮脂の薄い層による二つめの鏡面ローブ
            let a2 = al * 0.32; s = s * 0.72 + 0.28 * ggxD(a2, nh) * ggxV(a2, nv, nl) * fres(f0, lh);
          }
          if (cover > 0.0) {
            s *= 1.0 - 0.88 * cover;   // 糸の束は、滑らかな面のような縁の強い反射を持たない
            let th = dot(T, h); let k = 1.0 / max(al, 0.02);
            let ks = pow(sqrt(max(1.0 - th * th, 0.0)), k * 3.0) * (k * 0.17 + 0.25) * pow(nh, 3.0);
            s += fib * ks * (vec3f(0.046, 0.054, 0.067) + sqrt(gc.rgb) * 0.05) * (0.5 + 0.7 * pow(1.0 - lh, 2.0)) * ramp(0.04, 0.42, nv);   // 輪郭では層が厚く見え、つやより濃さが勝つ
          }
          // 遠い床の光沢は、照明の形や光の粒として見えないように消す
          S += min(E * nl * s, inv * vec3f(mix(select(24.0, 9.0, isSkin), 5.0, sat(cover * 3.0)))) * select(1.0, ramp(52.0, 26.0, length(p.xz - vec2f(0.0, 10.0))), id == 1u);
        }
      }
    }
    // --- 薄い部位の透過(趾・踵の縁) ---
    if (gm.z > 0.05 && nl < 0.35 && id != 1u) {
      let q0 = toFoot(f, p - n * 0.06); let ql = dirToFoot(f, l);
      var th = 0.0; var t = 0.05;
      for (var k = 0; k < 10; k++) {
        let dd = volD(f, q0 + ql * t).x;
        if (dd > 0.0) { break; }
        t += max(-dd, 0.08); th = t;
        if (th > 2.6) { break; }
      }
      if (th < 2.6) {
        let ex = hitN(f, q0 + ql * t);
        let ce = sat(dot(ex, ql) * 0.8 + 0.2);
        if (shadow(p + l * (t * frame.footS[f].x + 0.12), l, ld, false) > 0.0) {
          let sg = vec3f(0.42, 0.135, 0.075) * gm.z;
          let x = th / sg;
          let tr = 0.25 * (exp(-x) + 3.0 * exp(-x / 3.0));
          D += E / PI * tr * ce * sat(0.35 - nl) * 1.2;
        }
      }
    }
  }
  if (id == 4u && cover == 0.0 && gk.w > 0.0) { D += D * gk.w * pow(1.0 - nv, 3.0) * 1.2; }
  textureStore(diffOut, g.xy, vec4f(D, 1.0));
  textureStore(specOut, g.xy, vec4f(S, 1.0));
}
