// 物理カーネルで共有する設定と、靴の中底形状
struct Motion {
  mode: f32, time: f32, amount: f32, gait: f32,   // time = 速さを掛けて積み上げた位相, gait = 歩き始めの度合い
  dt: f32, substeps: f32, gravity: f32, load: f32,
  muscle: f32, damping: f32, friction: f32, tissue: f32,
  man: vec4f,        // 手動: 足首, 趾屈曲, 趾開き, かかと上げ
  man2: vec4f,       // 重心移動, リセット, 段階, 床が後ろへ流れる速さ(cm/s)
  grab: vec4f,       // 外力の作用点(足ローカル), w = 対象の足 (-1 = 無し)
  grabF: vec4f,      // 外力
  shoe: array<vec4f, 2>,   // ヒール高, 前底厚, 装着率, 有無
  step: vec4f,       // 着脱: 姿勢の度合い, 右足が受け持つ体重, モデル立ちの度合い
  seatA: array<vec4f, 2>,  // 座る動作: 前後, 高さ, 足底の傾き, すねの傾き
  seatB: array<vec4f, 2>,  // 趾の反り, 体重, 左右, すねの横の傾き
  seatC: vec4f,      // 太ももの後ろへの傾き(右, 左), 度合い, 座る動作の最中か
  plant: vec4f,      // 床に着いた足が、歩幅の変化で目標から離れた分(右, 左)と、踏み直す高さ(右, 左)
}

