// 軟組織: 格子を四面体に分割し、XPBD の辺長・体積・骨への付着・接触拘束をヤコビ法で並列に解く
@bind var<uniform> mo: Motion;
@bind var<uniform> shape: Shape;
@bind var<storage, read> tab: array<f32>;
@bind var<storage, read> pose: array<FootPose, 2>;
@bind var<storage, read> shoeP: array<ShoePose, 2>;
@bind var<storage, read> srcP: array<vec4f>;
@bind var<storage, read_write> dstP: array<vec4f>;
@bind var<storage, read_write> vel: array<vec4f>;    // 前位置(xyz)
@bind var<storage, read_write> tgt: array<vec4f>;    // 骨に付いた目標位置, w = 皮膚からの深さ
@bind var<storage, read_write> disp: array<vec4f>;

struct Node { f: u32, part: i32, c: vec3i, n: vec3i, base: i32 }
fn node(id: u32) -> Node {
  var r: Node; r.f = id / u32(SN); let k = i32(id) - i32(r.f) * SN;
  var l = k; r.part = -1; r.n = vec3i(SBX, SBY, SBZ); r.base = i32(r.f) * SN;
  if (k >= SB) { r.part = (k - SB) / ST; l = (k - SB) % ST; r.n = vec3i(STX, STY, STZ); r.base += SB + r.part * ST; }
  r.c = vec3i(l % r.n.x, (l / r.n.x) % r.n.y, l / (r.n.x * r.n.y));
  return r;
}
fn idx(n: Node, c: vec3i) -> i32 { return n.base + c.x + n.n.x * (c.y + n.n.y * c.z); }
fn restOf(n: Node) -> vec3f {
  if (n.part < 0) { return SB0 + vec3f(n.c) * SBH; }
  return toeGrid0(u32(n.part)) + vec3f(n.c) * toeGridH(u32(n.part));
}
// 皮膚に近いほど軟らかく、骨に近いほど強く付着する
fn attach(n: Node) -> f32 {
  if (n.c.y == n.n.y - 1) { return 1.0; }
  if (n.part >= 0 && n.c.z == 0) { return 1.0; }
  return select(select(0.05, 0.14, n.c.y == 1), 0.5, n.c.y == 2) * mix(0.5, 2.0, mo.tissue);
}

@compute @workgroup_size(64)
fn predict(@builtin(global_invocation_id) g: vec3u) {
  if (g.x >= u32(2 * SN)) { return; }
  let n = node(g.x); let r = restOf(n); let P = pose[n.f];
  var w: vec3f; var depth: f32;
  if (n.part < 0) {
    w = bodyForward(P, r); depth = -loft(0u, r.x, r.y, r.z).d;
  } else {
    let i = u32(n.part);
    w = bodyForward(P, toeForward(P.toes[i], r)); depth = -loft(2u + i, r.x, r.y, r.z).d;
  }
  let old = tgt[g.x].xyz;
  tgt[g.x] = vec4f(w, depth);
  let x = srcP[g.x].xyz;
  var np = x + (x - vel[g.x].xyz) * mix(0.8, 0.3, mo.damping) ;
  // 骨と一緒に運ばれる分は慣性から除き、震えだけを残す
  np += (w - old) * 0.85;
  if (mo.man2.y > 0.5 || distance(np, w) > 1.6 || any(np != np)) { np = w; vel[g.x] = vec4f(w, 0.0); }
  else { vel[g.x] = vec4f(x + (w - old) * 0.85, 0.0); }
  if (i32(mo.grab.w) == i32(n.f)) {
    let d = np - mo.grab.xyz; np += mo.grabF.xyz * 0.00006 * exp(-dot(d, d) / 2.2);
  }
  dstP[g.x] = vec4f(np, 0.0);
}

fn vol6(a: vec3f, b: vec3f, c: vec3f, d: vec3f) -> f32 { return dot(cross(b - a, c - a), d - a); }

@compute @workgroup_size(64)
fn solve(@builtin(global_invocation_id) g: vec3u) {
  if (g.x >= u32(2 * SN)) { return; }
  let n = node(g.x); let me = idx(n, n.c);
  let x = srcP[me].xyz; let t = tgt[me];
  var dx = vec3f(0.0); var cnt = 0.0;
  // 辺長
  for (var k = 0; k < 6; k++) {
    var o = vec3i(0); o[k / 2] = select(-1, 1, (k & 1) == 1);
    let c = n.c + o; if (any(c < vec3i(0)) || any(c >= n.n)) { continue; }
    let j = idx(n, c); let d = srcP[j].xyz - x; let L = distance(tgt[j].xyz, t.xyz); let l = max(length(d), 1e-4);
    dx += d * (0.5 * (1.0 - L / l)) * 0.7; cnt += 1.0;
  }
  // 体積: 各セルを Kuhn 分割した6四面体のうち、自分を含むもの
  for (var cz = -1; cz <= 0; cz++) { for (var cy = -1; cy <= 0; cy++) { for (var cx = -1; cx <= 0; cx++) {
    let c = n.c + vec3i(cx, cy, cz);
    if (any(c < vec3i(0)) || any(c >= n.n - 1)) { continue; }
    let mine = vec3i(-cx, -cy, -cz);
    for (var p = 0; p < 6; p++) {
      let a0 = p / 2; let a1 = (a0 + 1 + (p & 1)) % 3;
      var v1 = vec3i(0); v1[a0] = 1; var v2 = v1; v2[a1] = 1; let v3 = vec3i(1);
      var who = -1;
      if (all(mine == vec3i(0))) { who = 0; } else if (all(mine == v1)) { who = 1; } else if (all(mine == v2)) { who = 2; } else if (all(mine == v3)) { who = 3; }
      if (who < 0) { continue; }
      let i0 = idx(n, c); let i1 = idx(n, c + v1); let i2 = idx(n, c + v2); let i3 = idx(n, c + v3);
      let A = srcP[i0].xyz; let B = srcP[i1].xyz; let C = srcP[i2].xyz; let D = srcP[i3].xyz;
      let V0 = vol6(tgt[i0].xyz, tgt[i1].xyz, tgt[i2].xyz, tgt[i3].xyz); let V = vol6(A, B, C, D);
      let g1 = cross(C - A, D - A); let g2 = cross(D - A, B - A); let g3 = cross(B - A, C - A); let g0 = -(g1 + g2 + g3);
      let s = dot(g0, g0) + dot(g1, g1) + dot(g2, g2) + dot(g3, g3);
      var gm = g0; if (who == 1) { gm = g1; } else if (who == 2) { gm = g2; } else if (who == 3) { gm = g3; }
      dx += gm * ((V0 - V) / max(s, 1e-5)); cnt += 0.55;
    }
  } } }
  var y = x + dx / max(cnt, 1.0) * 1.7;
  let a = attach(n);
  y = mix(y, t.xyz, select(a * 0.5, 1.0, a >= 1.0));
  // 接触: 皮膚からの深さに応じて圧縮され、床より下へは出ない
  let sh = mo.shoe[n.f];
  let gy = groundAt(sh, shoeP[n.f], y);
  let need = gy + t.w * 0.6;
  var pr = 0.0;
  if (t.w > -0.35 && y.y < need && a < 1.0) { pr = sat((need - t.y) / 0.42); y.y = need; y.x = mix(y.x, x.x, 0.3); y.z = mix(y.z, x.z, 0.3); }
  dstP[me] = vec4f(y, pr);
}

@compute @workgroup_size(64)
fn output(@builtin(global_invocation_id) g: vec3u) {
  if (g.x >= u32(2 * SN)) { return; }
  let n = node(g.x); let P = pose[n.f];
  var u = qrot(qinv(P.bodyQ), srcP[g.x].xyz - tgt[g.x].xyz);
  if (n.part >= 0) {
    let T = P.toes[n.part]; let s = restOf(n).z;
    let cy = cos(T.ang.w); let sy = sin(T.ang.w);
    u = vec3f(u.x * cy - u.z * sy, u.y, u.x * sy + u.z * cy);
    let a = T.ang.x * ramp(-0.75, 1.1, s) + T.ang.y * ramp(T.seg.x - 0.5, T.seg.x + 0.5, s) + T.ang.z * ramp(T.seg.y - 0.35, T.seg.y + 0.35, s);
    let c = cos(a); let si = sin(a);
    u = vec3f(u.x, u.y * c - u.z * si, u.y * si + u.z * c);
  }
  let l = length(u); if (l > 0.55) { u *= 0.55 / l; }
  disp[g.x] = vec4f(u, srcP[g.x].w);
}
