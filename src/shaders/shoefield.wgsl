// 靴の距離場。ch0 = 底・ヒール・金具, ch1 = 木型, ch2 = 切り取り線。戻り値 = (靴までの距離, 木型までの距離)
fn shoeDist(f: u32, q: vec3f) -> vec2f {
  let e = textureSampleLevel(shoeT, lin, shoeUV(f, q), 0.0);
  return vec2f(min(max(e.x, volCut), shoeSheet(e.y, max(e.z, volCut), look.shoeB[f].x == 6.0)), e.y);
}
struct ShoeR { reg: f32, k: f32 }
// 焼き込んだ区分の番号は補間できない。最寄りの1点で決めると境目が格子の階段になるので、周りの点の多数決で決める
fn shoeTag(f: u32, q: vec3f) -> u32 {
  let u = (q - SHOE0) / SVOX - 0.5; let b = vec3i(floor(u)); let t = u - floor(u);
  let hi = vec3i(i32(SNX), i32(SNY), i32(SNZ)) - 1; let o = vec3i(i32(f * SNX), 0, 0);
  let first = textureLoad(shoeT, clamp(b, vec3i(0), hi) + o, 0).w; var same = true;
  for (var i = 1; i < 8; i++) { if (textureLoad(shoeT, clamp(b + vec3i(i & 1, (i >> 1) & 1, i >> 2), vec3i(0), hi) + o, 0).w != first) { same = false; break; } }
  if (same) { return u32(first + 0.5); }
  // 三次の重みで 64 点を数える。境目のそばの画素だけが通る
  let wx = tagw(t.x); let wy = tagw(t.y); let wz = tagw(t.z); var n = array<f32, 8>(); var band = 0.0;
  for (var k = 0; k < 4; k++) { for (var j = 0; j < 4; j++) { for (var i = 0; i < 4; i++) {
    let v = u32(textureLoad(shoeT, clamp(b + vec3i(i, j, k) - 1, vec3i(0), hi) + o, 0).w + 0.5); let w = wx[i] * wy[j] * wz[k];
    n[v & 7u] += w; if (v >= 8u) { band += w; }
  } } }
  var r = 0u; for (var i = 1u; i < 7u; i++) { if (n[i] > n[r]) { r = i; } }
  return r + select(0u, 8u, band > 0.5);
}
fn tagw(t: f32) -> vec4f { let s = 1.0 - t; return vec4f(s * s * s, 4.0 - 6.0 * t * t + 3.0 * t * t * t, 4.0 - 6.0 * s * s + 3.0 * s * s * s, t * t * t) / 6.0; }
// 材質区分を距離場から読む: 0 甲革 1 中敷・内張り 2 本底 3 ヒール 4 帯 5 飾り 6 金具
fn shoeRegion(f: u32, q: vec3f, n: vec3f) -> ShoeR {
  let e = textureSampleLevel(shoeT, lin, shoeUV(f, q), 0.0); let kind = look.shoeB[f].x;
  let tag = shoeTag(f, q - n * 0.05);
  var reg = f32(tag & 7u); let cut = max(e.z, volCut); let sheet = shoeSheet(e.y, cut, kind == 6.0);
  if (sheet < e.x) { reg = select(0.0, 4.0, tag >= 8u); if (reg == 0.0 && e.y < 0.10) { reg = 1.0; } }
  else if (reg == 2.0 && kind != 6.0 && q.y > insoleY(q.z, look.shoeB[f].y, look.shoeB[f].z) - 0.12 && (kind == 3.0 || kind == 9.0 || kind == 10.0 || (n.y > 0.3 && e.y < 0.12))) { reg = 1.0; }
  // 甲革の外へ張り出した底の縁は、中敷ではなくコバ
  else if (reg == 1.0 && e.y > 0.12 && kind != 3.0 && kind != 6.0 && kind != 9.0 && kind != 10.0) { reg = 2.0; }
  return ShoeR(reg, select(cut, e.z, volZip > -1e3));   // 開いたファスナーの縁は、履き口の縁取りと分ける
}
