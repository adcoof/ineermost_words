/// MiMo ASR：小米 MiMo 语音识别（chat.completions + input_audio）。
///
/// 形态：POST {baseUrl}/chat/completions，model=mimo-v2.5-asr，
/// messages = [{role:user, content:[{type:input_audio,
///   input_audio:{data:"data:audio/wav;base64,...", format:"wav"}}]}]。
/// 注意：**不能带任何 text 片段**，否则 400（网关注入文本提示）。
/// 转写结果在 `choices[0].message.content`。
///
/// 按住说话的交互：start 用 `record` 录 WAV，stop 落盘后送识别并回调 onFinal。
library;

import 'dart:convert';
import 'dart:io';

import 'package:ai_roleplay_chat/l10n/app_localizations.dart';
import 'package:dio/dio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../../../core/errors/app_exception.dart';
import '../../chat/data/chat_api_client.dart'
    show OpenAiChatApiClient, mapDioException;
import '../../settings/domain/api_profile.dart';
import '../domain/asr_provider.dart';

class MimoAsrProvider implements AsrProvider {
  final Dio _dio;

  /// 录音器懒加载：构造时不实例化（测试环境无平台通道会炸），start 时再建。
  AudioRecorder? _rec;

  /// 该 ASR 专用配置（由语音供应商解析器注入）。
  final String baseUrl;
  final String apiKey;
  final String model;

  /// 独立配置（语音界面「独立配置」档）。
  /// custom 档实例注入；mimo 档不注入。
  final Future<({String baseUrl, String apiKey, String model})?> Function()?
  customConfigGet;

  /// 「语音 API 供应商」选择（mimo 档注入）：显式选择或自动 MiMo。
  final Future<ApiProfile?> Function()? apiProfileGet;

  /// MiMo 备用供应商（mimo 档注入）：首选 Key 失效时依次尝试。
  final Future<List<ApiProfile>> Function()? apiProfileCandidatesGet;

  AsrCallbacks? _callbacks;
  bool _recording = false;
  String? _recordPath;

  MimoAsrProvider({
    required this.baseUrl,
    required this.apiKey,
    required this.model,
    this.customConfigGet,
    this.apiProfileGet,
    this.apiProfileCandidatesGet,
    Dio? dio,
    AudioRecorder? recorder,
  }) : _dio =
           dio ??
           Dio(
             BaseOptions(
               connectTimeout: const Duration(seconds: 15),
               receiveTimeout: const Duration(seconds: 60),
             ),
           ),
       _rec = recorder;

  static const String defaultModel = 'mimo-v2.5-asr';

  /// 独立配置（若注入且回调返回非空 baseUrl）。
  Future<ApiProfile?> _customEndpoint() async {
    final get = customConfigGet;
    if (get == null) return null;
    final c = await get();
    if (c == null || c.baseUrl.trim().isEmpty) return null;
    return ApiProfile(
      id: '',
      name: '',
      baseUrl: c.baseUrl.trim(),
      apiKey: c.apiKey.trim(),
      model: c.model,
      temperature: 1.0,
      extraHeaders: '{}',
      isDefault: false,
    );
  }

  Future<ApiProfile> _resolveEndpoint() async {
    if (baseUrl.trim().isNotEmpty) {
      return ApiProfile(
        id: '',
        name: '',
        baseUrl: baseUrl.trim(),
        apiKey: apiKey.trim(),
        model: model,
        temperature: 1.0,
        extraHeaders: '{}',
        isDefault: false,
      );
    }
    final custom = await _customEndpoint();
    if (custom != null) return custom;
    final selected = await apiProfileGet?.call();
    if (selected != null) return selected;
    throw AuthException(tr('请先在「语音」中选择 MiMo API 供应商'));
  }

  /// 该 ASR 能否启用：专用 baseUrl 非空，或独立配置非空，
  /// 或存在可用的 MiMo 语音供应商。
  Future<bool> canUse() async {
    if (baseUrl.trim().isNotEmpty) return true;
    if (await _customEndpoint() != null) return true;
    if (await apiProfileGet?.call() != null) return true;
    final candidates = await apiProfileCandidatesGet?.call();
    return candidates != null &&
        candidates.any((p) => p.apiKey.trim().isNotEmpty);
  }

  @override
  Future<void> start(AsrCallbacks callbacks) async {
    if (_recording) return;
    _callbacks = callbacks;
    final dir = await getTemporaryDirectory();
    _recordPath =
        '${dir.path}/asr_${DateTime.now().millisecondsSinceEpoch}.wav';
    try {
      final rec = _rec ??= AudioRecorder();
      await rec.start(
        const RecordConfig(
          encoder: AudioEncoder.wav,
          sampleRate: 16000,
          numChannels: 1,
        ),
        path: _recordPath!,
      );
      _recording = true;
    } catch (e) {
      _recordPath = null;
      callbacks.onError(UnknownException(tr('无法开始录音'), e));
    }
  }

  @override
  Future<void> stop() async {
    if (!_recording) return;
    _recording = false;
    final cb = _callbacks;
    try {
      final path = await _rec?.stop();
      final file = File(path ?? _recordPath ?? '');
      if (path == null || !await file.exists() || await file.length() < 128) {
        // 录音过短/失败：按空结果收尾（不弹错，用户只是没说话）。
        cb?.onFinal('');
        return;
      }
      final bytes = await file.readAsBytes();
      await file.delete();
      final text = await transcribe(bytes);
      cb?.onFinal(text);
    } catch (e) {
      if (e is AppException) {
        cb?.onError(e);
      } else {
        cb?.onError(UnknownException(tr('语音识别失败'), e));
      }
    } finally {
      _recordPath = null;
    }
  }

  @override
  Future<void> cancel() async {
    if (!_recording) return;
    _recording = false;
    _callbacks = null;
    try {
      await _rec?.cancel();
    } catch (_) {}
    _recordPath = null;
  }

  /// 送云端识别；返回转写文本（可为空串）。
  ///
  /// 公开方法：供单测直调（不经过录音链路），录音链路在 [stop] 里调用它。
  Future<String> transcribe(List<int> wavBytes) async {
    // 模型优先级：构造 model > 独立配置 model > 默认（聊天回落档用默认，
    // 不能拿聊天模型名当 ASR 模型）。
    var asrModel = model.trim();
    if (asrModel.isEmpty) {
      asrModel = (await _customEndpoint())?.model.trim() ?? '';
    }
    if (asrModel.isEmpty) asrModel = defaultModel;
    final wavB64 = base64Encode(wavBytes);

    // 首选 + MiMo 备用供应商；某个 Key 失效时换下一个，而不是整条失败。
    Object? firstError;
    final endpoints = <ApiProfile>[];
    try {
      endpoints.add(await _resolveEndpoint());
    } catch (e) {
      firstError = e;
    }
    final candidates =
        await apiProfileCandidatesGet?.call() ?? const <ApiProfile>[];
    for (final p in candidates) {
      if (p.baseUrl.trim().isEmpty || p.apiKey.trim().isEmpty) continue;
      final duplicate = endpoints.any(
        (e) => e.baseUrl == p.baseUrl && e.apiKey == p.apiKey,
      );
      if (!duplicate) endpoints.add(p);
    }
    if (endpoints.isEmpty) {
      throw firstError is AppException
          ? firstError
          : AuthException(tr('请先在「语音」中选择 MiMo API 供应商'));
    }

    for (final endpoint in endpoints) {
      try {
        return await _transcribeWith(endpoint, asrModel, wavB64);
      } catch (e) {
        firstError ??= e;
        // 只对鉴权失败换供应商；网络/格式错误换人也没用。
        if (e is! AuthException) rethrow;
      }
    }
    if (firstError is AppException) throw firstError;
    throw UnknownException(tr('语音识别失败'), firstError);
  }

  Future<String> _transcribeWith(
    ApiProfile endpoint,
    String asrModel,
    String wavB64,
  ) async {
    try {
      final response = await _dio.post<dynamic>(
        OpenAiChatApiClient.completionsUrl(endpoint.baseUrl),
        data: {
          'model': asrModel,
          'messages': [
            {
              'role': 'user',
              'content': [
                {
                  'type': 'input_audio',
                  'input_audio': {
                    // data-url 形式（裸 base64 也可，统一 data-url）。
                    'data': 'data:audio/wav;base64,$wavB64',
                    'format': 'wav',
                  },
                },
              ],
            },
          ],
        },
        options: Options(
          headers: {
            'Content-Type': 'application/json',
            if (endpoint.apiKey.isNotEmpty)
              'Authorization': 'Bearer ${endpoint.apiKey}',
          },
          validateStatus: (_) => true,
        ),
      );
      final status = response.statusCode ?? 0;
      final data = response.data;
      if (status < 200 || status >= 300) {
        final msg = _errorMessage(data) ?? 'HTTP $status';
        if (status == 401 || status == 403) {
          throw AuthException(trArgs('识别鉴权失败：{msg}', {'msg': msg}));
        }
        throw ServerException(
          trArgs('识别请求失败：{msg}', {'msg': msg}),
          null,
          status,
        );
      }
      return _content(data) ?? '';
    } on DioException catch (e) {
      throw mapDioException(e);
    }
  }

  /// 取 `choices[0].message.content`（可能是字符串或分段列表）。
  static String? _content(dynamic data) {
    try {
      if (data is String) data = jsonDecode(data);
      if (data is Map) {
        final choices = data['choices'];
        if (choices is List && choices.isNotEmpty) {
          final c = choices[0]['message']['content'];
          if (c is String) return c;
          if (c is List) {
            return [
              for (final part in c)
                if (part is Map && part['text'] is String) part['text'],
            ].join();
          }
        }
      }
    } catch (_) {}
    return null;
  }

  static String? _errorMessage(dynamic data) {
    try {
      if (data is String) data = jsonDecode(data);
      if (data is Map && data['error'] is Map) {
        return (data['error'] as Map)['message']?.toString();
      }
    } catch (_) {}
    return null;
  }
}
