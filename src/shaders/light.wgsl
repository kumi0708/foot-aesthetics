// 確率的ライティングの共通部。光源、影・反射の光線、交点の陰影、反射モデル
@bind var<uniform> frame: Frame;
@bind var<uniform> shape: Shape;
@bind var<uniform> look: Look;
@bind var<storage, read> tab: array<f32>;
@bind var<storage, read> disp: array<vec4f>;
@bind var<storage, read> pose: array<FootPose, 2>;
@bind var coarseT: texture_3d<f32>;
@bind var fineT: texture_3d<f32>;
@bind var<storage, read> shoeP: array<ShoePose, 2>;
@bind var<storage, read> jewel: array<vec4f>;
@bind var shoeT: texture_3d<f32>;
@bind var shoeC: texture_3d<f32>;
@bind var lin: sampler;
@bind var gA: texture_2d<f32>;
@bind var gN: texture_2d<f32>;
@bind var gC: texture_2d<f32>;
@bind var gM: texture_2d<f32>;
@bind var gK: texture_2d<f32>;
@bind var histD: texture_2d<f32>;
@bind var diffOut: texture_storage_2d<rgba16float, write>;
@bind var specOut: texture_storage_2d<rgba16float, write>;

var<private> seed: vec3u;
fn rnd2() -> vec2f { seed.z += 1u; return vec2f(pcg3(seed).xy) / 4294967296.0; }

const NL = 4u;
struct Rect { c: vec3f, u: vec3f, v: vec3f, col: vec3f, n: vec3f, area: f32 }
fn rect(i: u32) -> Rect {
  let c = look.lights[i * 4u]; let u = look.lights[i * 4u + 1u].xyz; let v = look.lights[i * 4u + 2u].xyz; let col = look.lights[i * 4u + 3u].xyz;
  let x = cross(u, v); let l = length(x);
  return Rect(c.xyz, u, v, col, x / max(l, 1e-6), 4.0 * l);
}
// ソフトボックスの面内分布。中央が明るく縁で落ちる
fn boxFall(a: vec2f) -> f32 {
  let e = vec2f(ramp(1.0, 0.82, abs(a.x)), ramp(1.0, 0.82, abs(a.y)));
  return e.x * e.y * (0.62 + 0.5 * exp(-dot(a, a) * 1.3));
}
fn envL(d: vec3f) -> vec3f {
  var t = d.y;
  // 床下から足裏を見る視点では、下からの柔らかい光で照らす
  if (frame.camPos.y < 0.0) { return mix(look.envMid.rgb, look.envTop.rgb * 3.4, ramp(0.3, -0.7, t)); }
  let up = mix(look.envMid.rgb, look.envTop.rgb, ramp(0.0, 0.9, t));
  return mix(look.envBot.rgb, up, ramp(-0.25, 0.12, t));
}
// 反射光線から見える光源面
fn lightsSeen(o: vec3f, d: vec3f) -> vec3f {
  var s = vec3f(0.0);
  for (var i = 0u; i < NL; i++) {
    let r = rect(i); if (r.area < 1.0) { continue; }
    let dn = dot(d, r.n); if (dn > -1e-3) { continue; }
    let t = dot(r.c - o, r.n) / dn; if (t < 0.0) { continue; }
    let q = o + d * t - r.c;
    let a = vec2f(dot(q, r.u) / dot(r.u, r.u), dot(q, r.v) / dot(r.v, r.v));
    if (abs(a.x) < 1.0 && abs(a.y) < 1.0) { s += r.col * boxFall(a); }
  }
  return s;
}
// 粗さのある面に映る光源。光線を散らす代わりに、光源の縁を粗さの分だけぼかして求める(動作中の床のざらつきを防ぐ)
fn lightsSoft(o: vec3f, d: vec3f, w: f32) -> vec3f {
  var s = vec3f(0.0);
  for (var i = 0u; i < NL; i++) {
    let r = rect(i); if (r.area < 1.0) { continue; }
    let dn = dot(d, r.n); if (dn > -1e-3) { continue; }
    let t = dot(r.c - o, r.n) / dn; if (t < 0.0) { continue; }
    let q = o + d * t - r.c; let a = vec2f(dot(q, r.u) / dot(r.u, r.u), dot(q, r.v) / dot(r.v, r.v));
    let b = vec2f(w * t / length(r.u), w * t / length(r.v)) + 0.12;
    let c = smoothstep(-b, b, a + 1.0) - smoothstep(-b, b, a - 1.0);
    s += r.col * c.x * c.y * 0.85;
  }
  return s;
}
// 宝石が集める環境。輝きの要となる小さな点光源を光源の周囲に加える
fn envSpark(o: vec3f, d: vec3f) -> vec3f {
  let g = fold(vec2f(atan2(d.x, d.z) * 3.0, d.y * 5.0), 3.0);
  // 宝石の撮影では、明るい板と暗い隙間で囲んで白い輝きと黒い筋を交互に出す。見回した向きだけで決まる板を並べる
  let az = atan2(d.x, d.z); let bay = ramp(-0.15, 0.25, cos(az * 5.0 + 0.9 * sin(az * 2.0 + 1.0))); let card = bay * ramp(-0.12, 0.10, d.y) * (1.0 - 0.75 * ramp(0.86, 0.97, d.y));
  return envL(d) * (0.35 + 1.6 * step(0.55, fract(atan2(d.x, d.z) * 1.9 + d.y * 1.3))) + lightsSeen(o, d) + look.envTop.rgb * 9.0 * ramp(0.965, 0.985, cos(atan2(d.x, d.z) * 7.0) * cos(d.y * 11.0)) * step(0.0, d.y) + vec3f(g.x * 0.0) + card * vec3f(1.02, 1.0, 0.97) * 1.5;
}
// 動作中の影・間接光用。表面のごく近くだけ細かい場を読み、離れたら粗い場だけで進む
fn marchLite(f: u32, o: vec3f, d: vec3f, tmax: f32, near: f32, steps: i32) -> f32 {
  let lq = legOf(f, o); let ld = qrot(qinv(pose[f].legQ), d); let leg = marchLeg(f, lq, ld, 0.0, tmax, 0u, 16, 1e3);
  let lo = pose[f].vol.xyz; let bx = belowCut(f, lq, ld, boxHit(o, d, lo + 0.25, lo + VEXT - 0.25));
  var t = max(bx.x, 0.0); let te = min(select(tmax, leg, leg > 0.0), bx.y); if (t >= te) { return leg; }
  for (var i = 0; i < steps; i++) {
    let p = o + d * t; var h: f32;
    if (t < near) { h = footD(f, p).x; } else { h = textureSampleLevel(coarseT, lin, coarseUV(f, p - lo), 0.0).x; }
    if (h < select(0.03, 0.0012, t < near)) { return max(t, 1e-4); }
    t += max(h * 0.95, 0.03); if (t > te) { return leg; }
  }
  return leg;
}
// 反射先・裏面の法線。画面に直接は写らないので、動作中は4点の差分で足りる
fn hitN(f: u32, p: vec3f) -> vec3f {
  if (!FAST) { return normalize(volGrad(f, p, 0u).xyz); }
  let l = legOf(f, p);
  if (onLeg(f, p, l)) { let a = vec3f(0.2, -0.2, -0.2); let b = vec3f(-0.2, -0.2, 0.2); let c = vec3f(-0.2, 0.2, -0.2); let d = vec3f(0.2); return normalize(qrot(pose[f].legQ, a * legD(f, l + a).x + b * legD(f, l + b).x + c * legD(f, l + c).x + d * legD(f, l + d).x)); }
  let q = p - pose[f].vol.xyz; let e = 0.12; let a = vec3f(e, -e, -e); let b = vec3f(-e, -e, e); let c = vec3f(-e, e, -e); let d = vec3f(e);
  return normalize(a * textureSampleLevel(fineT, lin, volUV(f, q + a), 0.0).x + b * textureSampleLevel(fineT, lin, volUV(f, q + b), 0.0).x + c * textureSampleLevel(fineT, lin, volUV(f, q + c), 0.0).x + d * textureSampleLevel(fineT, lin, volUV(f, q + d), 0.0).x + 1e-7);
}
fn shoeRay(f: u32, o: vec3f, d: vec3f, tmax: f32) -> f32 {
  if (!FAST) { return shoeMarch(f, o, d, tmax); }
  let S = shoeP[f]; if (S.a.y < 0.5) { return -1.0; }
  let iq = qinv(S.q); let lo = qrot(iq, o - S.p.xyz) / S.a.z; let ld = qrot(iq, d);
  let bx = boxHit(lo, ld, vec3f(-5.6, -0.1, -2.0), vec3f(5.6, 12.0, 27.3)); var t = max(bx.x, 0.0); let te = min(tmax / S.a.z, bx.y);
  if (t >= te) { return -1.0; }
  let bent = abs(S.p.w) > 0.02 || (HAS_BOOT && S.b.z > 0.0 && (look.shoeB[f].y < 6.0 || (SHOE_OPEN && S.z.x > 0.0))) || (SHOE_OPEN && abs(S.o.x) + S.o.y > 0.001);
  for (var i = 0; i < 20; i++) {
    var q = lo + ld * t; if (bent) { q = shoeLocal(S, o + d * t * S.a.z); }
    let far = shoeFar(f, q); if (far > 0.35) { t += far - 0.16; if (t > te) { return -1.0; } continue; }
    let e = textureSampleLevel(shoeT, lin, shoeUV(f, q), 0.0); let h = min(e.x, max(abs(e.y - 0.14) - 0.08, max(e.z, volCut)));
    if (h < 0.015) { return max(t * S.a.z, 1e-4); }
    t += max(h, 0.07); if (t > te) { return -1.0; }
  }
  return -1.0;
}
fn footRay(f: u32, o: vec3f, d: vec3f, tmax: f32, near: f32, steps: i32) -> f32 {
  if (FAST) { return marchLite(f, o, d, tmax, near, 26); }
  return marchFoot(f, o, d, 0.0, tmax, 0u, steps, 1e3);
}
// 動作中の鎖。影や反射では輪の細部が見えないので、中心線に沿う細い管として判定する
fn chainRay(f: u32, o: vec3f, d: vec3f, tmax: f32) -> JHit {
  var hit = JHit(tmax, 9u);
  for (var k = 0u; k < 3u; k++) {
    let b = (f * 3u + k) * JS; if (jewel[b].x < 0.5) { break; }
    let bx = boxHit(o, d, jewel[b + 2u].xyz, jewel[b + 3u].xyz); var t = max(bx.x, 0.0); let te = min(bx.y, hit.t); if (t >= te) { continue; }
    let r = jewel[b].z * 0.42; let C = jewel[b + 1u].xyz; let ax = jewel[b + 6u].xyz; let ch = jewel[b + 4u]; let cs = jewel[b + 5u].w * 0.6;
    let e0 = jewel[b + 8u].xyz - C; let e1 = normalize(e0 - ax * dot(ax, e0)); let e2 = cross(ax, e1);
    for (var i = 0; i < 9; i++) {
      let p = o + d * t; let q = p - C; let g = i32(floor((atan2(dot(q, e2), dot(q, e1)) / TAU + 1.0) * f32(JN)));
      var m = 1e9;
      for (var j = -1; j <= 1; j++) {
        let a = jewel[b + 8u + u32(g + j + i32(JN)) % JN].xyz; let e = jewel[b + 8u + u32(g + j + 1 + i32(JN)) % JN].xyz - a;
        let v = p - a - e * sat(dot(p - a, e) / max(dot(e, e), 1e-8)); m = min(m, dot(v, v));
      }
      var h = sqrt(m) - r; if (ch.w > 0.5) { h = min(h, distance(p, ch.xyz) - cs); }
      if (h < 0.01) { hit = JHit(max(t, 1e-4), k); break; }
      t += max(h, 0.04); if (t > te) { break; }
    }
  }
  return hit;
}
// chains: 鎖の影も調べるか。体内を抜けた透過光では見分けがつかないので省く
fn shadow(p: vec3f, d: vec3f, tmax: f32, chains: bool) -> f32 {
  for (var f = 0u; f < 2u; f++) {
    let s = frame.footS[f].x;
    let o = toFoot(f, p); let r = dirToFoot(f, d);
    if (footRay(f, o, r, tmax / s, 0.9, 48) > 0.0) { return 0.0; }
    if (HAS_SHOE && shoeRay(f, o, r, tmax / s) > 0.0) { return select(0.0, 0.7, look.shoeA[f].w == 4.0 || look.shoeB[f].x == 9.0); }
    if (HAS_BOOT && (!FAST || (SHOE_OPEN && shoeP[f].z.z > 0.0)) && bootMarch(f, o, r, 0.0, tmax / s, select(40, 24, FAST)) > 0.0) { return select(0.0, 0.7, look.shoeA[f].w == 4.0); }
    if (HAS_JEWEL && FAST) { if (chains && chainRay(f, o, r, 1.6).part != 9u) { return 0.0; } }
    else if (HAS_JEWEL && jewelMarch(f, o, r, tmax / s) > 0.0) { return 0.0; }
  }
  if (HAS_SEAT) { lapTop = 58.0; if (seatHit(p, d, 0.05, tmax, select(40, 22, FAST)).part != 9u) { return 0.0; } }
  return 1.0;
}
fn shoeN(f: u32, q: vec3f) -> vec3f {
  if (FAST) { let s = 0.4; let c = shoeFar(f, q); return normalize(vec3f(shoeFar(f, q + vec3f(s, 0.0, 0.0)), shoeFar(f, q + vec3f(0.0, s, 0.0)), shoeFar(f, q + vec3f(0.0, 0.0, s))) - c + 1e-6); }
  let e = 0.08; return normalize(vec3f(shoeDist(f, q + vec3f(e, 0.0, 0.0)).x, shoeDist(f, q + vec3f(0.0, e, 0.0)).x, shoeDist(f, q + vec3f(0.0, 0.0, e)).x) - shoeDist(f, q).x + 1e-6); }
struct Hit { t: f32, id: u32, f: u32, part: u32 }
// jw: 宝飾も調べるか。動作中の間接光では、細い鎖の寄与がごく小さいので省く
fn trace(p: vec3f, d: vec3f, tmax: f32, jw: bool) -> Hit {
  var h = Hit(tmax, 0u, 0u, 0u);
  if (d.y < -1e-4 && frame.camPos.y > 0.0) { let t = -p.y / d.y; if (t > 0.0 && t < h.t) { h = Hit(t, 1u, 0u, 0u); } }
  for (var f = 0u; f < 2u; f++) {
    let s = frame.footS[f].x;
    let o = toFoot(f, p); let r = dirToFoot(f, d);
    let t = footRay(f, o, r, h.t / s, 0.5, 40);
    if (t > 0.0 && t * s < h.t) { h = Hit(t * s, 2u, f, 0u); if (HAS_BOOT && look.shoeA[f].w != 4.0 && bootOver(f, o + r * t)) { h.id = 4u; h.part = 1u; } }   // 筒は脚に沿うので、脚に当たれば革が見える
    var k = -1.0; if (HAS_SHOE) { k = shoeRay(f, o, r, h.t / s); }
    if (k > 0.0 && k * s < h.t) { h = Hit(k * s, 4u, f, 0u); }
    if (HAS_BOOT && SHOE_OPEN && shoeP[f].z.z > 0.0) { let b = bootMarch(f, o, r, 0.0, h.t / s, 24); if (b > 0.0 && b * s < h.t) { h = Hit(b * s, 4u, f, 1u); } }
    if (HAS_JEWEL && jw) {
      var j: JHit; if (FAST) { j = chainRay(f, o, r, h.t / s); } else { j = jewelHit(f, o, r, h.t / s, true); }
      if (j.part != 9u) { h = Hit(j.t * s, 5u, f, j.part); }
    }
  }
  if (HAS_SEAT) { lapTop = 58.0; let k = seatHit(p, d, 0.05, h.t, select(40, 22, FAST)); if (k.part != 9u) { h = Hit(k.t, 7u, 0u, k.part); } }
  return h;
}
fn directNoShadow(p: vec3f, n: vec3f) -> vec3f {
  var s = vec3f(0.0);
  for (var i = 0u; i < NL; i++) {
    let r = rect(i); if (r.area < 1.0) { continue; }
    let l = r.c - p; let d2 = dot(l, l); let w = l / sqrt(d2);
    s += r.col * 0.75 * sat(dot(n, w)) * sat(-dot(w, r.n)) * r.area / (d2 * PI + r.area);
  }
  return s;
}
// 反射・間接光に現れる宝飾。金属は周囲をもう一度映し、宝石は内部を追跡する
fn shadeJewel(h: Hit, p: vec3f, d: vec3f) -> vec3f {
  let f = h.f; let q = toFoot(f, p); let ring = h.part == 3u; let mk = select(u32(look.ankA[f].y), u32(look.ringB[f].x), ring);
  var n: vec3f; var mat = 0.0; let b = (f * 3u + h.part) * JS;
  if (FAST) {
    // 鎖の中心へ向かう向きの逆を、管の法線とみなす
    let C = jewel[b + 1u]; let ax = jewel[b + 6u].xyz; let v = q - C.xyz; let u = v - ax * dot(ax, v);
    n = normalize(v - normalize(u + 1e-6) * C.w + 1e-6); let ty = u32(jewel[b].x); mat = select(select(0.0, 2.0, ty == 5u), 1.0, ty == 4u);
  } else {
    let G = jewelD(f, h.part, q, true); n = jewelN(f, h.part, q); mat = G.mat;
    if (mat == 1.0) { let tint = select(vec3f(1.0), jewel[JRING + f * 5u + 4u].rgb, ring); return min(gemShade(f, G, max(tint, vec3f(0.02)), q, n, dirToFoot(f, d)), vec3f(30.0)); }
  }
  let N = dirFromFoot(f, n); let r = reflect(d, N); let L = envL(r) + lightsSeen(p, r);
  if (mat == 2.0) { return vec3f(0.86, 0.80, 0.73) * (directNoShadow(p, N) + envL(N) * 0.7) + L * 0.06; }
  if (mat == 1.0) { return min(envSpark(p, r) + (envL(r) + envL(-r)) * 0.9, vec3f(30.0)); }
  return L * metalF0(mk);
}
// 反射・間接光線の交点の簡易シェーディング。画面内なら前フレームの拡散光を再利用する
fn shadeHit(h: Hit, o: vec3f, d: vec3f) -> vec3f {
  let p = o + d * h.t;
  if (HAS_JEWEL && h.id == 5u) { return shadeJewel(h, p, d); }
  var alb = look.shoeA[h.f].rgb;
  if (HAS_SEAT && h.id == 7u) { alb = seatAlb(h.part); }
  else if (h.id == 1u) {
    if (FAST) { alb = look.floorA.rgb * select(0.88, 0.06, look.floorA.w == 2.0); } else { alb = floorSurface(p.xz + vec2f(0.0, frame.jitter.w), 0.25).albedo; }
  } else if (h.id != 4u) { alb = skinAlbedo(look.skinA[h.f].w, look.skinB[h.f].x * 0.8, 0.08); let tx = look.texA[h.f]; if (look.texC[h.f].w > 0.5) { let k = exp(-2.4 * pow(tx.w / 27.0, 1.12)); alb = alb * k + (tx.rgb + 0.012) * (1.0 - k); } }
  let c = frame.prevViewProj * vec4f(p, 1.0);
  let uv = (c.xy / c.w) * vec2f(0.5, -0.5) + 0.5;
  if (c.w > 0.0 && all(uv > vec2f(0.01)) && all(uv < vec2f(0.99))) {
    let g = textureLoad(gA, vec2i(uv * frame.res.xy), 0);
    if (u32(g.y) == h.id && abs(g.x - distance(p, frame.camPos.xyz)) < 0.4) {
      return alb * textureLoad(histD, vec2i(uv * frame.res.xy), 0).rgb;
    }
  }
  var n = vec3f(0.0, 1.0, 0.0); var occ = 0.6; let q = toFoot(h.f, p);
  if (h.id == 1u) {
    let q0 = volD(0u, toFoot(0u, p)).x; let q1 = volD(1u, toFoot(1u, p)).x;
    occ = sat(0.12 + min(abs(q0), abs(q1)) * 0.22);
  } else if (HAS_SEAT && h.id == 7u) { n = seatN(h.part, p); }
  else if (h.id == 4u && h.part == 0u) { n = dirFromFoot(h.f, qrot(shoeP[h.f].q, shoeN(h.f, shoeLocal(shoeP[h.f], q)))); }
  else { n = dirFromFoot(h.f, hitN(h.f, q)); }
  return alb * (directNoShadow(p, n) * occ + envL(n) * occ * 0.7);
}
fn ggxD(a: f32, nh: f32) -> f32 { let a2 = a * a; let d = nh * nh * (a2 - 1.0) + 1.0; return a2 / (PI * d * d); }
fn ggxV(a: f32, nv: f32, nl: f32) -> f32 {
  let a2 = a * a;
  return 0.5 / max(nl * sqrt(nv * nv * (1.0 - a2) + a2) + nv * sqrt(nl * nl * (1.0 - a2) + a2), 1e-4);
}
fn fres(f0: vec3f, c: f32) -> vec3f { return f0 + (1.0 - f0) * pow(sat(1.0 - c), 5.0); }
fn vndf(v: vec3f, a: f32, u: vec2f) -> vec3f {
  let vh = normalize(vec3f(a * v.x, a * v.y, v.z));
  let phi = TAU * u.x; let z = (1.0 - u.y) * (1.0 + vh.z) - vh.z;
  let st = sqrt(sat(1.0 - z * z));
  let h = vec3f(st * cos(phi), st * sin(phi), z) + vh;
  return normalize(vec3f(a * h.x, a * h.y, max(h.z, 1e-4)));
}
fn envBRDF(f0: vec3f, r: f32, nv: f32) -> vec3f {
  let c0 = vec4f(-1.0, -0.0275, -0.572, 0.022); let c1 = vec4f(1.0, 0.0425, 1.04, -0.04);
  let q = r * c0 + c1; let a = min(q.x * q.x, exp2(-9.28 * nv)) * q.x + q.y;
  let ab = vec2f(-1.04, 1.04) * a + q.zw;
  return f0 * ab.x + ab.y;
}
