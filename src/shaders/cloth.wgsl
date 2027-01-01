// タイツの布層: 筒状格子の XPBD。伸び(縦・横)・せん断・曲げと、足の距離場への接触・摩擦
@bind var<uniform> mo: Motion;
@bind var<uniform> look: Look;
@bind var<uniform> shape: Shape;
@bind var<storage, read> tab: array<f32>;
@bind var<storage, read> disp: array<vec4f>;
@bind var<storage, read> pose: array<FootPose, 2>;
@bind var<storage, read> poseCloth: array<FootPose, 2>;   // 1ステップ前の姿勢
@bind var<storage, read> srcC: array<vec4f>;
@bind var<storage, read_write> dstC: array<vec4f>;
@bind var<storage, read_write> restC: array<vec4f>;    // 自然長(縦, 横), 前回位置からの速度は保持しない
@bind var<storage, read_write> cloth: array<vec4f>;
@bind var<storage, read_write> clothK: array<vec4f>;   // 節点ごとに2つ: 接触面 (法線, 位置)、肌の上の留め位置

fn legWt(p: vec3f) -> f32 { return ramp(5.0, 9.0, p.y) * ramp(12.5, 9.5, p.z); }
fn fwd(P: FootPose, r: vec3f) -> vec3f {
  let w = legWt(r);
  return mix(bodyForward(P, r), qrot(P.legQ, r) + P.legP.xyz, w);
}
// 立ち姿で決めた布の点を、趾の曲げも含めて今の姿勢へ移す
fn worn(f: u32, r: vec3f) -> vec3f { return fwd(pose[f], toeTurn(f, r, toeRestAng(), toeNowAng(f))); }
fn ci(f: i32, t: i32, a: i32) -> i32 { return f * CN + clamp(t, 0, CT - 1) * CA + (a + CA) % CA; }

// 布の下地。解析的 SDF を直接評価するので、描画解像度に左右されない
fn hull(f: u32, p: vec3f) -> f32 { span = SPAN; taut = true; return footSDF(f, p).hull; }

@compute @workgroup_size(64)
fn init(@builtin(global_invocation_id) g: vec3u) {
  if (g.x >= u32(2 * CN)) { return; }
  let f = g.x / u32(CN); let k = i32(g.x) % CN; let t = k / CA; let a = k % CA;
  let tt = f32(t) / f32(CT - 1) * CLEN; let th = f32(a) / f32(CA) * TAU;
  // 軸から外へ進み、外包面に当たる半径を求める
  var r = 0.3; var lo = 0.0;
  for (var i = 0; i < 28; i++) {
    let d = hull(f, worn(f, sockPoint(tt, th, r)));
    if (d > -0.002) {
      // 距離が急に変わる趾の付け根では行き過ぎることがあるので、直前の内側の点との間を詰める
      if (d > 0.01) { var hi = r; for (var k = 0; k < 9; k++) { let m = 0.5 * (lo + hi); if (hull(f, worn(f, sockPoint(tt, th, m))) > 0.0) { hi = m; } else { lo = m; } } r = hi; }
      break;
    }
    lo = r; r += max(-d * 0.8, 0.01);
  }
  dstC[g.x] = vec4f(worn(f, sockPoint(tt, th, r + 0.02)), r);
}
fn flat(f: i32, t0: i32, a0: i32) -> vec3f {
  let t = clamp(t0, 0, CT - 1); let a = (a0 + CA) % CA;
  return fwd(pose[f], sockPoint(f32(t) / f32(CT - 1) * CLEN, f32(a) / f32(CA) * TAU, srcC[ci(f, t, a)].w + 0.02));
}
@compute @workgroup_size(64)
fn initRest(@builtin(global_invocation_id) g: vec3u) {
  if (g.x >= u32(2 * CN)) { return; }
  let f = i32(g.x / u32(CN)); let k = i32(g.x) % CN; let t = k / CA; let a = k % CA;
  // 趾が曲がった姿勢で履かせても、自然長は趾を伸ばした形で測る
  let x = flat(f, t, a);
  restC[g.x] = vec4f(distance(flat(f, t + 1, a), x), distance(flat(f, t, a + 1), x), 0.0, 0.0);
  cloth[g.x] = vec4f(0.0);
}
@compute @workgroup_size(64)
fn carry(@builtin(global_invocation_id) g: vec3u) {
  if (g.x >= u32(2 * CN)) { return; }
  let f = g.x / u32(CN); let x = srcC[g.x];
  // 足の動きに連れて運ぶ。残差は拘束と接触が吸収する
  let P0 = poseCloth[f]; let b = bodyLocal(P0, x.xyz); let l = legLocal(P0, x.xyz);
  let w = legWt(mix(b, l, step(9.0, l.y)));
  // 趾の上の布は、関節の曲がりにも連れて動かす
  var a0 = toeNowAng(f); let a1 = a0; for (var i = 0; i < 5; i++) { a0[i] = P0.toes[i].ang.xyz; }
  let r = toeTurn(f, b, a0, toeRestAng()); let bn = b + toeTurn(f, r, toeRestAng(), a1) - toeTurn(f, r, toeRestAng(), a0);
  var y = mix(bodyForward(pose[f], bn), qrot(pose[f].legQ, l) + pose[f].legP.xyz, w);
  if (any(y != y)) { y = x.xyz; }
  dstC[g.x] = vec4f(y, x.w);
}
fn plane(f: u32, x: vec3f) -> vec4f {
  let e = 0.05; let h = hull(f, x);
  let n = normalize(vec3f(hull(f, x + vec3f(e, 0.0, 0.0)), hull(f, x + vec3f(0.0, e, 0.0)), hull(f, x + vec3f(0.0, 0.0, e))) - h + 1e-6);
  return vec4f(n, dot(n, x) - h);
}
// 足との接触面を、運んだ後の位置で線形化する。1ステップの移動は小さいので反復中は使い回せる
@compute @workgroup_size(64)
fn contact(@builtin(global_invocation_id) g: vec3u) {
  if (g.x >= u32(2 * CN)) { return; }
  let f = g.x / u32(CN); let k = i32(g.x) % CN; let t = k / CA; let a = k % CA;
  let x = srcC[g.x].xyz; let anc = worn(f, sockPoint(f32(t) / f32(CT - 1) * CLEN, f32(a) / f32(CA) * TAU, srcC[g.x].w + 0.02));
  var pl = plane(f, x);
  // 速い動きで薄い趾の裏側へ抜けると、面の向きが留め位置と逆になる。そのときは留め位置の面で元の側へ押し戻す
  if (distance(x, anc) > 0.5) { let pa = plane(f, anc); if (dot(pa.xyz, pl.xyz) < 0.2) { pl = pa; } }
  clothK[g.x * 2u] = pl;
  clothK[g.x * 2u + 1u] = vec4f(anc, 0.0);
}
fn link(x: vec3f, j: i32, L: f32, k: f32, comp: f32) -> vec4f {
  let d = srcC[j].xyz - x; let l = max(length(d), 1e-4);
  let s = 1.0 - L / l;
  // 布は押しには弱い
  let kk = select(k, k * comp, s < 0.0);
  return vec4f(d * 0.5 * s * kk, kk);
}
@compute @workgroup_size(64)
fn solve(@builtin(global_invocation_id) g: vec3u) {
  if (g.x >= u32(2 * CN)) { return; }
  let f = i32(g.x / u32(CN)); let k = i32(g.x) % CN; let t = k / CA; let a = k % CA;
  let x = srcC[g.x].xyz; let R = restC[g.x];
  let st = look.texB[f].z;                       // 伸縮性: 高いほど自然長が短く、柔らかい
  let pu = mix(0.97, 0.86, st); let pv = mix(0.92, 0.70, st);
  var d = vec4f(0.0);
  if (t < CT - 1) { d += link(x, ci(f, t + 1, a), R.x * pu, 1.0, 0.25); }
  if (t > 0) { d += link(x, ci(f, t - 1, a), restC[ci(f, t - 1, a)].x * pu, 1.0, 0.25); }
  d += link(x, ci(f, t, a + 1), R.y * pv, 1.0, 0.25);
  d += link(x, ci(f, t, a - 1), restC[ci(f, t, a - 1)].y * pv, 1.0, 0.25);
  let dg = length(vec2f(R.x * pu, R.y * pv));
  if (t < CT - 1) { d += link(x, ci(f, t + 1, a + 1), dg, 0.3, 0.3); d += link(x, ci(f, t + 1, a - 1), dg, 0.3, 0.3); }
  if (t > 0) { d += link(x, ci(f, t - 1, a + 1), dg, 0.3, 0.3); d += link(x, ci(f, t - 1, a - 1), dg, 0.3, 0.3); }
  // 曲げ: 隣接中点へ寄せる
  if (t > 1 && t < CT - 2) { let m = (srcC[ci(f, t + 1, a)].xyz + srcC[ci(f, t - 1, a)].xyz) * 0.5 - x; d += vec4f(m * 0.25, 0.25); }
  { let m = (srcC[ci(f, t, a + 1)].xyz + srcC[ci(f, t, a - 1)].xyz) * 0.5 - x; d += vec4f(m * 0.12, 0.12); }
  // 静止摩擦: 肌の上の元の位置へ引き留める。摩擦が高いほど滑らない
  let anc = clothK[g.x * 2u + 1u].xyz;
  let ka = 0.25 + 1.6 * look.texB[f].w;
  d += vec4f((anc - x) * ka, ka);
  var dx = d.xyz / max(d.w, 1e-3) * 1.5;
  var y = x + dx;
  let pl = clothK[g.x * 2u]; let h = dot(pl.xyz, y) - pl.w;
  if (h < 0.015) {
    let n = pl.xyz;
    // 摩擦: 接線方向のすべりを肌との摩擦係数で抑える
    let tn = dx - n * dot(dx, n); y -= tn * sat(look.texB[f].w * 1.1);
    y += n * min(0.015 - h, 0.6);
  }
  if (t == 0) { y = anc; }
  dstC[g.x] = vec4f(y, srcC[g.x].w);
}
@compute @workgroup_size(64)
fn output(@builtin(global_invocation_id) g: vec3u) {
  if (g.x >= u32(2 * CN)) { return; }
  let f = i32(g.x / u32(CN)); let k = i32(g.x) % CN; let t = k / CA; let a = k % CA;
  let x = srcC[g.x].xyz; let R = restC[g.x]; let st = look.texB[f].z;
  let lu = 0.5 * (distance(srcC[ci(f, t + 1, a)].xyz, x) + distance(srcC[ci(f, t - 1, a)].xyz, x));
  let lv = 0.5 * (distance(srcC[ci(f, t, a + 1)].xyz, x) + distance(srcC[ci(f, t, a - 1)].xyz, x));
  let ru = 0.5 * (R.x + restC[ci(f, t - 1, a)].x); let rv = 0.5 * (R.y + restC[ci(f, t, a - 1)].y);
  // 静止立位の寸法を基準にした伸び。負なら布が余っている
  let su = select(lu / max(ru, 1e-3) - 1.0, 0.0, t == 0 || t >= CT - 2); let sv = lv / max(rv, 1e-3) - 1.0;
  let off = clamp(hull(u32(f), x), 0.0, 0.8);
  let o = vec4f(off, clamp(su, -0.6, 1.0), clamp(sv, -0.6, 1.0), max(-su, 0.0));
  cloth[g.x] = mix(cloth[g.x], o, 0.5);
}
