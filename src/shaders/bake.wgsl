// 粗い格子の更新と、細かく更新するブロックの選別
@bind var coarseOut: texture_storage_3d<VOLFMT, write>;

// 甲革の縁から十分に内側で、完全に覆われて見えないブロックか
fn underShoe(f: u32, p: vec3f) -> bool {
  let S = shoeP[f]; if (S.a.y < 0.5 || S.a.x < 0.999 || look.shoeA[f].w == 4.0 || look.shoeB[f].x == 9.0) { return false; }
  let q = shoeLocal(S, p); if (!shoeIn(q)) { return false; }
  let v = textureSampleLevel(shoeT, lin, shoeUV(f, q), 0.0); return max(v.z, volCut) < -0.6 && v.y < 0.6;
}
@compute @workgroup_size(4, 4, 4)
fn coarse(@builtin(global_invocation_id) g: vec3u) {
  let f = g.x / CNX;
  let c = vec3u(g.x % CNX, g.yz);
  let p = pose[f].vol.xyz + (vec3f(c) + 0.5) * VOX * 4.0;
  let d = evalFoot(f, p);
  textureStore(coarseOut, g, vec4f(d, 0.0, 0.0));
  // 継ぎ目より上は下腿の距離場が受け持つ
  if (max(d.x, d.y) > -0.5 && min(d.x, d.y) < 0.53 && belowSeam(f, p)) {
    let i = atomicAdd(&args[0], 1u);
    // 最上位の印は、表面が通らないブロック。動作中は粗い格子の補間で済ませる
    let away = min(abs(d.x), abs(d.y)) > 0.42;
    if (i < arrayLength(&bricks)) { bricks[i] = g.x | (g.y << 10u) | (g.z << 20u) | select(0u, 0x40000000u, away) | select(0u, 0x80000000u, underShoe(f, p)); }
  }
}

fn belowSeam(f: u32, p: vec3f) -> bool { let l = legInv(pose[f].legQ, pose[f].legP, p); return l.y < max(seamY(seamTilt(f), l), LCUT) + 0.9; }
// 1次元あたり 65535 の上限を超えないよう、64列の2次元ディスパッチへ直す
@compute @workgroup_size(1)
fn prep() {
  let n = min(atomicLoad(&args[0]), arrayLength(&bricks));
  atomicStore(&args[3], n);
  atomicStore(&args[0], 64u); atomicStore(&args[1], (n + 63u) / 64u); atomicStore(&args[2], 1u);
}
