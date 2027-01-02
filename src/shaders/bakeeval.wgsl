// 変形後の SDF を疎な3D距離場へ書き込む。粗い格子で表面近傍のブロックだけを選び、細かい格子を更新する
@bind var<storage, read> tab: array<f32>;
@bind var<storage, read> disp: array<vec4f>;
@bind var<uniform> shape: Shape;
@bind var<uniform> look: Look;
@bind var<storage, read> cloth: array<vec4f>;
@bind var<storage, read> pose: array<FootPose, 2>;
@bind var<storage, read> shoeP: array<ShoePose, 2>;
@bind var shoeT: texture_3d<f32>;
@bind var lin: sampler;
@bind var<storage, read_write> bricks: array<u32>;
@bind var<storage, read_write> args: array<atomic<u32>, 4>;

fn evalFoot(f: u32, p: vec3f) -> vec2f {
  span = SPAN; taut = look.texC[f].w > 0.5; let d = footSDF(f, p);
  var h = d.hull;
  // 布の浮きを距離場へ反映する。布が無い足では皮膚と同じ場を持たせ、更新ブロックを減らす
  if (look.texC[f].w < 0.5) { h = d.skin; }
  else if (abs(h) < 1.2) {
    let b = bodyInv(pose[f].bodyQ, pose[f].bodyP, p); let l = legInv(pose[f].legQ, pose[f].legP, p);
    let w = ramp(5.0, 9.0, l.y) * ramp(12.5, 9.5, b.z);
    let c = sockCoord(mix(sockRest(f, b), l, w));
    h -= mix(clothRead(f, c.x, c.y).x + 0.012, LEGCLOTH, ramp(LCUT - 2.0, LCUT, l.y));
  }
  // 甲革に触れる部分は、木型の内側まで弾性的に押し込む
  let S = shoeP[f];
  if (S.a.y > 0.5 && min(d.skin, h) < 0.7) {
    // 距離場の下端より沈んだ点も、下端からの深さを足して中底の下として扱う
    let q0 = shoeLocal(S, p); let q = vec3f(q0.x, max(q0.y, -0.05), q0.z); let sunk = q.y - q0.y;
    // 尾錠を外して開いた帯は足に触れないので、その高さでは皮膚を押さない
    let loose = SHOE_OPEN && S.o.y > 0.2 && dot(qrot(S.q, vec3f(0.0, 1.0, 0.0)), p - S.p.xyz) / S.a.z > S.o.z + S.o.w + ringH(S.o.z) - 2.9;
    if (shoeIn(q) && !loose) {
      let v = textureSampleLevel(shoeT, lin, shoeUV(f, q), 0.0); let cut = max(v.z, volCut);
      let e = vec2f(min(v.x, shoeSheet(v.y, cut, look.shoeB[f].x == 6.0)), v.y + sunk);
      // 甲革に覆われた範囲と中底より下では必ず内側に留め、履き口の外では緩める
      let open = max(ramp(-0.35, 0.05, cut) * ramp(-0.25, 0.1, q.y - insoleY(q.z, look.shoeB[f].y, look.shoeB[f].z)), 1.0 - ramp(0.965, 1.0, S.a.x));
      let c = e.y + 0.035 - max(e.x - 0.14, 0.0) * 1.6 * open;
      if (SHOE_OPEN && S.z.x > 0.0) { let give = 4.0 * ramp(0.02, 0.12, zipOpen(S.z, legInv(S.sq, S.sp, p).y)); return vec2f(max(d.skin, c + 0.02 - give), max(h, c - give)); }   // ファスナーを開いた革は、もう肌を押さえない
      return vec2f(max(d.skin, c + 0.02), max(h, c));
    }
  }
  return vec2f(d.skin, h);
}
