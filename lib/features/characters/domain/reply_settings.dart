/// 角色回复条数与长度设置（v2.4 M3）。
///
/// 三级作用域：会话覆盖 > 角色单独配置 > 全局默认；每个维度可独立跟随上一级。
library;

const int kReplySegmentsMin = 1;
const int kReplySegmentsMax = 8;
const int kReplySegmentsDefault = 4;

const int kReplyCharsMin = 20;
const int kReplyCharsMax = 500;
const int kReplyCharsDefault = 80;
const List<int> kReplyCharsPresets = [30, 80, 150];

int clampReplySegments(int value) =>
    value.clamp(kReplySegmentsMin, kReplySegmentsMax);

int clampReplyChars(int value) => value.clamp(kReplyCharsMin, kReplyCharsMax);

/// 提示词里的句数约束文案（随字数档位折算）。
String replySentenceHint(int maxChars) {
  if (maxChars <= 30) return '1 句以内';
  if (maxChars <= 80) return '1–3 句';
  if (maxChars <= 150) return '2–5 句';
  final approx = (maxChars / 30).ceil();
  return '约 $approx 句以内';
}

/// 单维度覆盖值；null 表示跟随上一级（全局/角色）。
class CharacterReplySettings {
  final int? maxSegments;
  final int? maxChars;

  const CharacterReplySettings({this.maxSegments, this.maxChars});

  bool get isEmpty => maxSegments == null && maxChars == null;

  /// 归一化：非空值 clamp 到合法范围。
  CharacterReplySettings normalized() => CharacterReplySettings(
    maxSegments: maxSegments == null ? null : clampReplySegments(maxSegments!),
    maxChars: maxChars == null ? null : clampReplyChars(maxChars!),
  );

  CharacterReplySettings copyWith({
    int? maxSegments,
    int? maxChars,
    bool clearSegments = false,
    bool clearChars = false,
  }) => CharacterReplySettings(
    maxSegments: clearSegments ? null : (maxSegments ?? this.maxSegments),
    maxChars: clearChars ? null : (maxChars ?? this.maxChars),
  );

  @override
  bool operator ==(Object other) =>
      other is CharacterReplySettings &&
      other.maxSegments == maxSegments &&
      other.maxChars == maxChars;

  @override
  int get hashCode => Object.hash(maxSegments, maxChars);

  @override
  String toString() =>
      'CharacterReplySettings(maxSegments: $maxSegments, maxChars: $maxChars)';
}

enum ReplySettingSource { conversation, character, global }

/// 解析后的生效设置及每个维度的来源。
class ResolvedReplySettings {
  final int maxSegments;
  final int maxChars;
  final ReplySettingSource segmentsSource;
  final ReplySettingSource charsSource;

  const ResolvedReplySettings({
    required this.maxSegments,
    required this.maxChars,
    required this.segmentsSource,
    required this.charsSource,
  });

  @override
  bool operator ==(Object other) =>
      other is ResolvedReplySettings &&
      other.maxSegments == maxSegments &&
      other.maxChars == maxChars &&
      other.segmentsSource == segmentsSource &&
      other.charsSource == charsSource;

  @override
  int get hashCode =>
      Object.hash(maxSegments, maxChars, segmentsSource, charsSource);

  @override
  String toString() =>
      'ResolvedReplySettings(segments: $maxSegments/$segmentsSource, '
      'chars: $maxChars/$charsSource)';
}

/// 按维度解析生效设置：会话覆盖 > 角色配置 > 全局默认。
ResolvedReplySettings resolveReplySettings({
  int? conversationSegments,
  int? conversationChars,
  CharacterReplySettings? character,
  required int globalSegments,
  required int globalChars,
}) {
  int segments;
  ReplySettingSource segmentsSource;
  if (conversationSegments != null) {
    segments = clampReplySegments(conversationSegments);
    segmentsSource = ReplySettingSource.conversation;
  } else if (character?.maxSegments != null) {
    segments = clampReplySegments(character!.maxSegments!);
    segmentsSource = ReplySettingSource.character;
  } else {
    segments = clampReplySegments(globalSegments);
    segmentsSource = ReplySettingSource.global;
  }

  int chars;
  ReplySettingSource charsSource;
  if (conversationChars != null) {
    chars = clampReplyChars(conversationChars);
    charsSource = ReplySettingSource.conversation;
  } else if (character?.maxChars != null) {
    chars = clampReplyChars(character!.maxChars!);
    charsSource = ReplySettingSource.character;
  } else {
    chars = clampReplyChars(globalChars);
    charsSource = ReplySettingSource.global;
  }

  return ResolvedReplySettings(
    maxSegments: segments,
    maxChars: chars,
    segmentsSource: segmentsSource,
    charsSource: charsSource,
  );
}

/// 云端拉取时单个维度冲突的处理选择。
enum ReplyCloudChoice { auto, keepLocal, useCloud }

class ReplyCloudMergeResult {
  final int? maxSegments;
  final int? maxChars;
  final bool conflictSegments;
  final bool conflictChars;

  const ReplyCloudMergeResult({
    this.maxSegments,
    this.maxChars,
    this.conflictSegments = false,
    this.conflictChars = false,
  });

  bool get hasConflict => conflictSegments || conflictChars;

  CharacterReplySettings get settings =>
      CharacterReplySettings(maxSegments: maxSegments, maxChars: maxChars);
}

/// 从云端拉取角色卡时合并回复设置（三方合并）：
/// - 本地 == 云端：保持不变；
/// - 本地 == 上次同步快照：只有云端改动 → 采用云端值；
/// - 云端 == 上次同步快照：只有本地改动 → 保留本地值；
/// - 两边都改且不同：冲突；`choice=auto` 时默认保留本地并标记冲突，
///   由调用方询问用户后再次传 `keepLocal/useCloud` 解决。
ReplyCloudMergeResult mergeReplySettingsFromCloud({
  CharacterReplySettings? local,
  CharacterReplySettings? cloud,
  CharacterReplySettings? synced,
  ReplyCloudChoice segmentsChoice = ReplyCloudChoice.auto,
  ReplyCloudChoice charsChoice = ReplyCloudChoice.auto,
}) {
  ({int? value, bool conflict}) mergeDim(
    int? localValue,
    int? cloudValue,
    int? syncedValue,
    ReplyCloudChoice choice,
  ) {
    if (localValue == cloudValue) return (value: localValue, conflict: false);
    if (localValue == syncedValue) return (value: cloudValue, conflict: false);
    if (cloudValue == syncedValue) return (value: localValue, conflict: false);
    switch (choice) {
      case ReplyCloudChoice.useCloud:
        return (value: cloudValue, conflict: false);
      case ReplyCloudChoice.keepLocal:
        return (value: localValue, conflict: false);
      case ReplyCloudChoice.auto:
        return (value: localValue, conflict: true);
    }
  }

  final seg = mergeDim(
    local?.maxSegments,
    cloud?.maxSegments,
    synced?.maxSegments,
    segmentsChoice,
  );
  final chr = mergeDim(
    local?.maxChars,
    cloud?.maxChars,
    synced?.maxChars,
    charsChoice,
  );
  return ReplyCloudMergeResult(
    maxSegments: seg.value,
    maxChars: chr.value,
    conflictSegments: seg.conflict,
    conflictChars: chr.conflict,
  );
}

/// 批量应用/单角色编辑时对单个维度的操作。
enum ReplyOverrideMode { keep, inherit, custom }

class ReplyOverrideValue {
  final ReplyOverrideMode mode;
  final int? value;

  const ReplyOverrideValue.keep() : mode = ReplyOverrideMode.keep, value = null;

  const ReplyOverrideValue.inherit()
    : mode = ReplyOverrideMode.inherit,
      value = null;

  const ReplyOverrideValue.custom(this.value) : mode = ReplyOverrideMode.custom;
}
