// 靴の剛体。装着中は足部に弾性拘束で保持され、着脱中は重力・床・足との接触だけで動く
@bind var<uniform> mo: Motion;
@bind var<uniform> shape: Shape;
@bind var<uniform> look: Look;
@bind var<storage, read> tab: array<f32>;
@bind var<storage, read> disp: array<vec4f>;
@bind var<storage, read> pose: array<FootPose, 2>;
@bind var<storage, read> poseShoe: array<FootPose, 2>;
@bind var<storage, read_write> shoeP: array<ShoePose, 2>;
@bind var<storage, read_write> shoeV: array<vec4f, 4>;    // 線速度, 角速度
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
// 長いブーツの、脚について動く部分。脱ぐときは筒を足首まで下ろしてから、短いブーツと同じ道筋で足を抜く
fn withShaft(f: u32, s: ShoePose, on: f32) -> ShoePose {
  var r = s; let D = look.shoeD[f]; if (D.x < 1.0) { return r; }
  let P = pose[f]; let Q = poseShoe[f];
  r.lq = qmul(Q.legQ, qinv(P.legQ)); r.lp = vec4f(Q.legP.xyz - qrot(r.lq, P.legP.xyz), Q.legP.y);
  let down = ramp(0.985, 0.925, on);   // 先に脚の側の筒を足首まで下ろし、続けて靴の側を縮める。重なると履き口だけが輪になって残る
  r.b = vec4f(ramp(0.82, 0.90, on), mix(D.x, BLB, down), select(10.6 + 3.4 * ramp(0.90, 0.925, on), 19.6, on > 0.925), ramp(0.93, 0.88, on)); return r;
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
  return withShaft(f, ShoePose(q, vec4f(o, clamp(bend, -0.25, 1.15)), vec4f(1.0, shoeState(f), look.shoeC[f].w, look.shoeB[f].z + 0.6), vec4f(0.0), ID, vec4f(0.0), vec4f(0.0)), 1.0);
}
// 装着率から、履き口の広がりと足首の帯の開きを決める。足が抜けたら革は元の形へ戻り、外した帯は開いたまま残る
fn openOf(f: u32, on: f32) -> vec4f {
  let B = look.shoeB[f]; let u = 1.0 - on; let k = select(select(0.15, -0.60, B.x == 6.0), -0.65, isBoot(B.x));
  let tall = look.shoeD[f].x > 1.0;   // 長いブーツは筒を下ろしてから開き、足が抜けきるまで閉じない
  return vec4f(k * select(ramp(0.0, 0.07, u) * ramp(0.80, 0.62, u), ramp(0.10, 0.16, u) * ramp(0.92, 0.78, u), tall), 1.15 * f32(shoeRing(B, look.shoeC[f].z)) * ramp(0.0, 0.10, u), B.y, B.z);
}
fn rotq(q: vec4f, w: vec3f) -> vec4f { return normalize(q + 0.5 * vec4f(w * q.w + cross(w, q.xyz), -dot(w, q.xyz))); }

@compute @workgroup_size(1)
fn main(@builtin(global_invocation_id) gid: vec3u) {
  let f = gid.x; let kind = look.shoeB[f].x; let o = f * 8u + 6u;
  let rest = ShoePose(vec4f(0.0, 0.0, 0.0, 1.0), vec4f(0.0), vec4f(1.0, 0.0, max(look.shoeC[f].w, 0.5), look.shoeB[f].z + 0.6), vec4f(0.0), ID, vec4f(0.0), vec4f(0.0));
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
  shoeP[f] = withShaft(f, ShoePose(q, vec4f(x - qrot(q, com), bend), vec4f(on, shoeState(f), sc, look.shoeB[f].z + 0.6), open, ID, vec4f(0.0), vec4f(0.0)), on);
  let err = distance(x, W.p.xyz + qrot(W.q, com));
  diag[o] = vec4f(diag[o].x, err, 2.0, viol);
}
