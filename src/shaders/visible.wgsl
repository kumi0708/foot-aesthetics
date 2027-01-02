// 一次可視性: 各画素で最も手前にある面を決める。材質の計算と分けると、同時に走れる画素が増えて速い
@bind var<uniform> frame: Frame;
@bind var<uniform> shape: Shape;
@bind var<uniform> look: Look;
@bind var<storage, read> tab: array<f32>;
@bind var<storage, read> disp: array<vec4f>;
@bind var<storage, read> pose: array<FootPose, 2>;
@bind var<storage, read> shoeP: array<ShoePose, 2>;
@bind var<storage, read> jewel: array<vec4f>;
@bind var coarseT: texture_3d<f32>;
@bind var fineT: texture_3d<f32>;
@bind var shoeT: texture_3d<f32>;
@bind var shoeC: texture_3d<f32>;
@bind var lin: sampler;
@bind var visOut: texture_storage_2d<rgba32float, write>;  // t, 面の種類 + 足 * 8 + 部位 * 16, 樹脂の重み, 布までの距離(足ローカル)

fn shoeAt(f: u32, q: vec3f) -> f32 { return shoeDist(f, q).x; }
var<private> resin: f32;
var<private> jpart: u32;
var<private> spart: u32;   // 靴のうち、1 = 長いブーツの筒
fn bootAt(f: u32, p: vec3f) -> f32 { return bootField(f, p, shaftOf(f, p)).d; }

// 爪が、履いている靴の甲革を内側から突き抜けた所か。肌は革の内側へ押さえて描くので、爪もそこでは革に譲る
fn nailCovered(f: u32, p: vec3f) -> bool {
  let S = shoeP[f]; if (S.a.y < 0.5 || S.a.x < 0.999 || look.shoeA[f].w == 4.0 || look.shoeB[f].x == 9.0) { return false; }
  let q = shoeLocal(S, p); if (!shoeIn(q)) { return false; }
  let v = textureSampleLevel(shoeT, lin, shoeUV(f, q), 0.0); return max(v.z, volCut) < -0.05 && v.y > 0.08 && v.y < 1.2;
}

// 長いブーツから足を抜く間に、革を内側から押しすぎた肌か。革が伸びて包むものとして隠す
fn legCovered(f: u32, p: vec3f) -> bool {
  let S = shoeP[f]; if (S.z.x <= 0.0 || S.a.x < 0.45 || S.a.x > 0.999 || look.shoeA[f].w == 4.0) { return false; }
  let l = shaftOf(f, p); if (l.y > 5.0 && l.z < 3.0) { return false; }   // 後ろは開いているので、縁から出た踵はそのまま見せる
  if (l.y > BLB) { let B = bootField(f, p, l); return B.last > 0.0 && B.last < 3.0 && max(B.cut, B.zip) < -0.15; }
  let q = shoeLocal(S, p); if (!shoeIn(q)) { return false; }
  let v = textureSampleLevel(shoeT, lin, shoeUV(f, q), 0.0); return (v.y > 0.0 && v.y < 3.0 && max(v.z, volCut) < -0.1) || q.y < insoleY(q.z, look.shoeB[f].y, look.shoeB[f].z) - 0.03;
}

// h = 0..1 の乱数。上ほど薄くなるように、溶ける高さを滑らかに配る
fn cutTop(f: u32, h: f32) -> f32 { let u = 0.5 - sin(asin(1.0 - 2.0 * h) / 3.0); return mix(frame.footS[f].y, LTOP, u); }
@compute @workgroup_size(8, 8)
fn main(@builtin(global_invocation_id) g: vec3u) {
  if (any(g.xy >= vec2u(frame.res.xy))) { return; }
  let ray = cameraRay(vec2f(g.xy) + 0.5 + frame.jitter.xy);
  var best = 1e9; var id = 0u; var bf = 0u; var nh = NailHit(-1.0, 0u, vec3f(0.0), 0.0, 0.0);
  let cutH = f32(pcg3(vec3u(g.xy, u32(frame.misc.x) + 9u)).x) / 4294967296.0;
  let dressed = HAS_SEAT && frame.strip.w > 0.0 && f32(pcg3(vec3u(g.xy, u32(frame.misc.x) + 77u)).x) / 4294967296.0 < frame.strip.w;
  for (var f = 0u; f < 2u; f++) {
    let s = frame.footS[f].x;
    let o = toFoot(f, ray.o); let d = dirToFoot(f, ray.d);
    // 太ももの上端は画素ごとに高さを散らして切り、平均で霧のように溶かす
    var top = cutTop(f, cutH); if (dressed) { top = LAPHEM + 5.0; }
    var t = marchFoot(f, o, d, 0.0, best / s, 0u, 110, top);
    // 切り口の平らな面に当たった光線は通す。面を描くと、輪切りの断面に見える
    if (t > 0.0 && !dressed) { let l = legOf(f, o + d * t); if (l.y > LCUT && legD(f, l).x < -0.03 && legY > top - 0.2) { t = -1.0; } }
    if (HAS_BOOT && SHOE_OPEN && t > 0.0 && legCovered(f, o + d * t)) { t = -1.0; }
    if (t > 0.0 && t * s < best) { best = t * s; bf = f; id = 2u; }
    let n = marchNails(f, o, d, min(best / s, 400.0));
    if (n.t > 0.0 && !(HAS_SHOE && nailCovered(f, o + d * n.t)) && !(HAS_BOOT && SHOE_OPEN && n.t > 0.0 && legCovered(f, o + d * n.t))) { best = n.t * s; bf = f; id = 3u; nh = n; }
    // 靴。透明樹脂は確率的に透過させ、時間方向の平均で半透明にする
    var ts = 0.0; resin = 0.0;
    for (var k = 0; k < 3 && HAS_SHOE; k++) {
      let h = shoeMarchN(f, o, d, ts, best / s, 150);
      if (h <= 0.0) { break; }
      let q = shoeLocal(shoeP[f], o + d * h);
      if (look.shoeA[f].w == 4.0 || look.shoeB[f].x == 9.0) {
        let r = shoeRegion(f, q, vec3f(0.0)); let clear = r.reg == 0.0 || r.reg == 3.0 || r.reg == 4.0;
        if (clear && (look.shoeA[f].w == 4.0 || r.reg != 0.0)) {
          let e = 0.12; let g0 = vec3f(shoeAt(f, q + vec3f(e, 0.0, 0.0)), shoeAt(f, q + vec3f(0.0, e, 0.0)), shoeAt(f, q + vec3f(0.0, 0.0, e))) - shoeAt(f, q);
          let fr = 0.24 + 0.76 * pow(1.0 - abs(dot(normalize(g0 + 1e-5), qrot(qinv(shoeP[f].q), d))), 2.4);
          let rn = f32(pcg3(vec3u(g.xy, u32(frame.misc.x) + 31u + u32(k))).x) / 4294967296.0;
          if (rn > fr) {
            // 素材の内部を抜けるまで進む
            var t2 = h + 0.05; for (var j = 0; j < 40; j++) { let v = shoeAt(f, shoeLocal(shoeP[f], o + d * t2)); if (v > 0.01) { break; } t2 += max(-v, 0.05); }
            ts = t2; continue;
          }
          resin = 1.0 / fr;
        }
      }
      best = h * s; bf = f; id = 4u; spart = 0u; break;
    }
    // 長いブーツの筒
    var tb = 0.0;
    for (var k = 0; k < 3 && HAS_BOOT; k++) {
      let h = bootMarch(f, o, d, tb, best / s, 90); if (h <= 0.0) { break; }
      if (look.shoeA[f].w == 4.0) {
        let p0 = o + d * h; let e = 0.12; let b0 = bootAt(f, p0);
        let g0 = vec3f(bootAt(f, p0 + vec3f(e, 0.0, 0.0)), bootAt(f, p0 + vec3f(0.0, e, 0.0)), bootAt(f, p0 + vec3f(0.0, 0.0, e))) - b0;
        let fr = 0.24 + 0.76 * pow(1.0 - abs(dot(normalize(g0 + 1e-5), d)), 2.4);
        if (f32(pcg3(vec3u(g.xy, u32(frame.misc.x) + 47u + u32(k))).x) / 4294967296.0 > fr) {
          var t2 = h + 0.05; for (var j = 0; j < 30; j++) { let v = bootAt(f, o + d * t2); if (v > 0.01) { break; } t2 += max(-v, 0.05); }
          tb = t2; continue;
        }
        resin = 1.0 / fr;
      } else { resin = 0.0; }
      best = h * s; bf = f; id = 4u; spart = 1u; break;
    }
    var j = JHit(-1.0, 9u); if (HAS_JEWEL) { j = jewelHit(f, o, d, best / s, true); }
    if (j.part != 9u) { best = j.t * s; bf = f; id = 5u; jpart = j.part; }
  }
  var seatPart = 0u;
  if (HAS_SEAT) { lapTop = select(-1e3, 62.0 - 7.0 * cutH, dressed); let h = seatHit(ray.o, ray.d, 0.0, best, 120); if (h.part != 9u) { best = h.t; id = 7u; bf = 0u; seatPart = h.part; resin = 0.0; } }
  // 床と背景
  var tf = -1.0;
  if (ray.d.y < 0.0) { tf = -ray.o.y / ray.d.y; }
  if (tf > 0.0 && tf < best && tf < 600.0) { best = tf; id = 1u; }
  // 趾の隙間に張った布。奥に肌がない画素でも、布だけの面として描く(樹脂の重み = -1 が目印)
  var tc = -1.0; var webbed = false;
  for (var f = 0u; f < 2u && HAS_TEX; f++) {
    if (look.texC[f].w < 0.5 || ((id == 2u || id == 3u) && bf == f)) { continue; }
    let s = frame.footS[f].x; let o = toFoot(f, ray.o); let d = dirToFoot(f, ray.d);
    var lo = pose[f].nailC[0].xyz; var hi = lo; for (var i = 1u; i < 5u; i++) { lo = min(lo, pose[f].nailC[i].xyz); hi = max(hi, pose[f].nailC[i].xyz); }
    let bx = boxHit(o, d, lo - vec3f(1.0, 1.4, 2.6), hi + vec3f(1.0, 0.7, 1.2)); let t1 = min(bx.y, best / s); if (bx.x >= t1 || bx.y < 0.0) { continue; }
    let h = marchFoot(f, o, d, max(bx.x, 0.0), t1, 1u, 70, 20.0);
    if (h > 0.0 && h < t1 - 0.01) { best = h * s; bf = f; id = 2u; tc = h; webbed = true; resin = -1.0; }
  }
  // タイツの層
  if (HAS_TEX && !webbed && (id == 2u || id == 3u) && look.texC[bf].w > 0.5) {
    var top = cutTop(bf, cutH); if (dressed) { top = LAPHEM + 5.0; }
    tc = marchFoot(bf, toFoot(bf, ray.o), dirToFoot(bf, ray.d), 0.0, best / frame.footS[bf].x + select(0.02, 0.16, id == 3u), 1u, 110, top);
  }
  var part = select(select(select(0u, nh.toe, id == 3u), jpart, id == 5u), spart, id == 4u); if (id == 7u) { part = seatPart; }
  textureStore(visOut, g.xy, vec4f(best, f32(id | (bf << 3u) | (part << 4u)), resin, tc));
}
