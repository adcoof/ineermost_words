/// 全局 Riverpod providers。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/server/server_client.dart';
import '../data/local/app_database.dart';
import '../features/chat/application/chat_controller.dart';
import '../features/chat/application/image_caption_service.dart';
import '../features/chat/application/memory_summarizer.dart';
import '../features/chat/application/title_generator.dart';
import '../features/chat/application/speech_sink.dart';
import '../features/chat/data/chat_api_client.dart';
import '../features/chat/data/chat_repository.dart';
import '../features/chat/data/sticker_repository.dart';
import '../features/chat/domain/models.dart';
import '../features/characters/application/character_assistant_service.dart';
import '../features/characters/data/character_repository.dart';
import '../features/characters/data/cloud_character_repository.dart';
import '../features/characters/data/lore_repository.dart';
import '../features/characters/domain/character.dart';
import '../features/pet/data/pet_model_repository.dart';
import '../features/settings/data/api_profile_repository.dart';
import '../features/settings/data/app_settings_repository.dart';
import '../features/settings/domain/api_profile.dart';
import '../features/settings/domain/user_profile.dart';
import '../features/voice/application/tts_queue_service.dart';
import '../features/voice/application/voice_orchestrator.dart';
import '../features/voice/data/just_audio_player_backend.dart';
import '../features/voice/data/mimo_asr_provider.dart';
import '../features/voice/data/custom_voice_repository.dart';
import '../features/voice/data/resolving_asr_provider.dart';
import '../features/voice/data/resolving_tts_provider.dart';
import '../features/voice/data/speech_to_text_asr_provider.dart';
import '../features/voice/data/tts_profile_repository.dart';
import '../features/voice/data/voice_profile_resolution.dart';
import '../features/voice/domain/asr_provider.dart';
import '../l10n/app_language.dart';
import 'theme.dart' show ThemePalette, themePaletteOf;

/// 官方服务器客户端（账号 / 问卷 / 使用心跳）。
final serverClientProvider = Provider<ServerClient>((ref) => ServerClient());

final appDatabaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});

final apiProfileRepositoryProvider = Provider<ApiProfileRepository>(
  (ref) => ApiProfileRepository(ref.watch(appDatabaseProvider)),
);

final chatRepositoryProvider = Provider<ChatRepository>(
  (ref) => ChatRepository(ref.watch(appDatabaseProvider)),
);

final characterRepositoryProvider = Provider<CharacterRepository>(
  (ref) => CharacterRepository(ref.watch(appDatabaseProvider)),
);

final loreRepositoryProvider = Provider<LoreRepository>(
  (ref) => LoreRepository(ref.watch(appDatabaseProvider)),
);

/// 云端角色卡仓库（v2.4 M6）：仅在用户主动上传/下载时访问官方服务器。
final cloudCharacterRepositoryProvider = Provider<CloudCharacterRepository>(
  (ref) => CloudCharacterRepository(
    client: ref.watch(serverClientProvider),
    settings: ref.watch(appSettingsRepositoryProvider),
    characterRepo: ref.watch(characterRepositoryProvider),
    loreRepo: ref.watch(loreRepositoryProvider),
  ),
);

/// 角色工坊：只读写角色文本，不接入 Agent 工具。
final characterAssistantProvider = Provider<CharacterAssistantService>(
  (ref) => CharacterAssistantService(
    api: ref.watch(chatApiClientProvider),
    profiles: ref.watch(apiProfileRepositoryProvider),
  ),
);

/// 表情包仓库（每角色按心情分组的贴纸库）。
final stickerRepositoryProvider = Provider<StickerRepository>(
  (ref) => StickerRepository(ref.watch(appDatabaseProvider)),
);

final appSettingsRepositoryProvider = Provider<AppSettingsRepository>(
  (ref) => AppSettingsRepository(ref.watch(appDatabaseProvider)),
);

/// App 语言（跟随系统 / 中文 / English），设置页切换后 invalidate。
final appLanguageProvider = FutureProvider<AppLanguage>((ref) async {
  return ref.watch(appSettingsRepositoryProvider).appLanguage();
});

/// 用户资料（昵称/头像）；设置页保存后 invalidate 即全局刷新。
final userProfileProvider = FutureProvider<UserProfile>((ref) async {
  final repo = ref.watch(appSettingsRepositoryProvider);
  return UserProfile(
    nickname: await repo.userNickname(),
    avatarPath: await repo.userAvatarPath(),
  );
});

/// 未归档会话流（updatedAt 倒序），会话列表页消费。
///
/// autoDispose：页面卸载即退订 drift watch（否则 ProviderScope 常驻
/// 订阅，测试里 db.close() 会等不到完成而挂死）。
final conversationsStreamProvider =
    StreamProvider.autoDispose<List<Conversation>>(
      (ref) => ref.watch(chatRepositoryProvider).watchConversations(),
    );

/// 角色流（updatedAt 倒序），会话列表页头像条消费。
final charactersStreamProvider = StreamProvider.autoDispose<List<Character>>(
  (ref) => ref.watch(characterRepositoryProvider).watchCharacters(),
);

final petModelRepositoryProvider = Provider<PetModelRepository>(
  (ref) => PetModelRepository(ref.watch(appDatabaseProvider)),
);

final ttsProfileRepositoryProvider = Provider<TtsProfileRepository>(
  (ref) => TtsProfileRepository(ref.watch(appDatabaseProvider)),
);

/// 自定义音色（音色设计）仓库。
final customVoiceRepositoryProvider = Provider<CustomVoiceRepository>(
  (ref) => CustomVoiceRepository(ref.watch(appDatabaseProvider)),
);

/// 语音编排：助手文本 → 句切分 → TTS 队列 → 播放/口型。
final voiceOrchestratorProvider = Provider<VoiceOrchestrator>((ref) {
  final db = ref.watch(appDatabaseProvider);
  final ttsProfiles = TtsProfileRepository(db);
  final queue = TtsQueueService(
    provider: ResolvingTtsProvider(
      profiles: ttsProfiles,
      chatProfiles: ref.watch(apiProfileRepositoryProvider),
      customVoices: ref.watch(customVoiceRepositoryProvider),
    ),
    player: JustAudioPlayerBackend(),
  );
  final orchestrator = VoiceOrchestrator(
    queue: queue,
    enabledCheck: ttsProfiles.voiceEnabled,
    speedGet: ttsProfiles.voiceSpeed,
    // 兜底留空：各引擎自持默认音色；写死 Edge 音色会让 MiMo 报 Unknown voice 400。
    voiceGet: () async => (await ttsProfiles.getDefault())?.voiceId ?? '',
  );
  ref.onDispose(queue.dispose);
  return orchestrator;
});

/// 聊天控制器依赖的语音出口（内部按开关自判断）。
final speechSinkProvider = Provider<AssistantSpeechSink>(
  (ref) => ref.watch(voiceOrchestratorProvider),
);

/// ASR：按设置选引擎（'mimo' 使用语音供应商 / 'custom' 独立配置 /
/// 'system' 本机），启动失败自动回退。mimo 档显式选择或自动挑 MiMo，
/// 与文本聊天模型解耦；custom 档注入独立配置（settings KV）。
final asrProviderProvider = Provider<AsrProvider>((ref) {
  final ttsProfiles = ref.read(ttsProfileRepositoryProvider);
  final apiProfiles = ref.read(apiProfileRepositoryProvider);
  return ResolvingAsrProvider(
    engineGet: () => ttsProfiles.asrEngine(),
    mimo: MimoAsrProvider(
      baseUrl: '',
      apiKey: '',
      model: '',
      apiProfileGet: () async {
        final id = await ttsProfiles.asrApiProfileId();
        return resolveVoiceApiProfile(repo: apiProfiles, selectedId: id);
      },
      // 首选 Key 失效时按顺序换其他 MiMo 供应商（不含文本聊天供应商）。
      apiProfileCandidatesGet: () async {
        final all = await apiProfiles.getAll();
        final selectedId = await ttsProfiles.asrApiProfileId();
        final selected = selectedId.isEmpty
            ? null
            : await apiProfiles.getById(selectedId);
        final result = <ApiProfile>[];
        final seen = <String>{};
        void add(ApiProfile? p) {
          if (p == null || p.apiKey.trim().isEmpty || !isMiMoProfile(p)) return;
          if (seen.add('${p.baseUrl}|${p.apiKey}')) result.add(p);
        }

        add(selected);
        for (final p in all) {
          add(p);
        }
        return result;
      },
    ),
    custom: MimoAsrProvider(
      baseUrl: '',
      apiKey: '',
      model: '',
      customConfigGet: () async {
        final c = await ttsProfiles.asrCustomConfig();
        return (baseUrl: c.baseUrl, apiKey: c.apiKey, model: c.model);
      },
    ),
    system: SpeechToTextAsrProvider(localeGet: () => ttsProfiles.asrLocale()),
  );
});

final chatApiClientProvider = Provider<ChatApiClient>(
  (ref) => OpenAiChatApiClient(),
);

/// 跨会话记忆摘要器（每次回复完成后 fire-and-forget 触发）。
final memorySummarizerProvider = Provider<MemorySummarizer>(
  (ref) => MemorySummarizer(
    chatRepo: ref.watch(chatRepositoryProvider),
    characterRepo: ref.watch(characterRepositoryProvider),
    profileRepo: ref.watch(apiProfileRepositoryProvider),
    api: ref.watch(chatApiClientProvider),
  ),
);

/// 会话标题优化器（首条回复完成后 fire-and-forget 触发）。
final titleGeneratorProvider = Provider<TitleGenerator>(
  (ref) => TitleGenerator(
    chatRepo: ref.watch(chatRepositoryProvider),
    profileRepo: ref.watch(apiProfileRepositoryProvider),
    api: ref.watch(chatApiClientProvider),
  ),
);

/// 图片消息概括器（带图消息入库后 fire-and-forget 与回复并行触发）。
final imageCaptionServiceProvider = Provider<ImageCaptionService>(
  (ref) => ImageCaptionService(
    chatRepo: ref.watch(chatRepositoryProvider),
    profileRepo: ref.watch(apiProfileRepositoryProvider),
    api: ref.watch(chatApiClientProvider),
  ),
);

/// 当前主题调色板（设置页切换后 invalidate 即全局生效）。
final themePaletteProvider = FutureProvider<ThemePalette>((ref) async {
  final repo = ref.watch(appSettingsRepositoryProvider);
  return themePaletteOf(await repo.themeKey());
});

final chatControllerProvider = NotifierProvider<ChatController, ChatUiState>(
  ChatController.new,
);
