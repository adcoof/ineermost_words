/// 内置默认角色「羽伊」的默认表情包。
///
/// 资源按 `E:\图片\表情包` 中的原始文件名映射，已统一打包为 512px JPEG；
/// 键与 `kStickerMoods` 一致。源文件夹没有「哭泣」表情，故 crying 为空列表。
library;

/// v2：修正旧版默认表情包映射错误（旧版本升级时会清掉旧默认贴纸并重新导入）。
const String kDefaultStickersSeededKey = 'default_stickers_yui_seeded_v2';

/// 旧版 seed 标记（仅用于升级迁移识别）。
const String kLegacyDefaultStickersSeededKey = 'default_stickers_yui_seeded';

const Map<String, List<String>> kDefaultStickerAssets = {
  // 喜.png ×1
  'happy': ['assets/default_stickers/happy_1.jpg'],
  // 怒.png / 怒 (2).png ×2
  'angry': [
    'assets/default_stickers/angry_1.jpg',
    'assets/default_stickers/angry_2.jpg',
  ],
  // 哀.png / 哀 (2).png / 哀 (3).png ×3
  'sad': [
    'assets/default_stickers/sad_1.jpg',
    'assets/default_stickers/sad_2.jpg',
    'assets/default_stickers/sad_3.jpg',
  ],
  // 乐.png ×1
  'amused': ['assets/default_stickers/amused_1.jpg'],
  // 疑惑.png / 疑惑 (2).png / 疑惑 (3).png / 疑惑 (4).png ×4
  'confused': [
    'assets/default_stickers/confused_1.jpg',
    'assets/default_stickers/confused_2.jpg',
    'assets/default_stickers/confused_3.jpg',
    'assets/default_stickers/confused_4.jpg',
  ],
  // 害羞.png ×1
  'shy': ['assets/default_stickers/shy_1.jpg'],
  // 惊讶.png / 惊讶 (2).png ×2
  'surprised': [
    'assets/default_stickers/surprised_1.jpg',
    'assets/default_stickers/surprised_2.jpg',
  ],
  // 得意.png / 得意 (2).png ×2
  'smug': [
    'assets/default_stickers/smug_1.jpg',
    'assets/default_stickers/smug_2.jpg',
  ],
  // 无语.png ×1
  'speechless': ['assets/default_stickers/speechless_1.jpg'],
  // 害怕.png ×1
  'scared': ['assets/default_stickers/scared_1.jpg'],
  // 源文件夹没有「哭泣」表情
  'crying': [],
  // 爱心.png ×1
  'loving': ['assets/default_stickers/loving_1.jpg'],
  // 思考.png ×1
  'thinking': ['assets/default_stickers/thinking_1.jpg'],
  // 困倦.png ×1
  'sleepy': ['assets/default_stickers/sleepy_1.jpg'],
};
