/// 语音设置：语音回复开关/语速、TTS 引擎与发音人（MiMo 默认）、
/// ASR 引擎与语言、试听。
///
/// 语音与文本聊天解耦：TTS/ASR 各自选择 MiMo API 供应商，默认自动挑
/// MiMo，不回落到聊天默认。TTS 的 OpenAI 档挂独立 URL/Key/模型名表单；
/// ASR 的「独立配置」档挂同样表单。
library;

import 'package:ai_roleplay_chat/l10n/app_localizations.dart';

import 'package:ai_roleplay_chat/l10n/app_text.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../settings/domain/api_profile.dart';
import '../../settings/presentation/api_profiles_page.dart';
import '../data/edge_tts_provider.dart';
import '../data/mimo_tts_provider.dart';
import '../data/openai_tts_provider.dart';
import '../data/system_tts_provider.dart';
import '../data/voice_profile_resolution.dart';
import '../domain/tts_provider.dart';
import 'voice_design_page.dart';

class VoiceSettingsPage extends ConsumerStatefulWidget {
  const VoiceSettingsPage({super.key});

  @override
  ConsumerState<VoiceSettingsPage> createState() => _VoiceSettingsPageState();
}

class _VoiceSettingsPageState extends ConsumerState<VoiceSettingsPage> {
  bool _enabled = false;
  double _speed = 1.0;
  String _provider = 'edge';
  String _voiceId = 'zh-CN-XiaoxiaoNeural';
  String _model = 'tts-1';

  /// ASR 引擎：'mimo'（语音供应商，默认 MiMo）| 'custom'（独立配置）|
  /// 'system'（本机）。
  String _asrEngine = 'mimo';
  String _asrLocale = 'zh_CN';

  bool _loaded = false;
  List<TtsVoice> _voices = const [];
  late final TextEditingController _modelController;

  /// TTS OpenAI 档的独立 API（存 tts_profiles 行；Key 落库前不回填明文到 UI）。
  late final TextEditingController _openaiUrlController;
  late final TextEditingController _openaiKeyController;

  /// ASR 独立配置档的表单（存 settings KV）。
  late final TextEditingController _asrUrlController;
  late final TextEditingController _asrKeyController;
  late final TextEditingController _asrModelController;

  /// TTS/ASR 各自选择的 API 供应商（空=自动挑 MiMo）。
  List<ApiProfile> _apiProfiles = const [];
  String _ttsApiProfileId = '';
  String _asrApiProfileId = '';

  @override
  void initState() {
    super.initState();
    _modelController = TextEditingController(text: _model);
    _openaiUrlController = TextEditingController();
    _openaiKeyController = TextEditingController();
    _asrUrlController = TextEditingController();
    _asrKeyController = TextEditingController();
    _asrModelController = TextEditingController();
    _load();
  }

  @override
  void dispose() {
    _modelController.dispose();
    _openaiUrlController.dispose();
    _openaiKeyController.dispose();
    _asrUrlController.dispose();
    _asrKeyController.dispose();
    _asrModelController.dispose();
    super.dispose();
  }

  /// 各引擎发音人清单；MiMo 档尾部并入自定义音色（音色工坊创建）。
  Future<List<TtsVoice>> _voicesFor(String provider) async {
    final base = switch (provider) {
      'mimo' => MimoTtsProvider.staticVoices,
      'openai' => OpenAiTtsProvider.staticVoices,
      // 系统分支取设备系统音色，不能用解析器列表（那会显示默认引擎的发音人）。
      'system' => await SystemTtsProvider().listVoices(),
      _ => EdgeTtsProvider.staticVoices,
    };
    if (provider != 'mimo') return base;
    final customs = await ref.read(customVoiceRepositoryProvider).listAll();
    return [
      ...base,
      for (final v in customs)
        TtsVoice('custom:${v.id}', '${v.name}${tr('（自定义）')}'),
    ];
  }

  Future<void> _load() async {
    final repo = ref.read(ttsProfileRepositoryProvider);
    // 一次性把默认 TTS 迁移为 MiMo（Key/地址为空时回落默认聊天配置）。
    await repo.ensureMimoDefault(
      () async =>
          (await ref.read(apiProfileRepositoryProvider).getDefault()) != null,
    );
    // 缺省档与运行时 ResolvingTtsProvider._primary() 一致：
    // 无已存 profile 时按有无聊天配置决定 MiMo/Edge，避免设置页与运行时所指不一。
    final profile =
        await repo.getDefault() ??
        ((await ref.read(apiProfileRepositoryProvider).getDefault()) != null
            ? repo.builtinMimo()
            : repo.builtinEdge());
    final voices = await _voicesFor(profile.provider);
    final enabled = await repo.voiceEnabled();
    final speed = await repo.voiceSpeed();
    final asrEngine = await repo.asrEngine();
    final asrLocale = await repo.asrLocale();
    final asrCustom = await repo.asrCustomConfig();
    final apiProfileRepo = ref.read(apiProfileRepositoryProvider);
    final apiProfiles = await apiProfileRepo.getAll();
    // 展示实际生效的供应商：用户显式选择优先，否则自动挑 MiMo。
    // 这样聊天换成 DeepSeek 后，语音设置不会误显示「跟随聊天」。
    final effectiveTts = await resolveVoiceApiProfile(
      repo: apiProfileRepo,
      selectedId: await repo.ttsApiProfileId(),
    );
    final effectiveAsr = await resolveVoiceApiProfile(
      repo: apiProfileRepo,
      selectedId: await repo.asrApiProfileId(),
    );
    final ids = apiProfiles.map((p) => p.id).toSet();
    if (!mounted) return;
    setState(() {
      _enabled = enabled;
      _speed = speed;
      _asrEngine = asrEngine;
      _asrLocale = asrLocale;
      _provider = profile.provider;
      _voiceId = profile.voiceId.isEmpty
          ? (voices.isNotEmpty ? voices.first.id : '')
          : profile.voiceId;
      // 模型缺省值按引擎取：MiMo 用 mimo-v2.5-tts，其余用 tts-1。
      _model = profile.model.isEmpty
          ? (profile.provider == 'mimo'
                ? MimoTtsProvider.defaultModel
                : 'tts-1')
          : profile.model;
      _modelController.text = _model;
      _openaiUrlController.text = profile.baseUrl;
      _openaiKeyController.text = profile.apiKey;
      _asrUrlController.text = asrCustom.baseUrl;
      _asrKeyController.text = asrCustom.apiKey;
      _asrModelController.text = asrCustom.model;
      _apiProfiles = apiProfiles;
      _ttsApiProfileId = ids.contains(effectiveTts?.id) ? effectiveTts!.id : '';
      _asrApiProfileId = ids.contains(effectiveAsr?.id) ? effectiveAsr!.id : '';
      _voices = voices;
      _loaded = true;
    });
  }

  /// 从 API 供应商页返回后只刷新选择列表，保留本页未保存的语音编辑。
  Future<void> _refreshApiProfiles() async {
    final profiles = await ref.read(apiProfileRepositoryProvider).getAll();
    if (!mounted) return;
    final ids = profiles.map((p) => p.id).toSet();
    setState(() {
      _apiProfiles = profiles;
      if (!ids.contains(_ttsApiProfileId)) _ttsApiProfileId = '';
      if (!ids.contains(_asrApiProfileId)) _asrApiProfileId = '';
    });
  }

  /// 从音色工坊返回时只刷新发音人清单，保留本页未保存的其他编辑。
  Future<void> _refreshVoices() async {
    final voices = await _voicesFor(_provider);
    if (!mounted) return;
    setState(() => _voices = voices);
  }

  Future<void> _providerChanged(String? v) async {
    final provider = v ?? 'edge';
    final voices = await _voicesFor(provider);
    setState(() {
      _provider = provider;
      _voices = voices;
      _voiceId = voices.isNotEmpty ? voices.first.id : '';
      // 模型框里残留的其他引擎默认值换成当前引擎默认；自定义模型名保留。
      final text = _modelController.text.trim();
      final fallback = provider == 'mimo'
          ? MimoTtsProvider.defaultModel
          : 'tts-1';
      if (text.isEmpty ||
          text == 'tts-1' ||
          text == MimoTtsProvider.defaultModel) {
        _model = fallback;
        _modelController.text = fallback;
      }
    });
  }

  Future<void> _save() async {
    final repo = ref.read(ttsProfileRepositoryProvider);
    final existing = await repo.getDefault();
    final profile =
        (existing ??
                (_provider == 'mimo' ? repo.builtinMimo() : repo.builtinEdge()))
            .copyWith(
              provider: _provider,
              voiceId: _voiceId,
              speed: _speed,
              model: _modelController.text.trim(),
              // 独立 API 只在 OpenAI 档生效（存 profile 行）；其余引擎清空，
              // 保持「MiMo 永远复用聊天配置」的语义。
              baseUrl: _provider == 'openai'
                  ? _openaiUrlController.text.trim()
                  : '',
              apiKey: _provider == 'openai'
                  ? _openaiKeyController.text.trim()
                  : '',
              isDefault: true,
              name: tr(switch (_provider) {
                'mimo' => 'MiMo 语音',
                'openai' => 'OpenAI 兼容 TTS',
                'system' => '系统语音',
                _ => 'Edge 免费语音',
              }),
            );
    // 一律落库（含 builtin-edge 首次配置），否则用户选的引擎/发音人
    // 重启后丢失，会静默回落到 Edge 默认 —— 「没声音」的元凶之一。
    await repo.save(profile);
    await repo.setVoiceEnabled(_enabled);
    await repo.setVoiceSpeed(_speed);
    await repo.setAsrEngine(_asrEngine);
    await repo.setAsrLocale(_asrLocale);
    await repo.setTtsApiProfileId(_ttsApiProfileId);
    await repo.setAsrApiProfileId(_asrApiProfileId);
    await repo.setAsrCustomConfig(
      baseUrl: _asrUrlController.text,
      apiKey: _asrKeyController.text,
      model: _asrModelController.text,
    );
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: AppText('语音设置已保存')));
    }
  }

  Widget _apiProfilePicker({
    required String label,
    required String helper,
    required String value,
    required ValueChanged<String> onChanged,
  }) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppText(label),
                const SizedBox(height: 2),
                AppText(helper, style: theme.textTheme.bodySmall),
              ],
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: 150,
            child: DropdownButton<String>(
              isExpanded: true,
              value: value,
              items: [
                const DropdownMenuItem(
                  value: '',
                  child: AppText('自动（优先 MiMo）'),
                ),
                for (final profile in _apiProfiles)
                  DropdownMenuItem(
                    value: profile.id,
                    child: Text(profile.name, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (v) => onChanged(v ?? ''),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _preview() async {
    await _save();
    final queue = ref.read(voiceOrchestratorProvider).queue;
    queue.clear();
    queue.enqueue(tr('你好，我是你的桌宠搭档，试听效果如何？'), speed: _speed, voiceId: _voiceId);
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return Scaffold(
      appBar: AppBar(title: const AppText('语音')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SwitchListTile(
            title: const AppText('语音回复'),
            subtitle: const AppText('AI 的回复逐句朗读，桌宠同步口型'),
            value: _enabled,
            onChanged: (v) => setState(() => _enabled = v),
          ),
          ListTile(
            title: Text(
              trArgs('语速 {speed}x', {'speed': _speed.toStringAsFixed(1)}),
            ),
            subtitle: Slider(
              value: _speed,
              min: 0.5,
              max: 2.0,
              divisions: 15,
              onChanged: (v) => setState(() => _speed = v),
            ),
          ),
          const Divider(),
          const ListTile(
            title: AppText(
              'TTS 引擎',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SegmentedButton<String>(
              segments: const [
                ButtonSegment(
                  value: 'mimo',
                  label: FittedBox(fit: BoxFit.scaleDown, child: Text('MiMo')),
                ),
                ButtonSegment(value: 'edge', label: Text('Edge')),
                ButtonSegment(value: 'openai', label: Text('OpenAI')),
                ButtonSegment(value: 'system', label: AppText('系统')),
              ],
              selected: {_provider},
              style: SegmentedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                textStyle: const TextStyle(fontSize: 13),
              ),
              onSelectionChanged: (s) => unawaited(_providerChanged(s.first)),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Text(
              tr(switch (_provider) {
                'mimo' => '小米 MiMo 云端语音，默认自动使用 MiMo 供应商，与聊天模型解耦',
                'openai' =>
                  '走中转站或官方 /audio/speech；填 MiMo 地址会自动改用 MiMo 语音协议；留空则用已选语音供应商',
                'system' => '离线兜底，依赖设备自带 TTS 引擎',
                _ => '微软神经语音，免费，需联网',
              }),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          if (_provider == 'mimo') ...[
            ListTile(
              title: TextField(
                decoration: InputDecoration(
                  labelText: tr('MiMo 模型（默认 mimo-v2.5-tts）'),
                  border: OutlineInputBorder(),
                ),
                controller: _modelController,
                maxLines: 1,
              ),
            ),
            _apiProfilePicker(
              label: '语音接口供应商',
              helper: '独立于聊天模型；默认自动选 MiMo，DeepSeek 不支持语音',
              value: _ttsApiProfileId,
              onChanged: (v) => setState(() => _ttsApiProfileId = v),
            ),
          ],
          if (_provider == 'openai') ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: TextField(
                controller: _openaiUrlController,
                decoration: InputDecoration(
                  labelText: tr('API 地址（如 https://api.openai.com/v1）'),
                  helperText: tr('留空则复用「API 供应商」里的默认配置'),
                  border: OutlineInputBorder(),
                ),
                keyboardType: TextInputType.url,
                maxLines: 1,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: TextField(
                controller: _openaiKeyController,
                decoration: InputDecoration(
                  labelText: 'API Key',
                  border: OutlineInputBorder(),
                ),
                obscureText: true,
                maxLines: 1,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: TextField(
                controller: _modelController,
                decoration: InputDecoration(
                  labelText: tr('模型名（留空用 tts-1）'),
                  border: OutlineInputBorder(),
                ),
                maxLines: 1,
              ),
            ),
          ],
          if (_voices.isNotEmpty)
            ListTile(
              title: const AppText('发音人'),
              trailing: DropdownButton<String>(
                value: _voices.any((v) => v.id == _voiceId) ? _voiceId : null,
                hint: Text(_voiceId.isEmpty ? tr('默认') : _voiceId),
                items: [
                  for (final v in _voices)
                    DropdownMenuItem(value: v.id, child: AppText(v.name)),
                ],
                onChanged: (v) => setState(() => _voiceId = v ?? _voiceId),
              ),
            ),
          ListTile(
            leading: const Icon(Icons.record_voice_over_outlined),
            title: const AppText('音色工坊（自定义音色）'),
            subtitle: const AppText('用一句话描述定制音色，由 MiMo voicedesign 合成'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () async {
              await Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const VoiceDesignPage()),
              );
              // 返回后刷新发音人清单（可能新增/删除了自定义音色）。
              await _refreshVoices();
            },
          ),
          const Divider(),
          const ListTile(
            title: AppText(
              '按住说话 · 识别引擎',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SegmentedButton<String>(
              segments: const [
                ButtonSegment(
                  value: 'mimo',
                  label: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: AppText('MiMo 云端'),
                  ),
                ),
                ButtonSegment(value: 'custom', label: AppText('独立配置')),
                ButtonSegment(value: 'system', label: AppText('系统本机')),
              ],
              selected: {_asrEngine},
              style: SegmentedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                textStyle: const TextStyle(fontSize: 13),
              ),
              onSelectionChanged: (s) => setState(() => _asrEngine = s.first),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Text(
              tr(switch (_asrEngine) {
                'custom' => '识别走下方独立的接口配置，失败自动回退本机',
                'system' => '系统识别依赖设备自带服务',
                _ => '云端识别使用 MiMo 供应商（与聊天模型解耦），失败自动回退本机',
              }),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          if (_asrEngine == 'mimo')
            _apiProfilePicker(
              label: '识别接口供应商',
              helper: '独立于聊天模型；默认自动选 MiMo，DeepSeek 不支持识别',
              value: _asrApiProfileId,
              onChanged: (v) => setState(() => _asrApiProfileId = v),
            ),
          if (_asrEngine == 'custom') ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: TextField(
                controller: _asrUrlController,
                decoration: InputDecoration(
                  labelText: tr('API 地址（如 https://api.example.com/v1）'),
                  helperText: tr(
                    '需兼容 MiMo ASR 协议（chat/completions + input_audio）',
                  ),
                  border: OutlineInputBorder(),
                ),
                keyboardType: TextInputType.url,
                maxLines: 1,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: TextField(
                controller: _asrKeyController,
                decoration: InputDecoration(
                  labelText: 'API Key',
                  border: OutlineInputBorder(),
                ),
                obscureText: true,
                maxLines: 1,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: TextField(
                controller: _asrModelController,
                decoration: InputDecoration(
                  labelText: tr('模型名（留空用 mimo-v2.5-asr）'),
                  border: OutlineInputBorder(),
                ),
                maxLines: 1,
              ),
            ),
          ],
          ListTile(
            title: const AppText('识别语言（按住说话）'),
            trailing: DropdownButton<String>(
              value: _asrLocale,
              items: const [
                DropdownMenuItem(value: 'zh_CN', child: AppText('中文')),
                DropdownMenuItem(value: 'en_US', child: Text('English')),
              ],
              onChanged: (v) => setState(() => _asrLocale = v ?? 'zh_CN'),
            ),
          ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.cloud_outlined),
            title: const AppText('管理 API 供应商'),
            subtitle: const AppText('聊天、TTS、ASR 可以分别选择不同供应商'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () async {
              await Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const ApiProfilesPage()),
              );
              await _refreshApiProfiles();
            },
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            icon: const Icon(Icons.record_voice_over),
            label: const AppText('保存并试听'),
            onPressed: _preview,
          ),
        ],
      ),
    );
  }
}
