// 床材: 大理石 / 木材 / ガラス / 布 / シームレス紙
struct FloorSurf { albedo: vec3f, rough: f32, n: vec3f, coat: f32, metal: f32 }

fn floorSurface(p: vec2f, px: f32) -> FloorSurf {
  let kind = u32(look.floorA.w); let tint = look.floorA.xyz;
  var o = FloorSurf(tint, 0.5, vec3f(0.0, 1.0, 0.0), 0.0, 0.0);
  let q = vec3f(p.x, 0.0, p.y);
  if (kind == 0u) {
    // 大理石: ゆがませた細い脈と、雲状の濃淡
    let w = vec3f(fbm(q * 0.045 + 3.0, 5), 0.0, fbm(q * 0.045 + 19.0, 5));
    let a = abs(fbm(q * 0.035 + w * 2.2, 5));
    let b = abs(fbm(q * 0.11 + w * 3.0 + 31.0, 4));
    let v = pow(sat(1.0 - a * 9.0), 3.0) * 0.55 + pow(sat(1.0 - b * 12.0), 4.0) * 0.22;
    let cloud = fbm(q * 0.06 + w, 4);
    o.albedo = tint * (0.93 + 0.13 * cloud) * mix(vec3f(1.0), vec3f(0.42, 0.41, 0.42), v);
    o.rough = 0.36; o.coat = 1.0;
  } else if (kind == 1u) {
    // 木材: 幅12cmの板。年輪の断面と導管
    let bw = 13.0; let row = floor(p.x / bw); let h = hash3(vec3i(i32(row), 7, 3));
    let zz = p.y + h.x * 170.0; let brd = floor(zz / 120.0); let h2 = hash3(vec3i(i32(row), i32(brd), 11));
    let lx = p.x - (row + 0.5) * bw; let lz = zz - brd * 120.0;
    let g = vec3f(lx + h2.x * 40.0, h2.y * 20.0, lz * 0.045);
    let ring = length(vec2f(g.x - 40.0 * h2.x + 8.0 * (h2.z - 0.5), 5.0 + 3.0 * h2.y + 2.0 * fbm(vec3f(lx * 0.05, h2.x * 9.0, lz * 0.025), 3)));
    let rr = ring * 1.5 + 0.5 * fbm(vec3f(lx * 0.9, h2.y * 5.0, lz * 0.05), 3);
    let band = pow(0.5 + 0.5 * sin(rr * TAU), 1.6);
    let fib = fbm(vec3f(lx * 16.0, h2.x * 30.0, lz * 0.35), 3);
    let pore = ramp(0.30, 0.62, vnoise(vec3f(lx * 24.0, 3.0, lz * 1.1))) * ramp(0.1, 0.03, px);
    o.albedo = tint * (0.80 + 0.22 * h2.z) * (1.0 - 0.26 * band) * (1.0 + 0.16 * fib) * (1.0 - 0.30 * pore);
    let edge = min(bw * 0.5 - abs(lx), min(lz, 120.0 - lz));
    let gap = ramp(0.02 + px, 0.08 + px, edge);
    o.albedo *= mix(0.25, 1.0, gap);
    o.rough = 0.42 + 0.1 * band; o.coat = 0.55 * gap;
    o.n = normalize(vec3f(fib * 0.012 + sign(lx) * 0.25 * (1.0 - ramp(0.0, 0.16, edge)) * ramp(0.1, 0.02, px), 1.0, 0.0));
  } else if (kind == 2u) {
    // 曇りのない黒ガラス
    o.albedo = tint * 0.06; o.rough = 0.5; o.coat = 1.0;
  } else if (kind == 3u) {
    // サテン布: 緩やかなひだと織り目
    let e = 0.15; 
    let h0 = clothH(q); let hx = clothH(q + vec3f(e, 0.0, 0.0)); let hz = clothH(q + vec3f(0.0, 0.0, e));
    let near = ramp(6.0, 16.0, min(length(p - vec2f(0.0, frame.jitter.w) - frame.foot[0].xy - vec2f(0.0, 11.0)), length(p - vec2f(0.0, frame.jitter.w) - frame.foot[1].xy - vec2f(0.0, 11.0))));
    o.n = normalize(vec3f(-(hx - h0) / e * mix(0.25, 1.0, near), 1.0, -(hz - h0) / e * mix(0.25, 1.0, near)));
    o.albedo = tint * (0.95 + 0.05 * sin(p.x * 90.0) * ramp(0.02, 0.006, px)); o.rough = 0.38;
  } else {
    o.albedo = tint * (1.0 + 0.02 * fbm(q * 3.0, 3)); o.rough = 0.62;
  }
  return o;
}
fn clothH(q: vec3f) -> f32 {
  let w = vnoise(q * 0.05 + 2.0) * 5.0;
  return 0.9 * fbm(vec3f(q.x * 0.09 + w * 0.12, 0.0, q.z * 0.03 + w * 0.1), 3) + 0.25 * vnoise(vec3f(q.x * 0.22 + w * 0.3, 5.0, q.z * 0.08));
}
