import 'dart:convert';
import 'dart:typed_data';

import 'package:ai_roleplay_chat/core/errors/app_exception.dart';
import 'package:ai_roleplay_chat/data/local/app_database.dart';
import 'package:ai_roleplay_chat/features/settings/data/api_profile_repository.dart';
import 'package:ai_roleplay_chat/features/settings/domain/api_profile.dart';
import 'package:ai_roleplay_chat/features/voice/data/mimo_asr_provider.dart';
import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

/// 返回固定字节流的假 HTTP 适配器，并记录最近一次请求。
class _FakeAdapter implements HttpClientAdapter {
  final int statusCode;
  final List<int> body;
  RequestOptions? lastRequest;

  _FakeAdapter(this.body, {this.statusCode = 200});

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    lastRequest = options;
    return ResponseBody.fromBytes(
      body,
      statusCode,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }
}

/// 按 host 返回不同响应的适配器：bad.example.com 401，其余成功。
class _RoutingAdapter implements HttpClientAdapter {
  final List<String> hosts = [];

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    hosts.add(options.uri.host);
    if (options.uri.host == 'bad.example.com') {
      return ResponseBody.fromBytes(
        utf8.encode('{"error":{"message":"Invalid API Key"}}'),
        401,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        },
      );
    }
    return ResponseBody.fromBytes(
      utf8.encode(
        jsonEncode({
          'choices': [
            {
              'message': {'content': '备用成功'},
            },
          ],
        }),
      ),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }
}

/// 递归收集 [node] 内所有 Map 的键（用于「body 不得含 text 键」断言）。
Set<String> _findKeys(dynamic node) {
  final keys = <String>{};
  void walk(dynamic n) {
    if (n is Map) {
      n.forEach((k, v) {
        keys.add(k.toString());
        walk(v);
      });
    } else if (n is List) {
      for (final e in n) {
        walk(e);
      }
    }
  }

  walk(node);
  return keys;
}

void main() {
  late AppDatabase db;
  late ApiProfileRepository repo;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    repo = ApiProfileRepository(db);
  });

  tearDown(() => db.close());

  /// 构造被测对象；全程只用假 Key（sk-test），不触碰真实凭据。
  /// model 传空串走默认 mimo-v2.5-asr。
  MimoAsrProvider provider(
    _FakeAdapter adapter, {
    String baseUrl = 'https://example.com/v1',
  }) {
    final dio = Dio();
    dio.httpClientAdapter = adapter;
    return MimoAsrProvider(
      baseUrl: baseUrl,
      apiKey: 'sk-test',
      model: '',
      dio: dio,
    );
  }

  group('MimoAsrProvider.transcribe', () {
    test('请求形状：model/input_audio/data-url/wav，且整个 body 无 text 键', () async {
      final adapter = _FakeAdapter(
        utf8.encode(
          jsonEncode({
            'choices': [
              {
                'message': {'content': '你好'},
              },
            ],
          }),
        ),
      );
      final wav = [0x52, 0x49, 0x46, 0x46, 0x00, 0x01]; // 假 WAV 字节
      await provider(adapter).transcribe(wav);

      final req = adapter.lastRequest!;
      expect(req.uri.toString(), 'https://example.com/v1/chat/completions');
      final body = req.data as Map;
      expect(body['model'], 'mimo-v2.5-asr');
      final messages = body['messages'] as List;
      expect(messages, hasLength(1));
      expect(messages[0]['role'], 'user');
      final content = messages[0]['content'] as List;
      expect(content, hasLength(1));
      expect(content[0]['type'], 'input_audio');
      final inputAudio = content[0]['input_audio'] as Map;
      expect(inputAudio['data'], startsWith('data:audio/wav;base64,'));
      expect(inputAudio['data'], 'data:audio/wav;base64,${base64Encode(wav)}');
      expect(inputAudio['format'], 'wav');
      // 硬约束：content 数组里绝对不能有 text 片段，整个 body 不得含 text 键。
      expect(_findKeys(body), isNot(contains('text')));
      expect(jsonEncode(body), isNot(contains('"text"')));
    });

    test('选择的 API 供应商优先，ASR 模型仍用 mimo-v2.5-asr', () async {
      final adapter = _FakeAdapter(
        utf8.encode(
          jsonEncode({
            'choices': [
              {
                'message': {'content': '收到'},
              },
            ],
          }),
        ),
      );
      final dio = Dio()..httpClientAdapter = adapter;
      final provider = MimoAsrProvider(
        baseUrl: '',
        apiKey: '',
        model: '',
        apiProfileGet: () async => const ApiProfile(
          id: 'p-mimo',
          name: 'MiMo',
          baseUrl: 'https://mimo.example.com/v1',
          apiKey: 'sk-mimo',
          model: 'mimo-v2.6-flash',
          temperature: 1.0,
          extraHeaders: '{}',
          isDefault: false,
        ),
        dio: dio,
      );

      expect(await provider.transcribe([0x00]), '收到');
      final req = adapter.lastRequest!;
      expect(
        req.uri.toString(),
        'https://mimo.example.com/v1/chat/completions',
      );
      expect(req.headers['Authorization'], 'Bearer sk-mimo');
      expect((req.data as Map)['model'], 'mimo-v2.5-asr');
    });

    test('content 为字符串时原样返回', () async {
      final adapter = _FakeAdapter(
        utf8.encode(
          jsonEncode({
            'choices': [
              {
                'message': {'content': '今天天气不错'},
              },
            ],
          }),
        ),
      );
      expect(await provider(adapter).transcribe([0x00]), '今天天气不错');
    });

    test('content 为 [{"text":"a"},{"text":"b"}] 时拼接为 ab', () async {
      final adapter = _FakeAdapter(
        utf8.encode(
          jsonEncode({
            'choices': [
              {
                'message': {
                  'content': [
                    {'text': 'a'},
                    {'text': 'b'},
                  ],
                },
              },
            ],
          }),
        ),
      );
      expect(await provider(adapter).transcribe([0x00]), 'ab');
    });

    test('401 转 AuthException', () async {
      final adapter = _FakeAdapter(
        utf8.encode('{"error":{"message":"bad key"}}'),
        statusCode: 401,
      );
      await expectLater(
        provider(adapter).transcribe([0x00]),
        throwsA(isA<AuthException>()),
      );
    });

    test('首选供应商 401：自动切换下一个 MiMo 供应商', () async {
      final adapter = _RoutingAdapter();
      final dio = Dio()..httpClientAdapter = adapter;
      final provider = MimoAsrProvider(
        baseUrl: '',
        apiKey: '',
        model: '',
        dio: dio,
        apiProfileGet: () async => const ApiProfile(
          id: 'bad',
          name: 'MiMo 失效',
          baseUrl: 'https://bad.example.com/v1',
          apiKey: 'sk-bad',
          model: 'mimo-v2.6-flash',
          temperature: 1.0,
          extraHeaders: '{}',
          isDefault: false,
        ),
        apiProfileCandidatesGet: () async => const [
          ApiProfile(
            id: 'good',
            name: 'MiMo 备用',
            baseUrl: 'https://good.example.com/v1',
            apiKey: 'sk-good',
            model: 'mimo-v2.6-flash',
            temperature: 1.0,
            extraHeaders: '{}',
            isDefault: false,
          ),
        ],
      );

      expect(await provider.transcribe([0x00]), '备用成功');
      expect(adapter.hosts, ['bad.example.com', 'good.example.com']);
    });

    test('400 且带 error.message 转 ServerException（含服务端文案）', () async {
      final adapter = _FakeAdapter(
        utf8.encode('{"error":{"message":"audio too short"}}'),
        statusCode: 400,
      );
      await expectLater(
        provider(adapter).transcribe([0x00]),
        throwsA(
          isA<ServerException>().having(
            (e) => e.message,
            'message',
            contains('audio too short'),
          ),
        ),
      );
    });
  });

  group('MimoAsrProvider 构造与 canUse', () {
    test('构造不实例化录音器（懒加载，测试环境无平台通道不炸）', () {
      expect(() => provider(_FakeAdapter([])), returnsNormally);
    });

    test('canUse：专用 baseUrl 非空即可用', () async {
      expect(await provider(_FakeAdapter([])).canUse(), isTrue);
    });

    test('canUse：baseUrl 为空时只认语音供应商，不回落聊天配置', () async {
      final p = provider(_FakeAdapter([]), baseUrl: '');
      // 空库：不可用。
      expect(await p.canUse(), isFalse);

      // 即使有默认聊天配置，也不能拿文本供应商当语音供应商。
      await repo.save(
        const ApiProfile(
          id: 'c1',
          name: 'DeepSeek',
          baseUrl: 'https://api.deepseek.com/v1',
          apiKey: 'sk-test',
          model: 'deepseek-chat',
          temperature: 1.0,
          extraHeaders: '{}',
          isDefault: true,
        ),
      );
      expect(await p.canUse(), isFalse);

      // 注入 MiMo 语音供应商后可用。
      final withVoice = MimoAsrProvider(
        baseUrl: '',
        apiKey: '',
        model: '',
        apiProfileGet: () async => const ApiProfile(
          id: 'v1',
          name: 'MiMo',
          baseUrl: 'https://token-plan-cn.xiaomimimo.com/v1',
          apiKey: 'sk-voice',
          model: 'mimo-v2.6-flash',
          temperature: 1.0,
          extraHeaders: '{}',
          isDefault: false,
        ),
        dio: Dio(),
      );
      expect(await withVoice.canUse(), isTrue);
    });
  });

  group('ASR 独立配置（customConfigGet 注入）', () {
    /// 构造带独立配置回调的被测对象（模拟语音界面「独立配置」档）。
    MimoAsrProvider customProvider(
      _FakeAdapter adapter, {
      ({String baseUrl, String apiKey, String model})? config,
    }) {
      final dio = Dio();
      dio.httpClientAdapter = adapter;
      return MimoAsrProvider(
        baseUrl: '',
        apiKey: '',
        model: '',
        customConfigGet: () async => config,
        dio: dio,
      );
    }

    test('独立配置非空：优先于聊天配置，canUse 为真，模型名用配置值', () async {
      // 只有独立配置，没有任何聊天配置。
      final p = customProvider(
        _FakeAdapter([]),
        config: (
          baseUrl: 'https://voice.example.com/v1',
          apiKey: 'sk-voice',
          model: 'my-asr-1',
        ),
      );
      expect(await p.canUse(), isTrue);

      // 转写请求应打到独立配置的地址，带独立 Key 与模型名。
      final adapter = _FakeAdapter(
        utf8.encode(
          jsonEncode({
            'choices': [
              {
                'message': {'content': 'hi'},
              },
            ],
          }),
        ),
      );
      await customProvider(
        adapter,
        config: (
          baseUrl: 'https://voice.example.com/v1',
          apiKey: 'sk-voice',
          model: 'my-asr-1',
        ),
      ).transcribe([0x00]);
      final req = adapter.lastRequest!;
      expect(
        req.uri.toString(),
        'https://voice.example.com/v1/chat/completions',
      );
      expect(_header(req, 'authorization'), 'Bearer sk-voice');
      expect((req.data as Map)['model'], 'my-asr-1');
    });

    test('独立配置为空且无语音供应商：canUse 为假，不回落聊天配置', () async {
      final p = customProvider(_FakeAdapter([]));
      expect(await p.canUse(), isFalse);

      await repo.save(
        const ApiProfile(
          id: 'c1',
          name: 'DeepSeek',
          baseUrl: 'https://api.deepseek.com/v1',
          apiKey: 'sk-chat',
          model: 'deepseek-chat',
          temperature: 1.0,
          extraHeaders: '{}',
          isDefault: true,
        ),
      );
      // 文本聊天供应商不会被拿去请求 ASR。
      expect(await p.canUse(), isFalse);
      await expectLater(p.transcribe([0x00]), throwsA(isA<AuthException>()));
    });
  });
}

/// 取请求头（大小写不敏感），缺省空串。
String _header(RequestOptions o, String name) {
  for (final e in o.headers.entries) {
    if (e.key.toLowerCase() == name.toLowerCase()) return e.value.toString();
  }
  return '';
}
