// 材質の評価。見えている面の法線・色・光沢・動きを G-buffer に書く
@bind var<uniform> frame: Frame;
@bind var<uniform> shape: Shape;
@bind var<uniform> look: Look;
@bind var<storage, read> tab: array<f32>;
@bind var<storage, read> disp: array<vec4f>;
@bind var<storage, read> pose: array<FootPose, 2>;
@bind var<storage, read> posePrev: array<FootPose, 2>;
@bind var<storage, read> cloth: array<vec4f>;
@bind var coarseT: texture_3d<f32>;
@bind var fineT: texture_3d<f32>;
@bind var<storage, read> shoeP: array<ShoePose, 2>;
@bind var<storage, read> jewel: array<vec4f>;
@bind var<storage, read> shoePrev: array<ShoePose, 2>;
@bind var shoeT: texture_3d<f32>;
@bind var shoeC: texture_3d<f32>;
@bind var lin: sampler;
@bind var visT: texture_2d<f32>;
@bind var gA: texture_storage_2d<rgba32float, write>;  // t, id, 足, 透過厚
@bind var gN: texture_storage_2d<rgba16float, write>;  // 法線, 粗さ
@bind var gC: texture_storage_2d<rgba16float, write>;  // アルベド, 金属度
@bind var gM: texture_storage_2d<rgba16float, write>;  // 動き, SSS, スペキュラ強度
@bind var gK: texture_storage_2d<rgba16float, write>;  // コート強度, コート粗さ, 布被覆率, 異方性

// 光沢面の法線は 64 点の三次補間で求める。薄板は木型と切り取り線の勾配から合成する
fn shoeGrad(f: u32, q: vec3f) -> vec3f {
  let u = (q - SHOE0) / SVOX - 0.5; let b = floor(u); let t = u - b;
  let wx = bsw(t.x); let wy = bsw(t.y); let wz = bsw(t.z); let dx = bswd(t.x); let dy = bswd(t.y); let dz = bswd(t.z);
  var gx = vec3f(0.0); var gy = vec3f(0.0); var gz = vec3f(0.0); var v0 = vec3f(0.0);
  let hi = vec3i(i32(SNX), i32(SNY), i32(SNZ)) - 1;
  for (var k = 0; k < 4; k++) { for (var j = 0; j < 4; j++) { var a = vec3f(0.0); var ad = vec3f(0.0);
    for (var i = 0; i < 4; i++) { let c = clamp(vec3i(b) + vec3i(i, j, k) - 1, vec3i(0), hi); let v = textureLoad(shoeT, vec3i(c.x + i32(f * SNX), c.yz), 0).xyz; a += wx[i] * v; ad += dx[i] * v; }
    gx += ad * wy[j] * wz[k]; gy += a * dy[j] * wz[k]; gz += a * wy[j] * dz[k]; v0 += a * wy[j] * wz[k]; } }
  let gs = vec3f(gx.x, gy.x, gz.x); let gl = vec3f(gx.y, gy.y, gz.y); let gc = vec3f(gx.z, gy.z, gz.z);
  let thick = look.shoeB[f].x == 6.0; let tk = select(0.075, 0.16, thick);
  if (v0.x < shoeSheet(v0.y, v0.z, thick)) { return gs; }
  let c = v0.y - 0.10 - tk * 0.5; let low = volCut > v0.z; let w = ramp(-0.05, 0.05, max(v0.z, volCut) - (abs(c) - tk));
  return mix(normalize(gl + 1e-6) * sign(c), select(normalize(gc + 1e-6), vec3f(0.0, 1.0, 0.0), low), w);
}

// 長いブーツの筒の面。法線と模様は、ひざと足首を伸ばした靴の座標で求め、最後に今の姿勢へ回す
struct BootS { n: vec3f, m: ShoeSurf }
fn bootShade(f: u32, h: vec3f, px: f32) -> BootS {
  let S = shoeP[f]; let P = pose[f]; let l = shaftOf(f, h); let st = kneeStraight(shaftKnee(f), l); let B = bootField(f, h, l); let sl = B.q;
  let rq = qmul(S.lq, S.sq); let q = qrot(rq, sl) + qrot(S.lq, S.sp.xyz) + S.lp.xyz;
  var n: vec3f; var reg = 0.0;
  if (B.lace <= B.d + 1e-5) {
    let e = 0.03; let top = S.lp.w + S.b.y; let x = vec3f(e, 0.0, 0.0);
    // ひもの丸みは、面に沿う向きと外向きの二つで決まる
    let out = qrot(rq, normalize(legGradS(sl, 1u).xyz)); let c = laceD(q, B.last, top);
    n = normalize(vec3f(laceD(q + x.xyy, B.last, top) - c, laceD(q + x.yxy, B.last, top) - c, laceD(q + x.yyx, B.last, top) - c) + out * (laceD(q, B.last + e, top) - c) + 1e-6); reg = 5.0;
  } else {
    let e = 0.07; let k = look.shoeB[f].x; let E = look.shoeD[f].y; let D = vec3f(e, 0.0, 0.0);
    let c0 = bootRaw(f, sl) - textureSampleLevel(legT, lin, (sl - LEG0) / LEXT, 0.0).y;
    let ge = vec3f(extra(f, sl + D.xyy) - c0, extra(f, sl + D.yxy) - c0, extra(f, sl + D.yyx) - c0) / e;
    n = qrot(rq, normalize(legGradS(sl, 1u).xyz + ge));
    if (l.y < BLB + 1.6 && S.z.x <= 0.0) { let s = shoeLocal(S, h); if (shoeIn(s)) { n = normalize(mix(shoeGrad(f, s) * sign(B.last - 0.1375), n, ramp(BLB + 0.1, BLB + 1.5, l.y))); } }
    let c = B.last - 0.1375; if (c < -0.03) { reg = 1.0; }
    n = normalize(mix(n * sign(c), vec3f(0.0, 1.0, 0.0), ramp(-0.05, 0.05, B.cut - (abs(c) - 0.075))));
  }
  bootL = sl; bootOn = true; let m = shoeSurface(f, ShoeR(reg, B.cut), q, n, px);
  // ひざ裏に寄る横じわ。曲げるほど深い
  let lf = legFit(sl, shaftKnee(f).x).y * ramp(38.0, 42.0, sl.y); let wv = vnoised(vec3f(atan2(sl.z - KZ, sl.x) * 1.4, sl.y * 0.5, 4.0)).w;
  var gr = m.grad; gr.y += lf * (0.10 + 0.25 * shaftKnee(f).x) * cos(sl.y * 3.3 + wv * 4.5) * ramp(-0.5, 0.4, wv + 0.2);
  n = normalize(n - (gr - n * dot(gr, n)));
  let t = qrot(qinv(rq), n); let c = cos(B.turn); let s = sin(B.turn);   // 開いた分だけ、面の向きを戻す
  var nf = normalize(qrot(S.sq, kneeTurn(shaftKnee(f), st, vec3f(t.x * c - t.z * s, t.y, t.x * s + t.z * c))));
  let raw = bootRaw(f, sl); if (reg == 0.0 && bootTouch(f, l, raw)) { let g = rivalGrad(f, l, 1u); nf = normalize(touchGrad(f, sl.y, raw, nf, g.w, g.xyz).xyz); }
  return BootS(nf, m);
}
fn extra(f: u32, q: vec3f) -> f32 { return bootRaw(f, q) - textureSampleLevel(legT, lin, (q - LEG0) / LEXT, 0.0).y; }
// 脚について動く革の、前フレームの位置
fn bootPrev(f: u32, h: vec3f) -> vec3f {
  var l = kneeStraight(shaftKnee(f), shaftOf(f, h)); let Q = shoePrev[f]; if (SHOE_OPEN && shoeP[f].z.x > 0.0) { l = enroll(Q.z, unroll(shoeP[f].z, shoeP[f].b.w, l).p); }
  return qrot(Q.sq, kneeBent(vec2f(posePrev[f].knee.x, posePrev[f].touch.x) * (1.0 - Q.z.z), l)) + Q.sp.xyz;
}

// --- 接地の影 ---
// 床や座面が、足や脚にどれだけふさがれているか。光の粒から作る影は、動作中は後段でならされて、触れている所の細く濃い影が消える。
// 近さから直接求めると、粒もぼけもなく、足の重さが床に載って見える
fn boxed(q: vec3f, lo: vec3f, hi: vec3f) -> vec4f { let c = clamp(q, lo, hi); return vec4f(c, length(q - c)); }
fn bodyNear(f: u32, w: vec3f) -> f32 {
  let p = toFoot(f, w); let lo = pose[f].vol.xyz; let b = boxed(p, lo + 0.3, lo + VEXT - 0.3); let l = legOf(f, p); let e = seamTilt(f); let c0 = legOf(f, b.xyz); var d = 1e3;
  // 足の距離場は継ぎ目より下だけが正しい。上は脚の距離場で測る
  if (max(l.y - e * (9.0 - l.z), c0.y - e * (9.0 - c0.z)) < LCUT) { d = max(footD(f, b.xyz).x, 0.0) + b.w; }
  if (pose[f].knee.w > 0.0 && l.y > LCUT - 1.0) { d = min(d, legRaw(f, l, false)); }
  let S = shoeP[f]; if (HAS_SHOE && S.a.y > 0.5) { let c = boxed(shoeLocal(S, p), SHOE0 + 0.2, SHOE0 + SEXT - 0.2); d = min(d, max(shoeFar(f, c.xyz), 0.0) + c.w); }
  return d * frame.footS[f].x;
}
fn grounding(p: vec3f, n: vec3f) -> f32 {
  var o = 1.0;
  for (var f = 0u; f < 2u; f++) {
    let d1 = bodyNear(f, p + n * 1.4); if (d1 > 7.0) { continue; }
    let a = 0.34 * (1.0 - sat(bodyNear(f, p + n * 0.45) / 0.45)) + 0.30 * (1.0 - sat(d1 / 1.4)) + 0.22 * (1.0 - sat(bodyNear(f, p + n * 3.2) / 3.2)) + 0.14 * (1.0 - sat(bodyNear(f, p + n * 6.5) / 6.5));
    o *= 1.0 - 0.72 * a;
  }
  return o;
}
fn prevPos(f: u32, p: vec3f, si: SkinInfo) -> vec3f {
  // 同じ静止点が前フレームでどこにあったかを一次近似で求める
  let P = pose[f]; let Q = posePrev[f];
  if (si.legW > 0.5) { return qrot(Q.legQ, kneeBent(vec2f(Q.knee.x, Q.touch.x), si.l)) + Q.legP.xyz; }
  var b = si.b;
  if (si.toe >= 0) {
    let q2 = toeLocal(Q.toes[si.toe], b);
    let d = si.q - q2; let c = cos(si.pitch); let s = sin(si.pitch);
    b += vec3f(d.x, d.y * c + d.z * s, -d.y * s + d.z * c) * si.near;
  }
  let b2 = bodyLocal(Q, p); let db = b - b2;
  return p + qrot(Q.bodyQ, db);
}

@compute @workgroup_size(8, 8)
fn main(@builtin(global_invocation_id) g: vec3u) {
  let res = vec2u(frame.res.xy);
  if (any(g.xy >= res)) { return; }
  let ray = cameraRay(vec2f(g.xy) + 0.5 + frame.jitter.xy);
  let pxA = frame.camPos.w;   // 1画素の角度
  let vis = textureLoad(visT, g.xy, 0); let code = u32(vis.y);
  var best = vis.x; var id = code & 7u; let bf = (code >> 3u) & 1u; let part = code >> 4u; let resin = vis.z; let tc = vis.w;
  var N = vec3f(0.0, 1.0, 0.0); var rough = 0.5; var alb = vec3f(0.0); var metal = 0.0;
  var sss = 0.0; var spec = 1.0; var coat = 0.0; var coatR = 0.05; var cover = 0.0; var aniso = 0.0; var tanW = vec3f(1.0, 0.0, 0.0);
  var p = ray.o + ray.d * best;
  var pp = p;
  let px = best * pxA;
  if (id == 1u) {
    let fs = floorSurface(p.xz + vec2f(0.0, frame.jitter.w), px);
    N = fs.n; rough = fs.rough; alb = fs.albedo; coat = fs.coat; coatR = look.floorB.x;
  } else if (id == 2u) {
    let q = toFoot(bf, p); let P = pose[bf];
    let gr = volGrad(bf, q, 0u);
    var n = normalize(gr.xyz);
    let si = skinInfo(P, q);
    var press = 0.0;
    if (si.toe >= 0 && si.q.z > 1.5) { press = softToe(bf, u32(si.toe), si.q).w * ramp(0.1, -0.4, si.q.y); }
    else if (si.b.y < 2.0) { press = softBody(bf, si.b).w * ramp(1.6, 0.3, si.b.y); }
    // 布の下の肌は、細かな色むらや血管が糸の散乱に埋もれる
    veil = select(0.0, sat(look.texA[bf].w / 45.0 + 0.35), HAS_TEX && look.texC[bf].w > 0.5);
    let sk = skinSurface(bf, P, si, qrot(qinv(P.bodyQ), n), px / frame.footS[bf].x, press);
    // 静止座標の勾配を現在の姿勢へ回す
    let c = cos(si.pitch); let s = sin(si.pitch);
    var gb = sk.grad;
    gb = mix(vec3f(gb.x, gb.y * c + gb.z * s, -gb.y * s + gb.z * c), gb, si.legW);
    let gw = select(qrot(P.bodyQ, gb), qrot(P.legQ, kneeTurn(kneeV(bf), si.l, gb)), si.legW > 0.5);
    n = normalize(n - (gw - n * dot(gw, n)));
    N = dirFromFoot(bf, n); rough = sk.rough; alb = sk.albedo; sss = sk.sss; spec = sk.spec;
    if (HAS_BOOT && SHOE_OPEN && shoeP[bf].z.x > 0.0) {
      // 開いた筒の奥ほど暗い。縁から深さに応じてなだらかに落とす
      let B = bootField(bf, q, shaftOf(bf, q)); let k = 1.0 - 0.72 * ramp(0.8, -6.0, max(B.cut, B.zip)) * ramp(1.5, 0.0, B.last);
      if (look.shoeA[bf].w != 4.0) { alb *= k; spec *= k; sss *= k; }
    } else if (HAS_BOOT && shoeP[bf].b.y > BLB && si.l.y > BLB) {
      // 履き口の奥は暗く、すぐ上の肌にも革の影が落ちる
      let c = bootCut(bf, si.l); let k = select(1.0 - 0.88 * ramp(-0.05, -0.9, c), 1.0 - 0.35 * exp(-max(c, 0.0) / 0.30), c > -0.05);
      if (look.shoeA[bf].w != 4.0) { alb *= k; spec *= k; sss *= k; }
    }
    pp = fromFoot(bf, prevPos(bf, q, si));
  } else if (id == 3u) {
    let q = toFoot(bf, p); let nq = toeLocal(pose[bf].toes[part], bodyLocal(pose[bf], q));
    let nh = NailHit(best, part, nq, nailOutline(part, bf, nq.x, nq.z), 0.0);
    var n = nailNormal(bf, nh.toe, q);
    let m = nailSurface(bf, nh, n, dirToFoot(bf, -ray.d), px);
    n = normalize(n + m.dn);
    N = dirFromFoot(bf, n); rough = m.rough; alb = m.albedo; metal = m.metal; coat = m.coat; coatR = m.coatR; sss = m.sss;
    pp = fromFoot(bf, prevPos(bf, q, skinInfo(pose[bf], q)));
  }
  else if (HAS_BOOT && id == 4u && part == 1u) {
    let h = toFoot(bf, p); let b = bootShade(bf, h, px / frame.footS[bf].x); let m = b.m;
    N = dirFromFoot(bf, b.n); rough = m.rough; alb = m.albedo; metal = m.metal; coat = m.coat; coatR = m.coatR; aniso = m.fuzz;
    if (m.aniso > 0.0) { cover = 0.002; aniso = m.aniso; tanW = dirFromFoot(bf, normalize(cross(b.n, vec3f(0.0, 1.0, 0.1)))); }
    if (resin > 0.0) { coat = resin; alb = m.albedo * 0.30; }
    pp = fromFoot(bf, bootPrev(bf, h));
  }
  else if (HAS_SHOE && id == 4u) {
    let s = frame.footS[bf].x; let S = shoeP[bf]; let q = shoeLocal(S, toFoot(bf, p));
    var n = normalize(shoeGrad(bf, q)); let r = shoeRegion(bf, q, n);
    var wl = 0.0; if (HAS_BOOT && S.b.z > 0.0) { wl = S.b.x * ramp(5.5, 12.0, q.y - S.lp.w); bootL = qrot(qinv(qmul(S.lq, S.sq)), q - qrot(S.lq, S.sp.xyz) - S.lp.xyz); bootOn = true; }
    let m = shoeSurface(bf, r, q, n, px / s);
    n = normalize(n - (m.grad - n * dot(m.grad, n)));
    // 前足部の屈曲ぶん、写像の微分で法線を戻す
    if ((abs(S.p.w) > 1e-3 && q.z > 14.6) || (SHOE_OPEN && abs(S.o.x) + S.o.y > 0.001) || wl > 0.0) {
      let h = toFoot(bf, p); let e = 0.02;
      n = normalize(vec3f(dot(n, shoeLocal(S, h + vec3f(e, 0.0, 0.0)) - q), dot(n, shoeLocal(S, h + vec3f(0.0, e, 0.0)) - q), dot(n, shoeLocal(S, h + vec3f(0.0, 0.0, e)) - q)));
    } else { n = qrot(S.q, n); }
    N = dirFromFoot(bf, n); rough = m.rough; alb = m.albedo; metal = m.metal; coat = m.coat; coatR = m.coatR; aniso = m.fuzz;
    if (m.aniso > 0.0) { cover = 0.002; aniso = m.aniso; tanW = dirFromFoot(bf, normalize(cross(n, vec3f(0.0, 0.3, 1.0)))); }
    // 透明樹脂: 確率 fr で選んだ反射なので 1/fr を掛け、内部散乱の濁りは弱く残す
    if (resin > 0.0) { coat = resin; alb = m.albedo * 0.30; }
    let Q = shoePrev[bf]; if (Q.a.y > 0.5) { let rl = qrot(qinv(S.q), toFoot(bf, p) - S.p.xyz); pp = fromFoot(bf, qrot(Q.q, rl) + Q.p.xyz); if (wl > 0.0) { pp = mix(pp, fromFoot(bf, bootPrev(bf, toFoot(bf, p))), wl); } }
  }
  else if (HAS_JEWEL && id == 5u) {
    let q = toFoot(bf, p); pp = fromFoot(bf, prevPos(bf, q, skinInfo(pose[bf], q))); let J = jewelD(bf, part, q, true); let n = jewelN(bf, part, q); N = dirFromFoot(bf, n);
    let mk = select(u32(look.ankA[bf].y), u32(look.ringB[bf].x), part == 3u); let c = dot(n, -dirToFoot(bf, ray.d));
    if (J.mat == 1.0) { id = 6u; alb = select(vec3f(1.0), jewel[JRING + bf * 5u + 4u].rgb, part == 3u); aniso = f32(part); rough = 0.05; }
    else if (J.mat == 2.0) {
      // 真珠: 真珠層の干渉で、見る角度により桃色から緑へわずかに移る
      let ph = c * 5.2 + vnoised(q * 2.2).w * 0.7; let ir = 0.5 + 0.5 * cos(ph + vec3f(0.0, 2.2, 4.0));
      alb = vec3f(0.86, 0.80, 0.73) * mix(vec3f(1.0), 0.75 + 0.5 * ir, 0.30); rough = 0.34; coat = 1.0; coatR = 0.16; spec = 2.0;
    } else {
      alb = metalF0(mk); metal = 1.0; rough = select(0.15, 0.19, mk == 4u);
      // 使用による細かな擦り傷
      let g = furrow(q * 24.0).xyz * 24.0 * 0.00022 * ramp(0.03, 0.006, px); let nn = normalize(n - (g - n * dot(g, n))); N = dirFromFoot(bf, nn);
    }
  }
  if (HAS_SEAT && id == 7u) {
    N = seatN(part, p); alb = seatAlb(part);
    if (part == 0u) { rough = 0.62; spec = 0.6; let g = vnoised(p * 7.0).xyz * 0.012 * ramp(0.12, 0.03, px); N = normalize(N - (g - N * dot(g, N))); pp.z -= frame.footS[1].w; }
    else {
      // 目の細かい織り。斜めから見ると縁が明るくなる
      let g = vnoised(p * 14.0).xyz * 0.04 * ramp(0.10, 0.03, px); N = normalize(N - (g - N * dot(g, N)));
      rough = 0.72; spec = 0.55; alb += vec3f(0.085, 0.080, 0.092) * pow(1.0 - sat(dot(N, -ray.d)), 2.5);
      let L = lapD(p); if (L.d < -0.1 && L.trunk > 0.3) { alb *= 0.3; spec = 0.1; }
      var w = vec2f(1e-4); var mvv = vec3f(0.0);
      for (var f = 0u; f < 2u; f++) { let A = pose[f].lap[0].xyz; let e = pose[f].lap[1].xyz - A; let h = sat(dot(p - A, e) / dot(e, e)); let k = 1.0 / (0.5 + distance(p, A + e * h)); w.x += k; mvv += k * mix(posePrev[f].lap[0].xyz - A, posePrev[f].lap[1].xyz - pose[f].lap[1].xyz, h); }
      pp = p + mvv / w.x;
    }
  }
  let best0 = best;
  // --- タイツの層 ---
  if (HAS_TEX && (id == 2u || id == 3u) && look.texC[bf].w > 0.5) {
    let s = frame.footS[bf].x; let o = toFoot(bf, ray.o); let d = dirToFoot(bf, ray.d);
    if (tc > 0.0) {
      let q = o + d * tc; let P = pose[bf];
      let gr = volGrad(bf, q, 1u); var n = normalize(gr.xyz);
      let b = bodyLocal(P, q); let l = kneeStraight(kneeV(bf), legLocal(P, q)); let w = ramp(5.0, 9.0, l.y) * ramp(12.5, 9.5, b.z);
      let rp = mix(sockRest(bf, b), l, w); let sc = sockCoord(rp); let st = clothRead(bf, sc.x, sc.y);
      // 経路に沿う向きと周方向の接線
      let axis = normalize(mix(qrot(P.bodyQ, vec3f(0.0, 0.0, 1.0)), qrot(P.legQ, kneeTurn(kneeV(bf), vec3f(l.x, l.y, KZ), vec3f(0.0, -1.0, 0.0))), w));
      let tu = normalize(cross(n, axis)); let tv = cross(tu, n);
      let fw = ramp(17.0, 21.5, l.y); let lf = legFit(l, P.knee.x);
      let fit = vec4f(lf, l.y, w); let ts = textileSurface(bf, sc, mix(st, vec4f(0.0), fw * w), fit, vec2f(toeCap(rp), toeSeam(rp)) * (1.0 - w), max(dot(n, -d), 0.0), px / s);
      // 余った布は圧縮方向に細かく波打つ
      let wr = sat(st.w * 4.0 - 0.45) * (1.0 - fw * w); let wv = vnoised(vec3f(sc.y * 1.7, sc.x * 0.9, 3.0)).w;
      let wv2 = vnoised(vec3f(sc.y * 1.1 + 5.0, sc.x * 1.6, 8.0)).w;
      let wrk = cos(sc.x * 8.0 + wv * 6.0) * wr * 0.22 * ramp(-0.25, 0.5, wv2);
      // ひざ裏と足首の前に寄る、弧を描く細いしわ。山と谷で布の重なりも変わる
      let fa = vnoised(vec3f(sc.y * 1.3, l.y * 0.55, 21.0)).w; let fph = l.y * 5.6 + fa * 4.2 + cos(sc.y * 2.0) * 0.9;
      let fk = lf.y * w * ramp(-0.55, 0.45, vnoised(vec3f(sc.y * 2.1, l.y * 1.1, 5.0)).w) * ramp(0.28, 0.10, px / s);
      let fold = cos(fph); let crease = pow(0.5 + 0.5 * sin(fph), 3.0) * fk;
      n = normalize(n + tu * ts.dn.x + tv * (ts.dn.y + wrk + fold * fk * 0.17 * ramp(0.1, 0.55, dot(n, -d))));
      let c = sat(ts.cover + crease * 0.14 * (1.0 - ts.cover)); let gap = max(best / s - tc, 0.0);
      let through = (1.0 - c) * ts.inward * exp(-gap * 0.9);
      let nw = dirFromFoot(bf, n); let web = resin < 0.0; if (web) { alb *= 0.22; }   // 布だけの面の奥は、趾の陰
      // 布を二度くぐった光は、糸で散らされて彩度が落ちる
      alb = mix(alb, vec3f(lum(alb)), 0.74 * sat(c * 1.9)) * through + ts.albedo * c; metal *= 1.0 - c;
      N = normalize(mix(N, nw, select(0.25 + 0.75 * c, 1.0, web))); sss *= 1.0 - c; spec *= sq(1.0 - c); coat *= sq(1.0 - c);
      rough = mix(rough, ts.rough, c);
      cover = c; aniso = ts.spec * (0.30 + 0.70 * c); coatR = select(coatR, 0.05, id == 2u);
      tanW = dirFromFoot(bf, tu); best = tc * s;
    }
  }
  if (id == 1u) { pp.z += frame.lens.w; }   // 歩行中に流れるのは床だけ
  let c1 = frame.prevViewProj * vec4f(pp, 1.0);
  let uv1 = (c1.xy / c1.w) * vec2f(0.5, -0.5) + 0.5;
  let c0 = frame.viewProj * vec4f(ray.o + ray.d * best0, 1.0);
  let uv0 = (c0.xy / c0.w) * vec2f(0.5, -0.5) + 0.5;
  var mv = uv1 - uv0;
  if (id == 0u) { mv = vec2f(0.0); best = 1e4; }
  textureStore(gA, g.xy, vec4f(best, f32(id), f32(bf), 0.0));
  textureStore(gN, g.xy, vec4f(N, rough));
  // 止まっている画では、光の粒を積み上げた正しい影が出るので要らない
  if (frame.jitter.z > 0.5 && ((id == 1u && dot(p.xz, p.xz) < 1e4) || (HAS_SEAT && id == 7u && part == 0u))) { let o = grounding(p, N); alb *= o; coat *= o; spec *= o; }
  textureStore(gC, g.xy, vec4f(alb, metal));
  textureStore(gM, g.xy, vec4f(mv, sss, spec));
  // 布の接線は、法線まわりの角度1つに詰める
  if (cover > 0.0) { let B2 = basis(N); aniso = floor(aniso * 32.0) + 0.5 + atan2(dot(tanW, B2[1]), dot(tanW, B2[0])) / TAU * 0.98; }
  textureStore(gK, g.xy, vec4f(coat, coatR, cover, aniso));
}
