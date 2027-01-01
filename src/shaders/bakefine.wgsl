// 細かい格子の更新。選ばれたブロックだけを計算する
@bind var<uniform> frame: Frame;
@bind var coarseT: texture_3d<f32>;
@bind var fineOut: texture_storage_3d<VOLFMT, write>;

@compute @workgroup_size(4, 4, 4)
fn fine(@builtin(workgroup_id) w: vec3u, @builtin(local_invocation_id) l: vec3u) {
  let bi = w.y * 64u + w.x;
  if (bi >= atomicLoad(&args[3])) { return; }
  let b = bricks[bi];
  let bc = vec3u(b & 1023u, (b >> 10u) & 1023u, (b >> 20u) & 1023u);
  let g = bc * 4u + l;
  let f = bc.x / CNX;
  let p = pose[f].vol.xyz + (vec3f(vec3u((bc.x % CNX) * 4u + l.x, g.yz)) + 0.5) * VOX;
  textureStore(fineOut, g, vec4f(evalFoot(f, p), 0.0, 0.0));
}

// 画面の外か、足の内部を通らないと視点から届かないブロックか。中心から視点へ向かう線が体内に入っていれば隠れている
fn unseen(f: u32, p: vec3f) -> bool {
  let c = frame.viewProj * vec4f(fromFoot(f, p), 1.0); if (c.w > 1.0 && any(abs(c.xy) > vec2f(c.w * 1.03 + 1.5 * frame.viewProj[1][1]))) { return true; }
  let v = normalize(toFoot(f, frame.camPos.xyz) - p); let e = vec3f(f32(CNX), f32(CNY), f32(CNZ)) * 4.0 * VOX;
  for (var i = 0; i < 3; i++) {
    let u = (p + v * (0.9 + 0.8 * f32(i)) - pose[f].vol.xyz) / e; if (any(u < vec3f(0.02)) || any(u > vec3f(0.98))) { return false; }
    if (textureSampleLevel(coarseT, lin, vec3f((u.x + f32(f)) * 0.5, u.yz), 0.0).x < -0.42) { return true; }
  }
  return false;
}
// 動作中の更新: ブロック内の 3×3×3 点だけを評価し、残りの画素は三線形で補う。
// 視点から見えないブロックと表面が通らないブロックは、粗い格子の値をそのまま補間する(影・反射も、離れた面には粗い格子を使っている)
var<workgroup> smp: array<vec2f, 27>;
@compute @workgroup_size(4, 4, 4)
fn fineFast(@builtin(workgroup_id) w: vec3u, @builtin(local_invocation_id) l: vec3u, @builtin(local_invocation_index) li: u32) {
  let bi = w.y * 64u + w.x; let b = bricks[min(bi, arrayLength(&bricks) - 1u)]; let live = bi < atomicLoad(&args[3]);
  let bc = vec3u(b & 1023u, (b >> 10u) & 1023u, (b >> 20u) & 1023u); let f = bc.x / CNX;
  let o = pose[f].vol.xyz + (vec3f(vec3u(bc.x % CNX, bc.yz) * 4u) + 0.5) * VOX;
  let away = (b & 0x40000000u) != 0u; let under = (b & 0x80000000u) != 0u; let hidden = under || away || unseen(f, o + 1.5 * VOX);
  if (li < 27u && live && !hidden) { smp[li] = evalFoot(f, o + vec3f(vec3u(li % 3u, (li / 3u) % 3u, li / 9u)) * 1.5 * VOX); }
  workgroupBarrier();
  if (!live) { return; }
  if (hidden) {
    let x = clamp((f32((bc.x % CNX) * 4u + l.x) + 0.5) / f32(CNX * 4u), 0.5 / f32(CNX), 1.0 - 0.5 / f32(CNX));
    let c = textureSampleLevel(coarseT, lin, vec3f((x + f32(f)) * 0.5, (vec2f(bc.yz * 4u + l.yz) + 0.5) / vec2f(f32(CNY * 4u), f32(CNZ * 4u))), 0.0).xy;
    textureStore(fineOut, bc * 4u + l, vec4f(c + select(0.0, 0.04, under), 0.0, 0.0)); return;
  }
  let u = vec3f(l) / 1.5; let i = min(vec3u(u), vec3u(1u)); let t = u - vec3f(i); let k = i.x + i.y * 3u + i.z * 9u;
  let a = mix(mix(smp[k], smp[k + 1u], t.x), mix(smp[k + 3u], smp[k + 4u], t.x), t.y);
  let c = mix(mix(smp[k + 9u], smp[k + 10u], t.x), mix(smp[k + 12u], smp[k + 13u], t.x), t.y);
  textureStore(fineOut, bc * 4u + l, vec4f(mix(a, c, t.z), 0.0, 0.0));
}
