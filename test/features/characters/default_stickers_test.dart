/// 羽伊默认表情包：覆盖全部心情、资源路径唯一。
library;

import 'package:ai_roleplay_chat/features/characters/data/default_stickers.dart';
import 'package:ai_roleplay_chat/features/chat/data/sticker_repository.dart'
    show kStickerMoods;
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('默认贴纸覆盖全部 14 种心情，共 21 张且路径唯一', () {
    expect(kDefaultStickerAssets.keys.toSet(), kStickerMoods.keys.toSet());

    final all = kDefaultStickerAssets.values.expand((e) => e).toList();
    expect(all, hasLength(21));
    expect(all.toSet(), hasLength(21));
    expect(
      all.every(
        (p) => p.startsWith('assets/default_stickers/') && p.endsWith('.jpg'),
      ),
      isTrue,
    );
  });

  test('默认贴纸按源文件名分类的数量正确', () {
    final counts = {
      for (final e in kDefaultStickerAssets.entries) e.key: e.value.length,
    };
    expect(counts, {
      'happy': 1,
      'angry': 2,
      'sad': 3,
      'amused': 1,
      'confused': 4,
      'shy': 1,
      'surprised': 2,
      'smug': 2,
      'speechless': 1,
      'scared': 1,
      'crying': 0,
      'loving': 1,
      'thinking': 1,
      'sleepy': 1,
    });
  });
}
