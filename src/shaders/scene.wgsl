// 距離場ボリュームの標本化とレイマーチング

struct Ray { o: vec3f, d: vec3f }

const VEXT = vec3f(f32(CNX), f32(CNY), f32(CNZ)) * 4.0 * VOX;

fn volUV(f: u32, q: vec3f) -> vec3f {
  let h = 0.5 / (f32(CNX) * 4.0);
  let x = clamp(q.x / VEXT.x, h, 1.0 - h);
  return vec3f((x + f32(f)) * 0.5, q.y / VEXT.y, q.z / VEXT.z);
}
fn coarseUV(f: u32, q: vec3f) -> vec3f {
  let h = 0.5 / f32(CNX);
  let x = clamp(q.x / VEXT.x, h, 1.0 - h);
  return vec3f((x + f32(f)) * 0.5, q.y / VEXT.y, q.z / VEXT.z);
}
// p は足ローカル。x = 皮膚, y = 布の外包
fn volD(f: u32, p: vec3f) -> vec2f {
  let q = p - pose[f].vol.xyz;
  let c = textureSampleLevel(coarseT, lin, coarseUV(f, q), 0.0).xy;
  let m = min(c.x, c.y);
  if (m > 0.24) { return c - 0.14; }
  if (max(c.x, c.y) < -0.24) { return c + 0.14; }
  return textureSampleLevel(fineT, lin, volUV(f, q), 0.0).xy;
}

// 手動の三次 B-spline。ハードウェア補間の 8bit 重みでは光沢に縞が出るため、法線だけは厳密に求める
fn volGrad(f: u32, p: vec3f, ch: u32) -> vec4f {
  let q = (p - pose[f].vol.xyz) / VOX - 0.5;
  let b = floor(q); let t = q - b;
  let wx = bsw(t.x); let wy = bsw(t.y); let wz = bsw(t.z);
  let dx = bswd(t.x); let dy = bswd(t.y); let dz = bswd(t.z);
  let hi = vec3i(i32(CNX) * 4 - 1, i32(CNY) * 4 - 1, i32(CNZ) * 4 - 1);
  var g = vec4f(0.0);
  for (var k = 0; k < 4; k++) { for (var j = 0; j < 4; j++) {
    var a = 0.0; var ad = 0.0;
    for (var i = 0; i < 4; i++) {
      let c = clamp(vec3i(b) + vec3i(i, j, k) - 1, vec3i(0), hi);
      let v = textureLoad(fineT, vec3i(c.x + i32(f) * i32(CNX) * 4, c.yz), 0)[ch];
      a += wx[i] * v; ad += dx[i] * v;
    }
    g += vec4f(ad * wy[j] * wz[k], a * dy[j] * wz[k], a * wy[j] * dz[k], a * wy[j] * wz[k]);
  } }
  return vec4f(g.xyz / VOX, g.w);
}

fn boxHit(o: vec3f, d: vec3f, lo: vec3f, hi: vec3f) -> vec2f {
  let inv = 1.0 / select(d, vec3f(1e-6), abs(d) < vec3f(1e-6));
  let a = (lo - o) * inv; let b = (hi - o) * inv;
  let mn = min(a, b); let mx = max(a, b);
  return vec2f(max(max(mn.x, mn.y), mn.z), min(min(mx.x, mx.y), mx.z));
}

// 足1本との交差。戻り値は足ローカルの距離(cm)、外れたら負
fn marchFoot(f: u32, o: vec3f, d: vec3f, t0: f32, t1: f32, ch: u32, steps: i32, top: f32) -> f32 {
  let lo = pose[f].vol.xyz;
  let bx = boxHit(o, d, lo + 0.1, vec3f(lo.x + VEXT.x - 0.1, min(lo.y + VEXT.y - 0.1, top), lo.z + VEXT.z - 0.1));
  var t = max(t0, bx.x); let te = min(t1, bx.y);
  if (t >= te) { return -1.0; }
  var pd = 1.0;
  for (var i = 0; i < steps; i++) {
    let v = volD(f, o + d * t);
    let h = select(v.x, v.y, ch == 1u);
    if (h < 0.0012) {
      if (h < 0.0 && i > 0) { t += h; }
      return max(t, 1e-4);   // 形状の内側から始まる光線も「遮蔽あり」として扱う
    }
    t += max(h * 0.92, 0.004);
    if (t > te) {
      // 布は皮膚のすぐ外にあるので、終点(皮膚)に届いたなら必ず布を通っている
      if (ch == 1u && t1 <= bx.y) { return te; }
      return -1.0;
    }
    pd = h;
  }
  return select(-1.0, t, pd < 0.05);
}
