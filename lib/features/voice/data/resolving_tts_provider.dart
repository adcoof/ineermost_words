/// 按当前默认 TTS 配置动态解析具体提供商（设置里切换即生效）。
///
/// 默认引擎是 MiMo 云端（内置 builtin-mimo），降级链：
/// 首选 → MiMo（云端兜底）→ Edge（免费在线）→ 系统（离线）。
///
/// 自定义音色：voiceId 形如 `custom:<id>` 时查描述库改走 voicedesign
/// （描述进 TtsRequest.voiceDesign）；该类请求把 MiMo 腿排到最前，
/// 因为音色描述只有 mimo-v2.5-tts-voicedesign 认识。
library;

import 'package:ai_roleplay_chat/l10n/app_localizations.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

import '../../../core/errors/app_exception.dart';
import '../../settings/data/api_profile_repository.dart';
import '../../settings/domain/api_profile.dart';
import '../domain/tts_provider.dart';
import 'custom_voice_repository.dart';
import 'edge_tts_provider.dart';
import 'mimo_tts_provider.dart';
import 'openai_tts_provider.dart';
import 'system_tts_provider.dart';
import 'tts_profile_repository.dart';
import 'voice_profile_resolution.dart';

class ResolvingTtsProvider implements TtsProvider {
  final TtsProfileRepository profiles;
  final ApiProfileRepository chatProfiles;
  final CustomVoiceRepository customVoices;

  ResolvingTtsProvider({
    required this.profiles,
    required this.chatProfiles,
    required this.customVoices,
  });

  bool _ensured = false;

  /// 解析 TTS 使用的 API 供应商：显式选择 > 自动挑 MiMo；不回落聊天供应商。
  Future<ApiProfile?> resolveVoiceProfile() async {
    final id = await profiles.ttsApiProfileId();
    return resolveVoiceApiProfile(repo: chatProfiles, selectedId: id);
  }

  Future<({TtsProvider primary, ApiProfile? voice})> _primaryWithVoice() async {
    // 一次性 MiMo 默认迁移（幂等，避免每句都写库）。
    if (!_ensured) {
      _ensured = true;
      await profiles.ensureMimoDefault(
        () async => (await chatProfiles.getDefault()) != null,
      );
    }
    final profile =
        await profiles.getDefault() ??
        // 无已存 profile：有聊天配置走 MiMo，否则 Edge 开箱即用。
        ((await chatProfiles.getDefault()) != null
            ? profiles.builtinMimo()
            : profiles.builtinEdge());
    final voice = await resolveVoiceProfile();
    final TtsProvider primary = switch (profile.provider) {
      'mimo' => MimoTtsProvider(
        baseUrl: voice?.baseUrl ?? '',
        apiKey: voice?.apiKey ?? '',
        model: profile.model,
      ),
      'openai' => _openAiCompatible(profile, voice),
      'system' => SystemTtsProvider(),
      _ => EdgeTtsProvider(),
    };
    return (primary: primary, voice: voice);
  }

  /// OpenAI 兼容档：显式 URL/Key 优先，留空时使用已选语音供应商（而不是
  /// 默认聊天供应商）。地址或模型明显是 MiMo 时自动改走 MiMo 的
  /// chat/completions + audio 协议——MiMo 不支持 /audio/speech。
  TtsProvider _openAiCompatible(TtsProfile profile, ApiProfile? voice) {
    final configuredBase = profile.baseUrl.trim();
    final configuredKey = profile.apiKey.trim();
    final baseUrl = configuredBase.isNotEmpty
        ? configuredBase
        : (voice?.baseUrl.trim() ?? '');
    final apiKey = configuredKey.isNotEmpty
        ? configuredKey
        : (voice?.apiKey.trim() ?? '');
    final model = profile.model.trim();
    final looksMimo =
        baseUrl.toLowerCase().contains('mimo') ||
        model.toLowerCase().contains('mimo');
    if (looksMimo) {
      return MimoTtsProvider(
        baseUrl: baseUrl,
        apiKey: apiKey,
        model: model.isEmpty || model == 'tts-1'
            ? MimoTtsProvider.defaultModel
            : model,
      );
    }
    return OpenAiTtsProvider(
      baseUrl: configuredBase,
      apiKey: configuredKey,
      model: model,
      chatProfilesRepo: chatProfiles,
    );
  }

  Future<TtsProvider> _primary() async => (await _primaryWithVoice()).primary;

  /// 测试用：直接拿到解析后的首选引擎。
  @visibleForTesting
  Future<TtsProvider> primaryProviderForTest() => _primary();

  /// 测试用：MiMo 兜底供应商顺序（显式选择优先，其余按名称序）。
  @visibleForTesting
  Future<List<ApiProfile>> voiceCandidatesForTest() async =>
      _voiceCandidates((await _primaryWithVoice()).voice);

  /// 可用的 MiMo 语音供应商：显式/自动解析出的首选在前，其余 MiMo 在后。
  /// 某个供应商 Key 失效时，后续候选仍可兜底，不会整条 TTS 直接失败。
  Future<List<ApiProfile>> _voiceCandidates(ApiProfile? preferred) async {
    final result = <ApiProfile>[];
    final seen = <String>{};
    void add(ApiProfile? p) {
      if (p == null || p.apiKey.trim().isEmpty || !isMiMoProfile(p)) return;
      if (seen.add('${p.baseUrl}|${p.apiKey}')) result.add(p);
    }

    add(preferred);
    for (final p in await chatProfiles.getAll()) {
      add(p);
    }
    return result;
  }

  @override
  String get providerId => 'resolving';

  @override
  Future<TtsAudio> synthesize(TtsRequest req, {CancelToken? cancel}) async {
    // 自定义音色：custom:<id> → 查描述库改写成 voicedesign 请求；
    // 已删除的音色回落为引擎默认音色（绝不因缺音色而静默）。
    final request = await resolveCustomVoice(customVoices, req);
    // 失败自动降级链：首选 → MiMo（云端兜底）→ Edge（免费在线）→ 系统（离线）。
    // MiMo 放在第二位：免费引擎失败时用云端兜底；无聊天配置时它会快速抛
    // AuthException 自动跳过。任何一环成功即返回；全失败抛统一错误（应用层会弹提示）。
    final resolved = await _primaryWithVoice();
    final primary = resolved.primary;
    final voice = resolved.voice;
    final ttsModel =
        (await profiles.getDefault())?.model ?? MimoTtsProvider.defaultModel;
    // 同一族的其他 MiMo 供应商也作为云端兜底：显式选中的 Key 失效时，
    // 仍可用另一个有效 MiMo 供应商，而不是直接掉到 Edge/系统。
    final miMoCandidates = await _voiceCandidates(voice);
    final legs = <TtsProvider>[
      primary,
      for (final p in miMoCandidates)
        MimoTtsProvider(baseUrl: p.baseUrl, apiKey: p.apiKey, model: ttsModel),
      EdgeTtsProvider(),
      SystemTtsProvider(),
    ];
    // 音色设计描述只有 MiMo voicedesign 认识：此类请求把 MiMo 腿排到最前，
    // 其他引擎仍兜底（回落默认音色也绝不静默）。
    final ordered = request.voiceDesign.trim().isNotEmpty
        ? [
            ...legs.where((p) => p.providerId == 'mimo'),
            ...legs.where((p) => p.providerId != 'mimo'),
          ]
        : legs;
    // MiMo 可能有多条腿（不同供应商），按地址+Key 去重；其他引擎按 id。
    final seen = <String>{};
    final unique = ordered
        .where((p) => seen.add(_legKey(p)))
        .toList(growable: false);
    Object? lastError;
    final failures = <String>[];
    for (final p in unique) {
      try {
        // 各引擎音色互不通用：逐引擎归一化 voiceId，不属于该引擎清单的
        // 按该引擎默认音色处理，否则兜底腿拿到主引擎音色必然失败。
        return await p.synthesize(_requestFor(p, request), cancel: cancel);
      } catch (e) {
        lastError = e;
        failures.add(
          '${p.providerId}：${e is AppException ? e.message : tr('未知错误')}',
        );
      }
    }
    // 只拼面向用户的 message；原始异常留在 cause，不进 UI。
    // 展示第一条（首选引擎）的错误，避免兜底引擎的错误掩盖真正原因。
    final detail = failures.isEmpty ? tr('未知错误') : failures.first;
    throw UnknownException(
      trArgs('语音合成失败（已尝试 {n} 个引擎）：{detail}', {
        'n': '${unique.length}',
        'detail': detail,
      }),
      lastError,
    );
  }

  static String _legKey(TtsProvider p) =>
      p is MimoTtsProvider ? 'mimo|${p.baseUrl}|${p.apiKey}' : p.providerId;

  static const customVoicePrefix = 'custom:';

  /// `custom:<id>` → 查描述库改写为 voicedesign 请求（voiceId 复位为空）。
  /// 查不到（已删除）时只复位 voiceId，按默认音色处理。
  /// 已带显式 voiceDesign（未保存的试听）时直接透传。
  static Future<TtsRequest> resolveCustomVoice(
    CustomVoiceRepository repo,
    TtsRequest req,
  ) async {
    if (req.voiceDesign.trim().isNotEmpty) return req;
    if (!req.voiceId.startsWith(customVoicePrefix)) return req;
    final voice = await repo.getById(
      req.voiceId.substring(customVoicePrefix.length),
    );
    return TtsRequest(
      text: req.text,
      voiceId: '',
      speed: req.speed,
      voiceDesign: voice?.description ?? '',
    );
  }

  /// 按引擎归一化音色：不属于该引擎清单的音色回落为空（各引擎自持默认音色）。
  /// voiceDesign 原样保留（非 MiMo 腿忽略该字段）。
  static TtsRequest _requestFor(TtsProvider p, TtsRequest req) {
    final voiceId = req.voiceId;
    if (voiceId.isEmpty) return req;
    final known = switch (p.providerId) {
      'mimo' => MimoTtsProvider.staticVoices.map((v) => v.id),
      'edge' => EdgeTtsProvider.staticVoices.map((v) => v.id),
      'openai' => OpenAiTtsProvider.staticVoices.map((v) => v.id),
      // 系统引擎音色随设备而定，无法静态校验，原样传入（setVoice 失败会静默回落默认）。
      _ => null,
    };
    if (known == null || known.contains(voiceId)) return req;
    return TtsRequest(
      text: req.text,
      voiceId: '',
      speed: req.speed,
      voiceDesign: req.voiceDesign,
    );
  }

  @override
  Future<List<TtsVoice>> listVoices() async => (await _primary()).listVoices();
}
