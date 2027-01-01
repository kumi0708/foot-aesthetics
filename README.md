# Foot Aesthetics

日本語 | [English](README.en.md)

足の造形・肌・爪・タイツ・靴・ジュエリーを、数式とシェーダーと GPU 物理演算だけで描くリアルタイム作品です。3Dモデル、画像テクスチャ、既製アニメーションは一切使っていません。

**[ブラウザで動かす](https://kumi0708.github.io/foot-aesthetics/)**（WebGPU 対応のブラウザが必要です。M2 の Mac の Chrome で確認）

![Luxury Fashion](docs/images/luxury.jpg)

| ![Natural Beauty](docs/images/natural.jpg) | ![Silk Elegance](docs/images/silk.jpg) |
|:---:|:---:|
| Natural Beauty | Silk Elegance |
| ![Motion Beauty](docs/images/motion.jpg) | ![Sculptural Beauty](docs/images/sculpture.jpg) |
| Motion Beauty | Sculptural Beauty |

このページの画像は、すべてこのプログラムの実際の出力か、GPU 内のデータをそのまま図にしたものです（JPEG へ変換）。

**目次**: [技術の全体像](#技術の全体像) ・ [形](#形-距離場で足を作る) ・ [物理](#物理-骨から布まで-gpu-で解く) ・ [描画](#描画-1フレームができるまで) ・ [素材](#素材-数式で描く質感) ・ [靴](#靴-足から木型を作る) ・ [光と床](#光と床) ・ [動かし方](#動かし方) ・ [実測値](#実測値) ・ [制約](#未達と制約)

## 技術の全体像

```mermaid
flowchart TB
  subgraph S1["動きと形"]
    direction LR
    A["設定・入力・カメラ<br>（CPU）"]
    B["物理演算<br>骨・軟組織・布・靴・鎖"]
    C["距離場の更新<br>1 mm の 3D 格子"]
    A --> B --> C
  end
  subgraph S2["描画"]
    direction LR
    D["レイマーチング<br>見える面と材質"]
    E["照明<br>面光源・間接光・皮下散乱"]
    F["雑音の除去と<br>時間方向の積み上げ"]
    G["現像<br>被写界深度・AgX"]
    D --> E --> F --> G
  end
  S1 --> S2
```

| 分野 | 使っている技術 |
|---|---|
| 基盤 | WebGPU（WGSL の計算シェーダー）、TypeScript、Vite。Three.js はカメラ操作と行列計算だけに使用 |
| 形 | 符号付き距離場（SDF）、断面を B-spline でつないだ造形、表面近くだけを更新する疎な 3D 距離場 |
| 物理 | XPBD（骨・軟組織・布・鎖）、剛体、形状合わせ。すべて GPU で計算 |
| 光 | 矩形面光源、GGX、クリアコート、1回反射の間接光、Burley の皮下散乱、宝石の屈折・全反射・分散 |
| 雑音と解像度 | 時間蓄積、à-trous フィルタ、時間方向の高解像化。静止すると 700 枚まで積み上げ |
| 仕上げ | レンズの積分による被写界深度、ブルーム、AgX の階調 |

CPU が担当するのは、画面・入力・カメラ・設定・GPU リソースの管理です。形状の基になる係数表も、設定を変えたときに CPU で組み立てます。

## 形: 距離場で足を作る

足はポリゴンではなく、「ある点から表面までの距離」を返す関数です。解剖学的な断面を連ね、趾・爪・踝・腱を個別に造形します。物理で変形した形は、足ごとに 128×336×288 の 3D テクスチャ（1 mm 格子）へ、表面に近いブロックだけ書き込みます。ふくらはぎからひざ下までは形が変わらないので、体形を変えたときに一度だけ 2 mm 格子へ焼き込みます。

| ![足の断面。線は 2.5 mm ごとの等距離線](docs/images/tech/sdf-foot.jpg) | ![パンプスを履いた断面。黒が靴](docs/images/tech/sdf-shoe.jpg) |
|:---:|:---:|
| 足の断面。線は 2.5 mm ごとの等距離線 | パンプスを履いた断面。黒が靴 |

赤い側が足の内部、青い側が外部です。外側の線が乱れているのは、表面から遠い場所では距離を控えめに見積もり、計算を省いているためです。

## 物理: 骨から布まで GPU で解く

あらかじめ作った動きは再生していません。筋腱の力で骨を目標の姿勢へ近づけ、その結果に軟組織、布、靴、鎖が従います。動作を切り替えたときは、前の姿勢と速さを引き継いで約0.5秒でつなぎます。

**歩行**: 接地中の足は、踵と母趾球を丸い面として床の上を転がします。足底が平らな間は傾きの変化が止まるので、支点が踵から母趾球へ移っても速さが折れません。宙にある足は、離地と接地の位置・速さ・加速度につないだ5次曲線で運ぶため、着地の瞬間には床と同じ速さになっています。両足は一直線に近い線の上へ運びます。

**立ち姿**: 片脚に体重をのせてひざ下をまっすぐ伸ばし、もう一方はひざをゆるめて踵を浮かせます。「重心移動」では、支える脚が7秒周期で入れ替わります。

| ![骨格（立位）](docs/images/tech/bones-stand.jpg) | ![骨格（つま先立ち）](docs/images/tech/bones-tiptoe.jpg) |
|:---:|:---:|
| 骨格（立位） | 骨格（つま先立ち） |
| ![軟組織の格子。赤いほど大きく潰れている（3 mm で最大色）](docs/images/tech/soft-tissue.jpg) | ![タイツの布の格子](docs/images/tech/cloth-grid.jpg) |
| 軟組織の格子。赤いほど大きく潰れている（3 mm で最大色） | タイツの布の格子 |

骨格図の白は剛体の中心と関節を結ぶ線、青は動く関節、灰は靱帯、黄は足底腱膜、赤はアキレス腱、橙は前脛骨筋です。

| 対象 | 片足あたりの規模 | 解き方 |
|---|---|---|
| 骨格 | 26個の骨と脛骨、関節・靱帯 34、腱 7、接触点 13 | 剛体の XPBD。1/60 秒を 10 に分けて解く（初期設定） |
| 軟組織 | 1,284 節点 | 四面体の辺長・体積・骨への付着・接触の拘束 |
| タイツ | 3,120 節点（78×40） | 布の XPBD。伸び・せん断・曲げと、足との接触・摩擦 |
| 靴 | 剛体 1 | 装着中は足で保持。着脱では、足との重なりが小さい軌道で足を抜く |
| 鎖 | 1本 64 質点 | 伸びない環。チャームは振り子、バングルは剛体 |

| ![つま先立ち](docs/images/tech/motion-tiptoe.jpg) | ![ポワント](docs/images/tech/motion-pointe.jpg) | ![趾を曲げる](docs/images/tech/motion-curl.jpg) |
|:---:|:---:|:---:|
| つま先立ち | ポワント | 趾を曲げる |
| ![趾を開く](docs/images/tech/motion-spread.jpg) | ![歩行](docs/images/tech/motion-walk.jpg) | ![足首を回す](docs/images/tech/motion-circle.jpg) |
| 趾を開く | 歩行 | 足首を回す |

## 描画: 1フレームができるまで

動作中の1フレームから、途中の結果を順に取り出したものです。

| ![1. 奥行き](docs/images/tech/pass-depth.jpg) | ![2. 物体の種類](docs/images/tech/pass-id.jpg) | ![3. 面の向き](docs/images/tech/pass-normal.jpg) |
|:---:|:---:|:---:|
| 1. 奥行き | 2. 物体の種類 | 3. 面の向き |
| ![4. 素材の色](docs/images/tech/pass-albedo.jpg) | ![5. 直接光（1画素1標本）](docs/images/tech/pass-direct.jpg) | ![6. 間接光](docs/images/tech/pass-indirect.jpg) |
| 4. 素材の色 | 5. 直接光（1画素1標本） | 6. 間接光 |
| ![7. 鏡面反射](docs/images/tech/pass-spec.jpg) | ![8. 雑音の除去と皮下散乱の後](docs/images/tech/pass-filtered.jpg) | ![9. 合成と現像](docs/images/tech/pass-final.jpg) |
| 7. 鏡面反射 | 8. 雑音の除去と皮下散乱の後 | 9. 合成と現像 |

- **光線**: 画素ごとに距離場の中を進み、最初に当たる面を求めます。靴には粗い距離場も用意し、離れた場所を大きく飛ばします。
- **照明**: 動作中は、寄与の大きさに応じて1灯だけを選んで計算します。静止画では4灯すべてを計算します。
- **雑音の除去**: 過去のフレームを動きに沿って重ね、形の境目を保つフィルタでならします。
- **専用シェーダー**: 靴や布を使わない場面では、その処理を省いた版に切り替えます。

### 動いている間と、止まった後

| ![内部解像度 40% の1枚（階調の仕上げ前）](docs/images/tech/refine-raw.jpg) | ![動作中の表示（積み上げ後）](docs/images/tech/refine-live.jpg) | ![静止後](docs/images/tech/refine-still.jpg) |
|:---:|:---:|:---:|
| 内部解像度 40% の1枚（階調の仕上げ前） | 動作中の表示（積み上げ後） | 静止後 |

視点の操作中や動作中は内部解像度を下げて滑らかさを優先し、止まると細部まで描き込みます。静止画は小さく分けて GPU へ渡し、次の動き出しを1枚分待たせません。

## 素材: 数式で描く質感

### 肌

色はメラニンとヘモグロビンの量から決まります。皮溝、毛穴、関節の皺、静脈に加え、体重がかかった場所が白くなる変化も計算します。

| ![メラニン 0.05](docs/images/tech/skin-0.jpg) | ![メラニン 0.27](docs/images/tech/skin-1.jpg) | ![メラニン 0.55](docs/images/tech/skin-2.jpg) | ![メラニン 0.90](docs/images/tech/skin-3.jpg) | ![メラニン 1.35](docs/images/tech/skin-4.jpg) |
|:---:|:---:|:---:|:---:|:---:|
| メラニン 0.05 | メラニン 0.27 | メラニン 0.55 | メラニン 0.90 | メラニン 1.35 |

| ![皮下散乱なし](docs/images/tech/sss-0.jpg) | ![皮下散乱あり（最大設定）](docs/images/tech/sss-1.jpg) |
|:---:|:---:|
| 皮下散乱なし | 皮下散乱あり（最大設定） |

![爪と肌のマクロ](docs/images/macro.jpg)

### 爪

爪甲、着色した塗膜、トップコートの3層です。パールは雲母片の薄膜干渉、ラメは向きの違う小さな鏡として計算します。柄も数式で描きます。

| ![ジェル](docs/images/tech/nail-gel.jpg) | ![マット](docs/images/tech/nail-matte.jpg) | ![パール](docs/images/tech/nail-pearl.jpg) | ![メタリック](docs/images/tech/nail-metallic.jpg) |
|:---:|:---:|:---:|:---:|
| ジェル | マット | パール | メタリック |
| ![ラメ](docs/images/tech/nail-glitter.jpg) | ![フレンチ](docs/images/tech/nail-french.jpg) | ![マーブル柄](docs/images/tech/nail-marble.jpg) | ![花柄](docs/images/tech/nail-flower.jpg) |
| ラメ | フレンチ | マーブル柄 | 花柄 |

### タイツとストッキング

透け方は、デニール、編み密度、糸の太さ、布の伸びから計算します。斜めから見るほど糸が重なり、濃く見えます。

| ![ストッキング 10D](docs/images/tech/textile-d10.jpg) | ![タイツ 30D](docs/images/tech/textile-d30.jpg) | ![タイツ 80D](docs/images/tech/textile-d80.jpg) |
|:---:|:---:|:---:|
| ストッキング 10D | タイツ 30D | タイツ 80D |
| ![網目](docs/images/tech/textile-fishnet.jpg) | ![水玉](docs/images/tech/textile-dots.jpg) | ![レース](docs/images/tech/textile-lace.jpg) |
| 網目 | 水玉 | レース |

### ジュエリー

宝石は65面のカットの内部を光線で追い、赤・緑・青で屈折率を変えて虹色のきらめきを出します。

| ![細い鎖とチャーム](docs/images/tech/jewel-slim.jpg) | ![二連](docs/images/tech/jewel-double.jpg) | ![ロープ](docs/images/tech/jewel-rope.jpg) |
|:---:|:---:|:---:|
| 細い鎖とチャーム | 二連 | ロープ |
| ![ダイヤモンド](docs/images/tech/jewel-diamond.jpg) | ![真珠](docs/images/tech/jewel-pearl.jpg) | ![バングル](docs/images/tech/jewel-bangle.jpg) |
| ダイヤモンド | 真珠 | バングル |

![宝石のアンクレット](docs/images/jewelry.jpg)

## 靴: 足から木型を作る

靴を履いて落ち着いた足の外形から木型を作り、その外側に甲革・底・ヒール・帯を組み立てます。足の形やヒールの高さを変えると、靴も作り直されます。

| ![ピンヒール・エナメル](docs/images/tech/shoe-stiletto.jpg) | ![パンプス・エナメル](docs/images/tech/shoe-pumps.jpg) | ![ヒールサンダル・サテン](docs/images/tech/shoe-heelSandal.jpg) | ![オープントゥ・革](docs/images/tech/shoe-openToe.jpg) | ![バレエ・サテン](docs/images/tech/shoe-ballet.jpg) |
|:---:|:---:|:---:|:---:|:---:|
| ピンヒール・エナメル | パンプス・エナメル | ヒールサンダル・サテン | オープントゥ・革 | バレエ・サテン |
| ![スニーカー・革](docs/images/tech/shoe-sneaker.jpg) | ![ブーティ・スエード](docs/images/tech/shoe-bootie.jpg) | ![ウェッジ・革](docs/images/tech/shoe-wedge.jpg) | ![クリアヒール・樹脂](docs/images/tech/shoe-clearHeel.jpg) | ![フラットサンダル・革](docs/images/tech/shoe-flatSandal.jpg) |
| スニーカー・革 | ブーティ・スエード | ウェッジ・革 | クリアヒール・樹脂 | フラットサンダル・革 |

脱ぐ動きです。革のしなりと履き口の広がりも変形させ、帯のある靴では帯も開きます。

| ![0 秒](docs/images/tech/doff-0.jpg) | ![0.8 秒](docs/images/tech/doff-1.jpg) | ![1.5 秒](docs/images/tech/doff-2.jpg) |
|:---:|:---:|:---:|
| 0 秒 | 0.8 秒 | 1.5 秒 |
| ![2.1 秒](docs/images/tech/doff-3.jpg) | ![2.7 秒](docs/images/tech/doff-4.jpg) | ![3.6 秒](docs/images/tech/doff-5.jpg) |
| 2.1 秒 | 2.7 秒 | 3.6 秒 |

## 光と床

矩形の面光源4灯と環境光で照らします。見やすいように、1灯ずつの画像は明るさを上げています。

| ![主光](docs/images/tech/light-0.jpg) | ![補助光](docs/images/tech/light-1.jpg) | ![逆光](docs/images/tech/light-2.jpg) | ![上からの光](docs/images/tech/light-3.jpg) | ![すべて](docs/images/tech/light-all.jpg) |
|:---:|:---:|:---:|:---:|:---:|
| 主光 | 補助光 | 逆光 | 上からの光 | すべて |

| ![大理石](docs/images/tech/floor-marble.jpg) | ![木](docs/images/tech/floor-wood.jpg) | ![ガラス](docs/images/tech/floor-glass.jpg) | ![布](docs/images/tech/floor-cloth.jpg) |
|:---:|:---:|:---:|:---:|
| 大理石 | 木 | ガラス | 布 |

## 動かし方

Node.js 24 で確認しています。

```bash
npm install
```

```bash
npm run dev
```

表示された URL を WebGPU 対応ブラウザーで開きます。静的ビルドは `npm run build` で `dist/` に出力され、`npm run preview` で確認できます。

## 必要な環境

- WebGPU 対応ブラウザー。動作を確認したのは macOS 27 の Chrome 159（Apple M2）だけです。スマホの画面は、この Mac の Chrome で寸法とタッチ操作を再現して確認しました。スマホの実機、Windows、Safari では未確認です。
- 計算シェーダー1段あたりストレージバッファ10個、ストレージテクスチャ5枚以上を扱える GPU。
- 対応していない環境では、描画の代わりに理由と対処を表示します。

## 操作

![操作画面](docs/images/ui.jpg)

| 操作 | 内容 |
|---|---|
| ドラッグ / ホイール / 右ドラッグ | 回転 / 拡大縮小 / 平行移動 |
| Shift + ドラッグ、タッチの長押し | 足をつまんで力を加える |
| 左の一覧 | 9つの Studio を切り替える |
| H / Esc | 操作画面を隠す / 戻す |
| Space | 物理演算の一時停止 |
| ⌘Z・⇧⌘Z（Ctrl+Z・Ctrl+Y） | 元に戻す / やり直す |

### スマホの画面

画面の幅に合わせて、スマホ専用の配置へ切り替わります。

| ![立ち姿](docs/images/mobile.jpg) | ![歩行](docs/images/mobile-walk.jpg) | ![靴を選ぶ](docs/images/mobile-shoe.jpg) |
|:---:|:---:|:---:|
| 立ち姿 | 歩行 | 靴を選ぶ |

- 下の丸いボタンで動作を選びます。横へ送ると続きが出ます。
- いちばん下の項目を押すと、設定が下から開きます。見出しを下へ引くか「閉じる」で閉じます。その間も足は隠れません。
- 1本指で回転、2本指で拡大縮小と移動ができます。
- 「画面のみ」で操作部を隠し、画面を軽く叩くと戻ります。
- 横向きにすると、設定は右側に開きます。

下部の操作列から、前後の比較、プリセットの保存と JSON の読み書き、画面サイズと 4K（3840×2160）の画像保存、全設定の初期化ができます。Photo の「自動撮影」は約40秒でカメラが一周し、対応環境では動画も保存します。

## ソースの構成

- `src/shaders/` — WGSL（49ファイル、約4,100行）
- `src/gpu/` — 描画と物理のパス構成
- `src/anatomy/` — 骨格と断面の係数
- `src/core/`、`src/ui/` — 設定、プリセット、操作画面
- `scripts/techdocs.ts`、`scripts/docs.ts`、`scripts/phonecheck.ts` — このページの画像を作り直すスクリプト

## 実測値

MacBook Air（Apple M2、GPU 10コア）、macOS 27.0.1、Chrome 159 ヘッドレス、出力 1920×1080。GPU 時間は timestamp-query による48フレームの移動平均です。

| 条件 | 内部解像度 | GPU 時間 | 1フレームの実時間 |
|---|---|---|---|
| 素足・動作中 | 768×432 | 15.6 ms | 17.0 ms |
| 宝飾・動作中 | 768×432 | 17.5 ms | 18.5 ms |
| タイツ・動作中 | 768×432 | 17.8 ms | 19.1 ms |
| ピンヒール・動作中 | 768×432 | 20.1 ms | 21.3 ms |
| 靴＋ストッキング＋宝飾・動作中 | 768×432 | 22.1 ms | 24.6 ms |
| 素足・物理は静止 | 1920×1080 | 73.5 ms | 77.5 ms |

ひざ下まで脚を写す構図に変え、動作中の雑音の除去も強めたため、同じ内部解像度での GPU 時間は以前の版より 2〜5 ms 増えました。

操作画面で内部解像度を自動調整させ、歩行を4秒間測った結果は次のとおりです（60 Hz）。スマホの欄は、同じ Mac の Chrome でスマホの画面寸法を再現した値で、実機の速度ではありません。

| 条件 | 内部解像度 | 表示速度 |
|---|---|---|
| PC 1440×860・素足 | 732×437 | 60 fps |
| PC 1440×860・ピンヒール | 732×437 | 60 fps |
| PC 1440×860・靴＋タイツ＋宝飾 | 648×387 | 60 fps |
| スマホ寸法 390×844・素足、ピンヒール、重ね着 | 自動調整 | 60 fps |

4K の保存は素足で約30秒でした。

## テスト

```bash
npm test
```

```bash
npm run test:gpu
```

- `npm test`（16件）: 設定の保存と検査、取り消し、形状係数、プリセット、サイズ不適合の判定。
- `npm run test:gpu`（81件）: インストール済みの Chrome を使い、全動作の関節誤差と NaN、10種の靴の装着と着脱、着脱中の足と靴の重なり、脱いだ靴の縁の欠け、静止画を分けて描いても画が変わらないこと、タイツのずれと浮き、趾の靴底への沈み、鎖の伸びと貫通、動作の切り替えで姿勢が飛ばないこと、歩く足が床を滑らず、跳ねずに着くこと（素足・ピンヒール・スニーカー）、立ち姿が静かに止まること、同条件の再現性、描画結果を検証します。GPU が必要なため、GitHub Actions では実行しません。

GPU テストでの最大値は、関節のずれが動作中 3.1 mm（物理設定を端まで振ると 6.2 mm）、鎖の全長の伸びが 0.1%、アンクレットの芯の皮膚への貫通が 0 mm でした。歩行で床に着いている間の上下の加速度は、踵と母趾球で最大 870 cm/s²（以前の版は母趾球で約 2,260 cm/s²）でした。

## 未達と制約

- **内部解像度まで 1080p で描く 60 fps は、計測した M2 では未達です。** 60 fps の表示は、動作中の内部解像度を下げて得ています。
- 動作中は低い内部解像度の画を時間方向に積み上げて輪郭を復元します。動きの速い部分や、隠れていた面が現れた直後は積み上げが足りず、粗さやにじみが残ります。止めると解消します。
- 動作中の映り込みでは、ジュエリーの輪や石の細部を省いて細い管として描きます。動作中の間接光にはジュエリーを含めません。静止画ではどちらも細部まで計算します。
- 脚はひざ下までの造形です。引いた構図や歩行の一部では、上端が背景へ溶けて見えます。
- 着脱の途中では、足と靴の形が最大で約 1.3 cm 重なります。皮膚を革の内側へ押し込んで描くため、外には出ません。手を添える動作は描かず、紐や尾錠が外れる過程も省いています。
- 脱いだショートブーツを斜め上から大きく写すと、内側の奥に数画素の細かな点が残ることがあります。
- 歩行の一瞬、趾が中底へ最大 4 mm ほど沈みます。皮膚は中底の面で止めて描くため、靴底の外には出ません。
- 二連の鎖どうしの衝突は計算していません。
- 床への沈みは軟組織の潰れを含む近似で、強い動作では最大 1 cm になります。
- 骨格・筋腱・荷重は見た目のための近似で、医学的な正確さはありません。
- 「AAA ゲームを超える」は目標です。第三者による比較評価は行っていません。

## 公開

`.github/workflows/pages.yml` は、`main` への push でテストとビルドを行い、GitHub Pages へ公開します。使うには、リポジトリの Settings → Pages で Source を「GitHub Actions」にします。

## ライセンス

[MIT](LICENSE)。同梱する three.js の表示は [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) にあります。仕様は [MASTER_SPEC.md](MASTER_SPEC.md) を参照してください。
