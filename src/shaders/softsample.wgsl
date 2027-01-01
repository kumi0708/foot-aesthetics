// 軟組織格子の配置と、変位の滑らかな標本化
const SBX = 9; const SBY = 4; const SBZ = 19;         // 足底〜足部下層
const STX = 5; const STY = 4; const STZ = 6;          // 各趾
const SB = 684; const ST = 120; const SN = 1284;
const SB0 = vec3f(-4.4, -0.15, -0.2); const SBH = vec3f(1.1, 0.8, 1.1);

fn toeGrid0(i: u32) -> vec3f { let k = shape.nailH[i].w * 20.0; return vec3f(-1.2 * k, -1.15 * k, 1.5); }
fn toeGridH(i: u32) -> vec3f { let k = shape.nailH[i].w * 20.0; return vec3f(0.6 * k, 0.5 * k, (shape.toeLen[i / 4u][i % 4u] + 0.2 - 1.5) / 5.0); }

// 軸方向は二次 B-spline、高さ方向は線形。面の折れ目を作らずに変位を読む
fn softRead(base: i32, n: vec3i, g: vec3f) -> vec4f {
  let c = clamp(g, vec3f(0.0), vec3f(n - 1));
  let ix = i32(floor(c.x + 0.5)); let iz = i32(floor(c.z + 0.5));
  let fx = c.x + 0.5 - f32(ix); let fz = c.z + 0.5 - f32(iz);
  let wx = vec3f(0.5 * sq(1.0 - fx), 0.75 - sq(fx - 0.5), 0.5 * fx * fx);
  let wz = vec3f(0.5 * sq(1.0 - fz), 0.75 - sq(fz - 0.5), 0.5 * fz * fz);
  let iy = min(i32(floor(c.y)), n.y - 2); let fy = c.y - f32(iy);
  let ty = fy * fy * (3.0 - 2.0 * fy);
  var r = vec4f(0.0);
  for (var k = 0; k < 3; k++) { let z = clamp(iz + k - 1, 0, n.z - 1);
    for (var i = 0; i < 3; i++) { let x = clamp(ix + i - 1, 0, n.x - 1);
      let o = base + x + n.x * (iy + n.y * z);
      r += wx[i] * wz[k] * mix(disp[o], disp[o + n.x], ty);
  } }
  return r;
}
fn softBody(f: u32, b: vec3f) -> vec4f {
  return softRead(i32(f) * SN, vec3i(SBX, SBY, SBZ), (b - SB0) / SBH);
}
fn softToe(f: u32, i: u32, q: vec3f) -> vec4f {
  return softRead(i32(f) * SN + SB + i32(i) * ST, vec3i(STX, STY, STZ), (q - toeGrid0(i)) / toeGridH(i));
}
