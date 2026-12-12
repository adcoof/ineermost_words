/// 内置默认角色「羽伊」的默认表情包。
///
/// 资源已按 512px JPEG 打包；键与 `kStickerMoods` 一致。
library;

const String kDefaultStickersSeededKey = 'default_stickers_yui_seeded';

const Map<String, List<String>> kDefaultStickerAssets = {
  'happy': ['assets/default_stickers/happy_1.jpg'],
  'angry': [
    'assets/default_stickers/angry_1.jpg',
    'assets/default_stickers/angry_2.jpg',
  ],
  'sad': ['assets/default_stickers/sad_1.jpg'],
  'amused': [
    'assets/default_stickers/amused_1.jpg',
    'assets/default_stickers/amused_2.jpg',
  ],
  'confused': ['assets/default_stickers/confused_1.jpg'],
  'shy': ['assets/default_stickers/shy_1.jpg'],
  'surprised': [
    'assets/default_stickers/surprised_1.jpg',
    'assets/default_stickers/surprised_2.jpg',
  ],
  'smug': [
    'assets/default_stickers/smug_1.jpg',
    'assets/default_stickers/smug_2.jpg',
  ],
  'speechless': ['assets/default_stickers/speechless_1.jpg'],
  'scared': ['assets/default_stickers/scared_1.jpg'],
  'crying': [
    'assets/default_stickers/crying_1.jpg',
    'assets/default_stickers/crying_2.jpg',
  ],
  'loving': ['assets/default_stickers/loving_1.jpg'],
  'thinking': [
    'assets/default_stickers/thinking_1.jpg',
    'assets/default_stickers/thinking_2.jpg',
    'assets/default_stickers/thinking_3.jpg',
  ],
  'sleepy': ['assets/default_stickers/sleepy_1.jpg'],
};
