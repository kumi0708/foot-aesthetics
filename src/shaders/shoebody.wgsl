// 靴の剛体。装着中は足部に弾性拘束で保持され、着脱中は重力・床・足との接触だけで動く
@bind var<uniform> mo: Motion;
@bind var<uniform> shape: Shape;
@bind var<uniform> look: Look;
@bind var<storage, read> tab: array<f32>;
@bind var<storage, read> disp: array<vec4f>;
@bind var<storage, read> pose: array<FootPose, 2>;
@bind var<storage, read> poseShoe: array<FootPose, 2>;
@bind var<storage, read_write> shoeP: array<ShoePose, 2>;
@bind var<storage, read_write> shoeV: array<vec4f, 6>;    // 線速度, 角速度, 筒の傾き(前, 横, それぞれの速さ)
@bind var<storage, read_write> diag: array<vec4f>;
@bind var shoeT: texture_3d<f32>;
@bind var lin: sampler;

const ID = vec4f(0.0, 0.0, 0.0, 1.0);
fn shoeState(f: u32) -> f32 { let k = look.shoeB[f].x; return select(1.0, 2.0, k == 3.0 || k == 9.0 || k == 10.0); }
// 靴底に触れる趾の点: 0-4 = 先端(爪の側), 5-9 = 腹
fn toePoint(P: FootPose, i: u32) -> vec3f {
  let T = P.toes[i % 5u]; let r = T.base.w;
  return bodyForward(P, toeForward(T, select(vec3f(0.0, -0.45 * r, T.seg.z - 0.7 * r), vec3f(0.0, 0.25 * r, T.seg.z), i < 5u)));
}
// 長いブーツの筒。後ろのファスナーを上から下まで開き、脚はその開き口から抜ける。
// 脚が離れた筒は靴の上に残り、すねに押されて前へ倒れ、抜けた後は揺れながら立ち直る
fn legForward(P: FootPose, l: vec3f) -> vec3f { return P.legP.xyz + qrot(P.legQ, l); }
const SHAFTPIV = vec3f(0.0, 9.0, 5.5);
fn withShaft(f: u32, s: ShoePose, on: f32) -> ShoePose {
  var r = s; let D = look.shoeD[f]; if (D.x < 1.0) { return r; }
  let P = pose[f]; let Q = poseShoe[f];
  // 長い筒は、開きながら自分の重みでひざ下まで下がる
  let low = min(D.x, 40.5); let sag = ramp(0.97, 0.905, on); let top = mix(D.x, low, select(0.0, sag, D.x > low));
  r.sq = P.legQ; r.sp = vec4f(P.legP.xyz, 0.0);
  let zip = ramp(1.0, 0.90, on); r.z = vec4f(mix(0.10, 0.48, ramp(0.05, 0.45, on)) * ramp(1.0, 0.96, on), mix(D.x - 1.0, 4.0, zip), 0.0, 0.26 * ramp(0.90, 0.80, on) * ramp(0.34, 0.50, on));
  var bulge = 0.0; let stay = ramp(0.865, 0.90, on);
  if (stay < 1.0) {
    let q0 = qmul(s.q, Q.legQ); let pv = s.p.xyz + qrot(s.q, qrot(Q.legQ, SHAFTPIV) + Q.legP.xyz);
    // すねの前の線が、筒の前の面を押す角度
    let a = qrot(qinv(q0), legForward(P, vec3f(0.0, 12.0, 8.7)) - pv); let b = qrot(qinv(q0), legForward(P, vec3f(0.0, 41.0, 8.9)) - pv);
    // 足首の前は、甲が抜けていく間だけ柔らかく前へ張り出す
    for (var i = 0; i < 6; i++) {
      var c = mix(a, b, f32(i) * 0.12); if (i > 2) { c = qrot(qinv(q0), bodyForward(P, vec3f(0.0, 8.6 - 1.5 * f32(i - 3), 7.5 + 2.6 * f32(i - 3))) - pv); }
      bulge = max(bulge, (c.z + SHAFTPIV.z - shaftR(c.y + SHAFTPIV.y).y + 1.0) * ramp(0.0, 3.0, c.y) * ramp(16.0, 11.0, c.y));
    }
    bulge = min(bulge, 6.0) * (1.0 - stay);
    var push = -1.0; var side = vec2f(-1.0, 1.0); let d = b - a; let H = top - SHAFTPIV.y;
    for (var i = 1; i <= 4; i++) {
      let h = H * f32(i) * 0.25; let t = (h - a.y) / max(d.y, 1.0); if (t < 0.0 || t > 1.0) { continue; }
      let c = a + d * t; let g = shaftR(h + SHAFTPIV.y); push = max(push, atan2(c.z - g.y + SHAFTPIV.z - dent(bulge, h + SHAFTPIV.y), h)); let room = 0.3 + 0.5 * g.x * r.z.x;
      side = vec2f(max(side.x, atan2(c.x - room, h)), min(side.y, atan2(c.x + room, h)));
    }
    var L = shoeV[4u + f]; if (stay > 0.0) { L = vec4f(push, atan2(d.x, d.y), 0.0, 0.0); }
    let h = mo.dt; let k = 90.0; let c = 5.0; let home = vec2f(0.07, -0.10 * ramp(0.5, 0.1, on));   // 空の筒は、隣の筒に当たらないよう外へ少し開いて立つ
    L = vec4f(L.xy, (L.zw + h * k * (home - L.xy)) * exp(-c * h)); let n = L.xy + h * L.zw;
    let m = vec2f(max(n.x, push), clamp(n.y, side.x, max(side.y, side.x))); L = vec4f(m, select(L.zw, (m - L.xy) / max(h, 1e-4), m != n)); shoeV[4u + f] = L;
    let q1 = qmul(q0, qmul(qaxis(vec3f(1.0, 0.0, 0.0), L.x), qaxis(vec3f(0.0, 0.0, 1.0), -L.y)));
    r.sq = normalize(mix(q1 * sign(dot(q1, P.legQ)), P.legQ, stay)); r.sp = vec4f(mix(pv, legForward(P, SHAFTPIV), stay) - qrot(r.sq, SHAFTPIV), 0.0); r.z.z = 1.0 - stay;
  }
  r.lq = qmul(Q.legQ, qinv(r.sq)); r.lp = vec4f(Q.legP.xyz - qrot(r.lq, r.sp.xyz), Q.legP.y);
  r.b = vec4f(1.0, top, 19.6, bulge); return r;
}
fn wornPose(f: u32) -> ShoePose {
  let P = pose[f]; let Q = poseShoe[f];
  let q = normalize(qmul(P.bodyQ, qinv(Q.bodyQ)));
  let o = P.bodyP.xyz - qrot(q, Q.bodyP.xyz); let sc = look.shoeC[f].w; let plat = look.shoeB[f].z;
  // 底は趾の反りにはついて行かない。踵が上がると床に押し返されて反り、趾が載っている高さより上へは来ない
  let hinge = vec3f(0.0, plat, 16.3) * sc; let pitch = asin(clamp(qrot(q, vec3f(0.0, 0.0, 1.0)).y, -1.0, 1.0));
  let up = asin(clamp((plat * sc - (o + qrot(q, hinge)).y) / (9.0 * sc), -0.9, 0.9)) - pitch;
  var press = 1.5;
  for (var i = 0u; i < 10u; i++) { let c = qrot(qinv(q), toePoint(P, i) - o) - hinge; press = min(press, atan2(c.y, max(c.z, 1.5)) + 0.015); }
  // 1〜2度に満たない曲げは見えないので平らとみなし、描画側の曲げの計算を省けるようにする
  let b = min(max(up, 0.0), press); let bend = b * ramp(0.01, 0.035, abs(b));
  return withShaft(f, shoeRigid(q, vec4f(o, clamp(bend, -0.25, 1.15)), vec4f(1.0, shoeState(f), look.shoeC[f].w, look.shoeB[f].z + 0.6), vec4f(0.0)), 1.0);
}
// 装着率から、履き口の広がりと足首の帯の開きを決める。足が抜けたら革は元の形へ戻り、外した帯は開いたまま残る
fn openOf(f: u32, on: f32) -> vec4f {
  let B = look.shoeB[f]; let u = 1.0 - on; let k = select(select(0.15, -0.60, B.x == 6.0), -0.65, isBoot(B.x));
  let tall = look.shoeD[f].x > 1.0;   // 長いブーツは広げず、後ろのファスナーの開き口から抜く
  return vec4f(k * select(ramp(0.0, 0.07, u) * ramp(0.80, 0.62, u), 0.0, tall), 1.15 * f32(shoeRing(B, look.shoeC[f].z)) * ramp(0.0, 0.10, u), B.y, B.z);
}
fn rotq(q: vec4f, w: vec3f) -> vec4f { return normalize(q + 0.5 * vec4f(w * q.w + cross(w, q.xyz), -dot(w, q.xyz))); }

@compute @workgroup_size(1)
fn main(@builtin(global_invocation_id) gid: vec3u) {
  let f = gid.x; let kind = look.shoeB[f].x; let o = f * 8u + 6u;
  let rest = shoeRigid(vec4f(0.0, 0.0, 0.0, 1.0), vec4f(0.0), vec4f(1.0, 0.0, max(look.shoeC[f].w, 0.5), look.shoeB[f].z + 0.6), vec4f(0.0));
  // 木型を取る間は、靴を基準位置に固定して足だけを中底に落ち着かせる
  if (mo.man2.z > 0.5) { shoeP[f] = rest; return; }
  if (kind < 0.5) { shoeP[f] = rest; diag[o] = vec4f(diag[o].x, 0.0, 0.0, 0.0); return; }
  let W = wornPose(f); let on = mo.shoe[f].z;
  var S = shoeP[f]; let P0 = pose[f];
  if (on >= 0.999 || S.a.y < 0.5 || mo.man2.y > 0.5) {   // 初期化時も足の位置から始める
    shoeP[f] = W; shoeV[f * 2u] = vec4f(0.0); shoeV[f * 2u + 1u] = vec4f(0.0);
    // 趾が中底の面より下へ出た深さ(診断)
    var dip = 0.0; for (var i = 0u; i < 10u; i++) { let u = shoeLocal(W, toePoint(P0, i)); dip = max(dip, insoleY(u.z, look.shoeB[f].y, look.shoeB[f].z) - u.y); }
    diag[o] = vec4f(diag[o].x, 0.0, 1.0, dip); return;
  }
  // --- 着脱中 ---
  let sc = look.shoeC[f].w; let H = look.shoeB[f].y; let zh = heelZ(H);
  var v = shoeV[f * 2u].xyz; var w = shoeV[f * 2u + 1u].xyz;
  let com = vec3f(0.0, 2.0 + 0.3 * H, 12.5) * sc;
  var x = S.p.xyz + qrot(S.q, com); var q = S.q;
  let n = 8u; let h = mo.dt / f32(n); let im = 1.0 / 0.32; let ii = im / 60.0;
  var pts: array<vec3f, 18>;
  let P = pose[f];
  pts[0] = bodyForward(P, vec3f(0.0, 2.4, 0.12)); pts[1] = bodyForward(P, vec3f(2.65, 2.3, 3.0)); pts[2] = bodyForward(P, vec3f(-2.65, 2.3, 3.0));
  pts[3] = bodyForward(P, vec3f(3.25, 2.4, 12.0)); pts[4] = bodyForward(P, vec3f(-3.8, 1.6, 12.8)); pts[5] = bodyForward(P, vec3f(4.0, 1.6, 17.0));
  pts[6] = bodyForward(P, vec3f(-4.05, 1.4, 15.8)); pts[7] = bodyForward(P, vec3f(0.0, 0.1, 3.0));
  for (var i = 0u; i < 5u; i++) {
    let T = P.toes[i];
    pts[8u + i] = bodyForward(P, toeForward(T, vec3f(0.0, 0.0, T.seg.z)));
    pts[13u + i] = bodyForward(P, toeForward(T, vec3f(0.0, 0.7 * T.base.w, T.seg.z - 1.0)));
  }
  let gp = array<vec3f, 6>(vec3f(0.5, 0.0, zh - 1.2), vec3f(-0.5, 0.0, zh - 1.2), vec3f(3.0, 0.0, 16.6), vec3f(-3.2, 0.0, 15.6), vec3f(0.6, 0.15, 24.6), vec3f(0.0, 0.0, 18.5));
  var viol = 0.0;
  // 手を添える代わりの弱い保持力。履き終わりに近いほど足へ引き寄せる
  let hold = ramp(0.93, 1.0, on); let open = openOf(f, on);
  for (var s = 0u; s < n; s++) {
    let x0 = x; let q0 = q;
    v.y -= mo.gravity * 100.0 * h; v *= 1.0 - 2.0 * h; w *= 1.0 - 5.0 * h;
    x += v * h; q = rotq(q, w * h);
    for (var i = 0; i < 6; i++) {
      let r = qrot(q, gp[i] * sc - com); let y = x.y + r.y;
      if (y < 0.0) {
        let up = vec3f(0.0, 1.0, 0.0); let c = cross(r, up); let l = -y / (im + ii * dot(c, c));
        x += up * l * im; q = rotq(q, c * l * ii);
        let r1 = qrot(q, gp[i] * sc - com); var d = x + r1 - (x0 + qrot(q0, gp[i] * sc - com)); d.y = 0.0;
        let dl = length(d); if (dl > 1e-6) { let t = d / dl; let ct = cross(r1, t); let lt = min(dl / (im + ii * dot(ct, ct)), mo.friction * 1.3 * l); x -= t * lt * im; q = rotq(q, -ct * lt * ii); }
      }
    }
    // 足が抜けきった後は触れないものとする(つま先が履き口に掛かったまま引きずらない)
    for (var i = 0; i < 18 && on > 0.3; i++) {
      let L = qrot(qinv(q), pts[i] - x) + com; let u = closeShoe(open, L / sc, shoeState(f) < 1.5);
      if (!shoeIn(u)) { continue; }
      volCut = select(-1e3, (mouthH(u, H, look.shoeB[f].z) - 10.6) * 0.9, look.shoeD[f].x > 1.0);
      let e = shoeDist(f, u);
      // 甲革の近くで木型の外へ出ようとする点だけが靴を押す
      if (e.y > 0.03 && e.y < 1.4 && e.x < 0.42) {
        let k = 0.15;
        let gr = vec3f(textureSampleLevel(shoeT, lin, shoeUV(f, u + vec3f(k, 0.0, 0.0)), 0.0).y, textureSampleLevel(shoeT, lin, shoeUV(f, u + vec3f(0.0, k, 0.0)), 0.0).y, textureSampleLevel(shoeT, lin, shoeUV(f, u + vec3f(0.0, 0.0, k)), 0.0).y) - e.y;
        let nrm = qrot(q, normalize(gr + 1e-5)); let r = pts[i] - x; let c = cross(r, nrm);
        let l = (e.y - 0.03) * sc / (im + ii * dot(c, c)) * 0.35;
        x += nrm * l * im; q = rotq(q, c * l * ii);
        if (s == n - 1u) { viol = max(viol, e.y); }
      }
    }
    {
      // 着脱中は、床に置いた靴へ手を添える力を加える。押し負ければ靴は動く
      let home = com + vec3f(0.0, 0.0, 0.0); let d = home - x; let dl = max(length(d), 1e-4);
      x += d / dl * min(dl * 0.16, 0.10);
      let e = -2.0 * q.xyz * sign(q.w + 1e-9); let el = max(length(e), 1e-5);
      q = rotq(q, e / el * min(el * 0.14, 0.03));
    }
    if (hold > 0.0) {
      let tx = W.p.xyz + qrot(W.q, com); let fit = ramp(3.0, 1.2, distance(tx, x)) * ramp(0.93, 0.97, sc);
      x = mix(x, tx, hold * fit * 0.10); q = normalize(mix(q, W.q * sign(dot(q, W.q)), hold * fit * 0.10));
    }
    v = (x - x0) / h; let dq = qmul(q, qinv(q0)); w = 2.0 * dq.xyz * sign(dq.w + 1e-9) / h;
    v *= min(1.0, 160.0 / max(length(v), 1.0)); w *= min(1.0, 25.0 / max(length(w), 1.0));
  }
  shoeV[f * 2u] = vec4f(v, 0.0); shoeV[f * 2u + 1u] = vec4f(w, 0.0);
  let bend = mix(0.0, W.p.w, hold);
  shoeP[f] = withShaft(f, shoeRigid(q, vec4f(x - qrot(q, com), bend), vec4f(on, shoeState(f), sc, look.shoeB[f].z + 0.6), open), on);
  let err = distance(x, W.p.xyz + qrot(W.q, com));
  diag[o] = vec4f(diag[o].x, err, 2.0, viol);
}
