/// 记忆文档的长度上限与按节/句截断。
///
/// 保存与提示词注入解耦：记忆页展示完整内容，只有进入提示词时才按
/// token 预算裁剪，避免「查看记忆时被截断」。
library;

/// 注入提示词的近期记忆字符上限（约 500–700 token）。
const int kMemorySummaryPromptMaxChars = 800;

/// 注入提示词的用户画像字符上限。
const int kUserSummaryPromptMaxChars = 500;

/// 本地保存上限（安全护栏，正常生成远低于此值）。
const int kMemorySummaryStoreMaxChars = 4000;
const int kUserSummaryStoreMaxChars = 2000;

/// 单条长期事实的保存上限。
///
/// 提示词要求 ≤40 字，但不再在 40 字处硬切：模型偶尔写长时，查看页
/// 应展示完整一句，而不是半句话。
const int kMemoryFactStoreMaxChars = 200;

/// 按节丢弃、再按句号截断；绝不从半个字/半句中间劈开。
String truncateMemoryDoc(String doc, int maxChars) {
  final text = doc.trim();
  if (text.isEmpty || text.length <= maxChars) return text;
  final lines = text.split('\n');
  final sections = <List<String>>[];
  var current = <String>[];
  for (final line in lines) {
    final isHeading = line.trim().startsWith('#');
    if (isHeading && current.isNotEmpty) {
      sections.add(current);
      current = <String>[];
    }
    current.add(line);
  }
  if (current.isNotEmpty) sections.add(current);

  final kept = <String>[];
  var used = 0;
  for (final section in sections) {
    final block = section.join('\n').trim();
    if (block.isEmpty) continue;
    final cost = block.length + 1;
    if (kept.isNotEmpty && used + cost > maxChars) break;
    kept.add(block);
    used += cost;
  }
  var out = kept.join('\n').trim();
  if (out.length > maxChars) {
    final cut = out.lastIndexOf(RegExp(r'[。！？\n]'), maxChars);
    out = cut > maxChars ~/ 3
        ? out.substring(0, cut + 1).trim()
        : String.fromCharCodes(out.runes.take(maxChars)).trim();
  }
  return out;
}
