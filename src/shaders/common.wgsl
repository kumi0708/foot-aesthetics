// 共通の数学関数・乱数・ノイズ
const PI = 3.14159265358979;
const TAU = 6.28318530717959;

fn sat(x: f32) -> f32 { return clamp(x, 0.0, 1.0); }
fn sq(x: f32) -> f32 { return x * x; }
fn lum(c: vec3f) -> f32 { return dot(c, vec3f(0.2126, 0.7152, 0.0722)); }

fn qrot(q: vec4f, v: vec3f) -> vec3f {
  let t = 2.0 * cross(q.xyz, v);
  return v + q.w * t + cross(q.xyz, t);
}
fn qinv(q: vec4f) -> vec4f { return vec4f(-q.xyz, q.w); }
fn qmul(a: vec4f, b: vec4f) -> vec4f {
  return vec4f(a.w * b.xyz + b.w * a.xyz + cross(a.xyz, b.xyz), a.w * b.w - dot(a.xyz, b.xyz));
}
fn qaxis(axis: vec3f, ang: f32) -> vec4f { return vec4f(axis * sin(ang * 0.5), cos(ang * 0.5)); }

// 3次の滑らかな最小値。2次微分まで連続なので、ハイライトに継ぎ目が出ない
fn smin(a: f32, b: f32, k: f32) -> f32 {
  let h = max(k - abs(a - b), 0.0) / k;
  return min(a, b) - h * h * h * k * (1.0 / 6.0);
}
fn smax(a: f32, b: f32, k: f32) -> f32 { return -smin(-a, -b, k); }

fn pcg(v: u32) -> u32 {
  let s = v * 747796405u + 2891336453u;
  let w = ((s >> ((s >> 28u) + 4u)) ^ s) * 277803737u;
  return (w >> 22u) ^ w;
}
fn pcg3(vin: vec3u) -> vec3u {
  var v = vin * 1664525u + 1013904223u;
  v.x += v.y * v.z; v.y += v.z * v.x; v.z += v.x * v.y;
  v ^= v >> vec3u(16u);
  v.x += v.y * v.z; v.y += v.z * v.x; v.z += v.x * v.y;
  return v;
}
fn hash3(p: vec3i) -> vec3f { return vec3f(pcg3(bitcast<vec3u>(p))) * (1.0 / 4294967296.0); }
fn hash1(p: vec3i) -> f32 { return hash3(p).x; }

fn vnoise(p: vec3f) -> f32 {
  let i = vec3i(floor(p));
  let f = fract(p);
  let u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
  let a = mix(hash1(i), hash1(i + vec3i(1, 0, 0)), u.x);
  let b = mix(hash1(i + vec3i(0, 1, 0)), hash1(i + vec3i(1, 1, 0)), u.x);
  let c = mix(hash1(i + vec3i(0, 0, 1)), hash1(i + vec3i(1, 0, 1)), u.x);
  let d = mix(hash1(i + vec3i(0, 1, 1)), hash1(i + vec3i(1, 1, 1)), u.x);
  return mix(mix(a, b, u.y), mix(c, d, u.y), u.z) * 2.0 - 1.0;
}
fn fbm(p0: vec3f, oct: i32) -> f32 {
  var p = p0; var a = 0.5; var s = 0.0;
  for (var i = 0; i < oct; i++) {
    s += a * vnoise(p);
    p = vec3f(0.8 * p.x + 0.6 * p.z, p.y, -0.6 * p.x + 0.8 * p.z) * 2.03 + 17.3;
    a *= 0.5;
  }
  return s;
}
// 最近点までの距離 F1, F2 とセルID
fn worley(p: vec3f) -> vec3f {
  let b = vec3i(floor(p)); let f = fract(p);
  var f1 = 9.0; var f2 = 9.0; var id = 0.0;
  for (var k = -1; k <= 1; k++) { for (var j = -1; j <= 1; j++) { for (var i = -1; i <= 1; i++) {
    let o = vec3i(i, j, k);
    let h = hash3(b + o);
    let r = vec3f(o) + h - f;
    let d = dot(r, r);
    if (d < f1) { f2 = f1; f1 = d; id = h.x; } else if (d < f2) { f2 = d; }
  } } }
  return vec3f(sqrt(f1), sqrt(f2), id);
}

// 直交基底 (Duff et al.)
fn basis(n: vec3f) -> mat3x3f {
  let s = select(-1.0, 1.0, n.z >= 0.0);
  let a = -1.0 / (s + n.z);
  let b = n.x * n.y * a;
  return mat3x3f(vec3f(1.0 + s * n.x * n.x * a, s * b, -s * n.x), vec3f(b, s + n.y * n.y * a, -n.y), n);
}

// 端点の大小を問わない滑らかな階段
fn ramp(a: f32, b: f32, x: f32) -> f32 { let t = clamp((x - a) / (b - a), 0.0, 1.0); return t * t * (3.0 - 2.0 * t); }
