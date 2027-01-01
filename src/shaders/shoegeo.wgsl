// 中底の側面形。踵座・ふまず・前足部の3区間を滑らかにつなぐ。物理の接地面と靴の造形で共有する
// 足首に巻く帯のある靴か
fn shoeRing(B: vec4f, strap: f32) -> bool { return B.x == 3.0 || B.x == 9.0 || (strap > 0.55 && (B.x == 1.0 || B.x == 2.0 || B.x == 4.0 || B.x == 5.0 || B.x == 8.0)); }
fn heelZ(H: f32) -> f32 { return 16.2 - sqrt(max(13.4 * 13.4 - H * H, 1.0)); }
fn insoleY(z: f32, H: f32, plat: f32) -> f32 {
  let zh = heelZ(H); let t = sat((z - zh - 0.8) / (15.4 - zh));
  let s = 1.0 - t * t * (3.0 - 2.0 * t);
  return plat + mix(1.0 - t, s, 0.62) * H + 0.3 * sq(sat((z - 18.5) / 6.0));
}
// 靴ローカルの中底に対する、足ローカルの点の接地高。靴が無い場所では床(0)
fn groundAt(sh: vec4f, S: ShoePose, x: vec3f) -> f32 {
  if (sh.w < 0.5) { return 0.0; }
  let b = S.p.xyz + qrot(S.q, vec3f(0.0, 0.0, 16.2)) - vec3f(0.0, 0.0, 16.2);
  let z = (x.z - b.z) / max(S.a.z, 0.5);
  if (sh.z < 0.999) {
    let I0 = insoleY(z, sh.x, sh.y);
    if (abs(x.x - b.x) > 4.6 || z < heelZ(sh.x) - 2.6 || z > 25.5 || x.y < I0 - 1.0) { return 0.0; }
    return I0;
  }
  // 履いている間は、靴とともに傾く中底までの高さを使う
  if (S.a.y > 0.5) { let q = shoeLocal(S, x); return x.y + (insoleY(q.z, sh.x, sh.y) - q.y) * S.a.z; }
  return insoleY(z, sh.x, sh.y);
}
// 骨の接触点は静止位置から中底の対応点が決まる。靴の姿勢を経由しないので発振しない
fn boneGround(sh: vec4f, S: ShoePose, x: vec3f, rz: f32) -> f32 {
  if (sh.w < 0.5 || sh.z < 0.999) { return groundAt(sh, S, x); }
  return insoleY(select(rz, 16.2 - (16.2 - rz) * sqrt(max(1.0 - sq(sh.x / 13.4), 0.0)), rz < 16.2), sh.x, sh.y);
}
