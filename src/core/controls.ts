/** 操作項目の定義。UI の生成と、読み込んだ設定の検査(範囲・選択肢)の両方に使う。 */
export type Ctl =
  | { k: 'range'; path: string; label: string; min: number; max: number; step: number; unit?: string }
  | { k: 'select'; path: string; label: string; options: readonly (readonly [string, string])[] }
  | { k: 'color'; path: string; label: string }
  | { k: 'toggle'; path: string; label: string }
  | { k: 'head'; label: string }
  | { k: 'action'; id: string; label: string }
  | { k: 'info'; id: string };
export interface Studio { id: string; name: string; ja: string; side?: boolean; ctls: Ctl[] }

const r = (path: string, label: string, min: number, max: number, step: number, unit?: string): Ctl => ({ k: 'range', path, label, min, max, step, ...(unit ? { unit } : {}) });
const sel = (path: string, label: string, options: readonly (readonly [string, string])[]): Ctl => ({ k: 'select', path, label, options });
const col = (path: string, label: string): Ctl => ({ k: 'color', path, label });
const tog = (path: string, label: string): Ctl => ({ k: 'toggle', path, label });
const head = (label: string): Ctl => ({ k: 'head', label });
const act = (id: string, label: string): Ctl => ({ k: 'action', id, label });

const METALS = [['gold', 'ゴールド'], ['silver', 'シルバー'], ['rose', 'ローズゴールド'], ['platinum', 'プラチナ'], ['black', 'ブラックメタル']] as const;

/** パスの `$` は対象の足、`#` は対象の爪に置き換わる */
export const STUDIOS: Studio[] = [
  { id: 'anatomy', name: 'Anatomy', ja: '造形', ctls: [
    head('体型'), { k: 'info', id: 'bodies' }, r('anatomy.volume', '全体の肉付き', 0.85, 1.2, 0.01, '×'),
    head('ふくらはぎ'), r('anatomy.calf', '太さ', 0.8, 1.25, 0.01, '×'), r('anatomy.calfBack', '後ろの張り', 0.85, 1.2, 0.01, '×'), r('anatomy.calfIn', '内側のふくらみ', 0.85, 1.15, 0.01, '×'), r('anatomy.calfOut', '外側のふくらみ', 0.85, 1.15, 0.01, '×'),
    r('anatomy.calfPos', 'ふくらみの高さ', -2, 2.5, 0.1, 'cm'), r('anatomy.knee', 'ひざ下の太さ', 0.85, 1.2, 0.01, '×'),
    head('ひざ・太もも'), r('anatomy.thigh', '太ももの太さ', 0.8, 1.22, 0.01, '×'), r('anatomy.thighFront', '前ももの張り', 0.85, 1.15, 0.01, '×'), r('anatomy.thighBack', '裏ももの張り', 0.85, 1.15, 0.01, '×'), r('anatomy.thighIn', '内もものふくらみ', 0.85, 1.12, 0.01, '×'), r('anatomy.thighOut', '外もものふくらみ', 0.85, 1.15, 0.01, '×'),
    r('anatomy.kneeSize', 'ひざの太さ', 0.88, 1.12, 0.01, '×'), r('anatomy.kneecap', 'ひざ頭の出方', 0, 1.6, 0.01), r('anatomy.muscle', '骨と筋の起伏', 0, 2, 0.01),
    head('足首'), r('anatomy.ankle', '足首の太さ', 0.85, 1.2, 0.01, '×'), r('anatomy.achilles', 'アキレス腱のくびれ', 0, 1.6, 0.01), r('anatomy.malleolus', 'くるぶしの出方', 0, 1.6, 0.01),
    head('足'), r('anatomy.length', '足の長さ', 21, 27, 0.1, 'cm'), r('anatomy.width', '足幅', 0.88, 1.15, 0.01, '×'), r('anatomy.instep', '甲の厚み', 0.9, 1.12, 0.01, '×'), r('anatomy.arch', 'アーチの高さ', 0.5, 1.5, 0.01, '×'),
    r('anatomy.ball', '母指球のふくらみ', 0.93, 1.08, 0.01, '×'), r('anatomy.outer', '小指側の肉付き', 0.93, 1.08, 0.01, '×'), r('anatomy.heelPad', 'かかとの肉付き', 0.9, 1.1, 0.01, '×'), r('anatomy.heelRound', 'かかとの丸み', 0.85, 1.15, 0.01, '×'),
    head('足指'), r('anatomy.toeWidth', '足指の太さ', 0.88, 1.1, 0.01, '×'), r('anatomy.toePad', '指先のふくらみ', 0.9, 1.12, 0.01, '×'), r('anatomy.toeLength', '足指の長さ', 0.85, 1.15, 0.01, '×'), r('anatomy.secondToe', '第2趾の長さ', 0.92, 1.1, 0.01, '×'), r('anatomy.toeSpread', '足指の開き', 0, 6, 0.1, '°'),
    head('細部'), r('anatomy.tendon', '腱の浮き', 0, 2, 0.05), r('anatomy.asymmetry', '左右差', -1, 1, 0.05), 
    head('立ち位置'), r('stance.gap', '左右の間隔', 8.6, 24, 0.1, 'cm'), r('stance.yaw', '外向きの角度', -5, 25, 0.5, '°'), r('stance.stagger', '前後のずれ', -8, 8, 0.1, 'cm') ] },
  { id: 'skin', name: 'Skin', ja: '肌', ctls: [
    r('skin.melanin', 'メラニン', 0.05, 1.4, 0.01), r('skin.hemoglobin', 'ヘモグロビン', 0.1, 1, 0.01), r('skin.blush', '血色', 0, 2, 0.01), r('skin.sss', '皮下散乱', 0, 1.5, 0.01),
    head('質感'), r('skin.rough', '粗さ', 0.3, 0.7, 0.01), r('skin.oil', '皮脂', 0, 1, 0.01), r('skin.pore', 'きめ・毛穴', 0, 2, 0.01), r('skin.wrinkle', '関節のしわ', 0, 2, 0.01), r('skin.vein', '静脈', 0, 2, 0.01) ] },
  { id: 'nail', name: 'Nail', ja: '爪', ctls: [
    { k: 'info', id: 'toes' },
    sel('nails.#.finish', '仕上げ', [['none', '未塗装'], ['clear', 'クリア'], ['gloss', 'グロス'], ['matte', 'マット'], ['gel', 'ジェル'], ['pearl', 'パール'], ['metallic', 'メタリック'], ['glitter', 'ラメ'], ['french', 'フレンチ']]),
    { k: 'info', id: 'nailColors' }, col('nails.#.color', '色'), 
    sel('nails.#.art', '柄', [['none', 'なし'], ['gradient', 'グラデーション'], ['stripe', 'ストライプ'], ['dots', 'ドット'], ['marble', 'マーブル'], ['flower', 'フラワー']]), col('nails.#.color2', '柄・先端の色'),
    r('nails.#.opacity', '不透明度', 0, 1, 0.01), r('nails.#.film', '塗膜の厚み', 0.2, 2, 0.01), r('nails.#.rough', '表面の粗さ', 0.02, 0.6, 0.01),
    head('爪の形（全指共通）'), r('nailShape.length', '長さ', 0, 0.5, 0.01, 'cm'), r('nailShape.round', '先端の丸み', 0, 1, 0.01), r('nailShape.thickness', '厚み', 0.5, 2, 0.01, '×'), r('nailShape.cuticle', '甘皮', 0, 1, 0.01) ] },
  { id: 'textile', name: 'Textile', ja: 'タイツ', side: true, ctls: [
    tog('wear.skirt', 'スカート'),
    sel('textile.$.type', '種類', [['none', '素足'], ['stocking', 'ストッキング'], ['tights', 'タイツ']]),
    sel('textile.$.pattern', '編み柄', [['plain', '無地'], ['fishnet', '網目'], ['dots', 'ドット'], ['lace', 'レース']]), sel('textile.$.back', '後ろ', [['none', 'なし'], ['seam', '縫い目'], ['cuban', '縫い目とかかと']]), sel('textile.$.toe', 'つま先', [['sheer', '透ける'], ['reinforced', '補強つき']]),
    col('textile.$.color', '色'), r('textile.$.denier', 'デニール', 5, 150, 1, 'D'),
    head('繊維'), r('textile.$.transmission', '透過率', 0, 1, 0.01), r('textile.$.fiber', '繊維の太さ', 0, 1, 0.01), r('textile.$.density', '編み密度', 0, 1, 0.01), r('textile.$.gloss', '光沢', 0, 1, 0.01),
    head('物性'), r('textile.$.stretch', '伸縮性', 0, 1, 0.01), r('textile.$.friction', '摩擦', 0, 1, 0.01) ] },
  { id: 'footwear', name: 'Footwear', ja: '靴', side: true, ctls: [
    sel('shoe.$.type', '種類', [['none', '未着用'], ['stiletto', 'ピンヒール'], ['pumps', 'パンプス'], ['heelSandal', 'ヒールサンダル'], ['openToe', 'オープントゥ'], ['ballet', 'バレエシューズ'], ['sneaker', 'スニーカー'], ['bootie', 'ショートブーツ'], ['wedge', 'ウェッジソール'], ['clearHeel', 'クリアヒール'], ['flatSandal', 'フラットサンダル'], ['heelBoot', 'ヒールブーツ'], ['midBoot', 'ミドルブーツ'], ['kneeBoot', 'ロングブーツ'], ['ridingBoot', 'ジョッキーブーツ'], ['laceBoot', '編み上げブーツ'], ['westernBoot', 'ウエスタンブーツ'], ['slouchBoot', 'ルーズブーツ'], ['overKnee', 'ニーハイブーツ'], ['thighBoot', 'サイハイブーツ']]),
    sel('shoe.$.material', '素材', [['enamel', 'エナメル'], ['leather', 'レザー'], ['suede', 'スエード'], ['satin', 'サテン'], ['resin', '透明樹脂'], ['metallic', 'メタリック'], ['rubber', 'ゴム']]),
    col('shoe.$.color', '色'), act('don', '履く'), act('doff', '脱ぐ'), { k: 'info', id: 'shoe' },
    head('形'), r('shoe.$.heel', 'ヒールの高さ', 0, 15, 0.1, 'cm'), r('shoe.$.heelWidth', 'ヒールの幅', 0.7, 1.4, 0.01, '×'), r('shoe.$.width', '靴幅', 0.9, 1.1, 0.01, '×'), r('shoe.$.toe', 'つま先の尖り', 0, 1, 0.01), r('shoe.$.strap', 'ストラップ', 0, 1, 0.01), r('shoe.$.size', 'サイズ', 0.88, 1.14, 0.01, '×'),
    head('ブーツの筒（ショートブーツ以外のブーツで有効）'), r('shoe.$.shaft', '丈の調整', -6, 6, 0.1, 'cm'), r('shoe.$.ease', '筒のゆとり', 0, 1, 0.01) ] },
  { id: 'jewelry', name: 'Jewelry', ja: '宝飾', side: true, ctls: [
    head('アンクレット'),
    sel('anklet.$.type', '種類', [['none', '未着用'], ['slim', '細身'], ['double', '二連'], ['rope', 'ロープ'], ['diamond', 'ダイヤモンド'], ['pearl', 'パール'], ['bangle', 'バングル']]),
    sel('anklet.$.metal', '金属', METALS), sel('anklet.$.charm', 'チャーム', [['none', 'なし'], ['heart', 'ハート'], ['star', '星'], ['moon', '月'], ['gem', '宝石'], ['butterfly', '蝶']]),
    r('anklet.$.count', '重ねる本数', 1, 3, 1, '本'), r('anklet.$.height', '装着位置', 8.5, 15, 0.1, 'cm'), r('anklet.$.thickness', '太さ', 0.5, 5, 0.1, 'mm'), r('anklet.$.slack', 'ゆとり', 2, 30, 0.5, 'mm'), { k: 'info', id: 'anklet' },
    head('トゥリング'), tog('toeRing.$.on', '着ける'), sel('toeRing.$.toe', '指', [['0', '第1趾'], ['1', '第2趾'], ['2', '第3趾'], ['3', '第4趾'], ['4', '第5趾']]),
    sel('toeRing.$.metal', '金属', METALS), tog('toeRing.$.gem', '宝石'), col('toeRing.$.color', '宝石の色'), r('toeRing.$.thickness', '太さ', 0.6, 3, 0.1, 'mm'), r('toeRing.$.position', '位置', 0, 1, 0.01), { k: 'info', id: 'ring' } ] },
  { id: 'physics', name: 'Physics', ja: '物理', ctls: [
    r('physics.gravity', '重力', 0, 20, 0.01, 'm/s²'), r('physics.load', '荷重', 0, 1, 0.01), r('physics.tissue', '組織の硬さ', 0, 1, 0.01), r('physics.muscle', '筋の保持力', 0, 1, 0.01), r('physics.damping', '減衰', 0, 1, 0.01), r('physics.friction', '摩擦', 0, 1.2, 0.01), r('physics.substeps', '細分刻み', 2, 12, 1, '回'),
    head('外力'), { k: 'info', id: 'grab' }, act('physicsReset', '物理をリセット'), { k: 'info', id: 'physics' } ] },
  { id: 'motion', name: 'Motion', ja: '動き', ctls: [
    sel('motion.mode', '動作', [['stand', 'モデル立ち'], ['neutral', 'そろえて立つ'], ['tiptoe', 'つま先立ち'], ['heelRaise', 'かかと上げ'], ['ankleCircle', '足首の回転'], ['toeCurl', '足指の屈伸'], ['toeSpread', '足指の開閉'], ['walk', '歩行'], ['weightShift', '重心移動'], ['pointe', 'バレエ風'], ['sit', '座る'], ['seiza', '正座'], ['hugKnees', '体育座り'], ['manual', '手動']]),
    r('motion.amount', '大きさ', 0, 1, 0.01), r('motion.speed', '動作の速さ', 0.2, 2, 0.01, '×'), r('motion.timeScale', '時間の速さ', 0.1, 1, 0.01, '×'), tog('motion.paused', '一時停止'), act('motionReset', '最初から'),
    head('手動の目標（「手動」で有効）'), r('motion.ankle', '足首の角度', -0.35, 0.9, 0.01, 'rad'), r('motion.heel', 'かかとの高さ', 0, 1, 0.01), r('motion.toeFlex', '足指の曲げ', -1, 1, 0.01), r('motion.toeSpread', '足指の開き', 0, 1, 0.01), r('motion.shift', '重心', -1, 1, 0.01) ] },
  { id: 'photo', name: 'Photo', ja: '撮影', ctls: [
    { k: 'info', id: 'looks' }, { k: 'info', id: 'cameras' }, act('cinematic', '自動撮影を始める'), act('shot', '画面サイズで保存'), act('shot4k', '4Kで保存'),
    head('カメラ'), r('photo.fstop', '絞り', 1.4, 22, 0.1, 'f/'), r('photo.focus', 'ピント（0 = 自動）', 0, 150, 0.5, 'cm'), r('photo.exposure', '露出', 0.5, 6, 0.01, '×'), r('photo.kelvin', 'ホワイトバランス', 3500, 10000, 50, 'K'),
    head('光'), r('photo.lights.0.power', '主光源', 0, 60, 0.1), r('photo.lights.0.az', '主光源の方位', -180, 180, 1, '°'), r('photo.lights.0.el', '主光源の高さ', 5, 85, 1, '°'), r('photo.lights.1.power', '補助光', 0, 30, 0.1), r('photo.lights.2.power', '縁の光', 0, 60, 0.1), r('photo.lights.3.power', '上からの光', 0, 60, 0.1), r('photo.envPower', '環境光', 0, 1.5, 0.01),
    head('背景'), sel('photo.floor', '床材', [['marble', '大理石'], ['wood', '木材'], ['glass', '黒ガラス'], ['cloth', 'サテン布'], ['paper', '紙']]), col('photo.floorColor', '床の色'), r('photo.floorGloss', '床の光沢', 0, 1, 0.01), col('photo.bg', '背景の中心'), col('photo.bg2', '背景の外側'),
    head('現像'), r('photo.contrast', 'コントラスト', 1, 2.6, 0.01), r('photo.saturation', '彩度', 0, 2, 0.01), r('photo.bloom', 'にじみ', 0, 0.3, 0.005), r('photo.vignette', '周辺減光', 0, 1, 0.01), r('photo.grain', '粒子', 0, 0.05, 0.001) ] },
];

/** 添字を記号へ戻した形でひく、範囲と選択肢の表 */
export const RULES = new Map<string, Ctl>();
for (const s of STUDIOS) for (const c of s.ctls) if ('path' in c) RULES.set(c.path.replace(/lights\.\d/, 'lights.*'), c);
export const ruleKey = (p: string) => p.replace(/^(shoe|textile|anklet|toeRing)\.\d/, '$1.$').replace(/^nails\.\d+/, 'nails.#').replace(/lights\.\d/, 'lights.*');
