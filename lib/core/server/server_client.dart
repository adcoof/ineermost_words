/// 心语官方服务器（ineermostwords）API 客户端：账号登录、问卷、使用心跳、
/// 以及用户主动上传的云端角色卡（v2.4）。
///
/// 只与官方服务器通信；对话内容、角色记忆、API Key 等本地数据不会上传，
/// 角色卡仅在用户显式点击「上传到云端 / 保存到云端」时发送。
library;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

/// 官方服务器 API 根地址与网页地址。
const String kServerApiBase = 'https://ineermostwords.sigborn.xyz/api/v1';
const String kServerWebBase = 'https://ineermostwords.sigborn.xyz';
const String kServerAccountUrl = '$kServerWebBase/account/';
const String kServerAdminUrl = '$kServerWebBase/admin/';

/// 登录态变更通知：设置页退出登录后通知门禁回到登录页。
final ValueNotifier<int> serverAuthRevision = ValueNotifier<int>(0);

class ServerApiException implements Exception {
  final String message;
  final int? status;

  const ServerApiException(this.message, {this.status});

  @override
  String toString() => message;
}

class ServerClient {
  ServerClient({Dio? dio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              baseUrl: kServerApiBase,
              connectTimeout: const Duration(seconds: 8),
              receiveTimeout: const Duration(seconds: 12),
              sendTimeout: const Duration(seconds: 8),
              headers: const {'Accept': 'application/json'},
            ),
          );

  final Dio _dio;

  Map<String, dynamic> _asMap(dynamic data) =>
      data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{};

  String _extractMessage(DioException e) {
    final data = e.response?.data;
    if (data is Map) {
      final msg = data['message'];
      if (msg is String && msg.isNotEmpty) return msg;
      final err = data['error'];
      if (err is Map && err['message'] is String) {
        final m = err['message'] as String;
        if (m.isNotEmpty) return m;
      } else if (err is String && err.isNotEmpty) {
        return err;
      }
    }
    return '网络连接失败，请稍后重试';
  }

  Options _authOptions(String? token) => Options(
    headers: token != null && token.trim().isNotEmpty
        ? {'Authorization': 'Bearer ${token.trim()}'}
        : null,
  );

  Map<String, dynamic> _unwrapEnvelope(
    dynamic raw, {
    String fallback = '请求失败',
  }) {
    final body = _asMap(raw);
    if (body['code'] == 200) {
      return _asMap(body['data']);
    }
    throw ServerApiException('${body['message'] ?? fallback}');
  }

  /// 用户名/密码登录，返回 `{token, user}`。
  Future<Map<String, dynamic>> login({
    required String username,
    required String password,
  }) async {
    try {
      final res = await _dio.post<dynamic>(
        '/auth/login',
        data: {'username': username, 'password': password},
      );
      return _unwrapEnvelope(res.data, fallback: '登录失败');
    } on DioException catch (e) {
      throw ServerApiException(
        _extractMessage(e),
        status: e.response?.statusCode,
      );
    }
  }

  /// 发送邮箱验证码（注册 / 找回密码 / 绑定邮箱）。
  Future<void> sendCode(String email) async {
    try {
      final res = await _dio.post<dynamic>(
        '/auth/send-code',
        data: {'email': email},
      );
      _unwrapEnvelope(res.data, fallback: '发送验证码失败');
    } on DioException catch (e) {
      throw ServerApiException(
        _extractMessage(e),
        status: e.response?.statusCode,
      );
    }
  }

  /// 注册账号，返回 `{token, user}`。
  Future<Map<String, dynamic>> register({
    required String username,
    required String password,
    required String email,
    required String code,
  }) async {
    try {
      final res = await _dio.post<dynamic>(
        '/auth/register',
        data: {
          'username': username,
          'password': password,
          'email': email,
          'code': code,
        },
      );
      return _unwrapEnvelope(res.data, fallback: '注册失败');
    } on DioException catch (e) {
      throw ServerApiException(
        _extractMessage(e),
        status: e.response?.statusCode,
      );
    }
  }

  /// 找回密码：发送重置验证码。
  Future<void> sendResetCode(String email) async {
    try {
      final res = await _dio.post<dynamic>(
        '/auth/reset-code',
        data: {'email': email},
      );
      _unwrapEnvelope(res.data, fallback: '发送验证码失败');
    } on DioException catch (e) {
      throw ServerApiException(
        _extractMessage(e),
        status: e.response?.statusCode,
      );
    }
  }

  /// 找回密码：用邮箱验证码重置密码。
  Future<void> resetPassword({
    required String email,
    required String code,
    required String newPassword,
  }) async {
    try {
      final res = await _dio.post<dynamic>(
        '/auth/reset-password',
        data: {'email': email, 'code': code, 'newPassword': newPassword},
      );
      _unwrapEnvelope(res.data, fallback: '重置密码失败');
    } on DioException catch (e) {
      throw ServerApiException(
        _extractMessage(e),
        status: e.response?.statusCode,
      );
    }
  }

  /// 当前登录用户信息。
  Future<Map<String, dynamic>> userInfo(String token) async {
    try {
      final res = await _dio.get<dynamic>(
        '/user/info',
        options: _authOptions(token),
      );
      return _unwrapEnvelope(res.data, fallback: '获取用户信息失败');
    } on DioException catch (e) {
      throw ServerApiException(
        _extractMessage(e),
        status: e.response?.statusCode,
      );
    }
  }

  /// 拉取当前生效的官方公告（公开接口，按平台/版本过滤）。
  Future<List<Map<String, dynamic>>> announcements({
    String? platform,
    String? version,
  }) async {
    try {
      final query = <String, dynamic>{
        if (platform != null && platform.isNotEmpty) 'platform': platform,
        if (version != null && version.isNotEmpty) 'version': version,
      };
      final res = await _dio.get<dynamic>(
        '/announcements',
        queryParameters: query,
      );
      final data = _asMap(res.data);
      final raw = data['announcements'];
      if (raw is! List) return const [];
      return [
        for (final item in raw)
          if (item is Map) Map<String, dynamic>.from(item),
      ];
    } on DioException catch (e) {
      throw ServerApiException(
        _extractMessage(e),
        status: e.response?.statusCode,
      );
    }
  }

  /// 获取当前问卷（无生效问卷返回 null）。
  Future<Map<String, dynamic>?> activeSurvey({
    String? token,
    String? installId,
  }) async {
    try {
      final query = <String, dynamic>{
        if (installId != null && installId.isNotEmpty) 'install_id': installId,
      };
      final res = await _dio.get<dynamic>(
        '/survey/active',
        queryParameters: query,
        options: _authOptions(token),
      );
      final body = _asMap(res.data);
      final survey = body['survey'];
      return survey is Map ? Map<String, dynamic>.from(survey) : null;
    } on DioException catch (e) {
      throw ServerApiException(
        _extractMessage(e),
        status: e.response?.statusCode,
      );
    }
  }

  /// 提交问卷；重复提交（409）抛出 status=409 的异常。
  Future<void> submitSurvey({
    required int surveyId,
    required Map<String, dynamic> answers,
    String? token,
    String? installId,
  }) async {
    try {
      final payload = <String, dynamic>{
        'survey_id': surveyId,
        'answers': answers,
        if (installId != null && installId.isNotEmpty) 'install_id': installId,
      };
      await _dio.post<dynamic>(
        '/survey/response',
        data: payload,
        options: _authOptions(token),
      );
    } on DioException catch (e) {
      throw ServerApiException(
        _extractMessage(e),
        status: e.response?.statusCode,
      );
    }
  }

  Options _characterAuthOptions(String? token) => Options(
    headers: token != null && token.trim().isNotEmpty
        ? {'Authorization': 'Bearer ${token.trim()}'}
        : null,
    sendTimeout: const Duration(seconds: 30),
    receiveTimeout: const Duration(seconds: 30),
  );

  // ---------- 云端角色卡（v2.4，全部需登录且仅本人数据） ----------

  Future<List<Map<String, dynamic>>> listCharacters(String token) async {
    try {
      final res = await _dio.get<dynamic>(
        '/characters',
        options: _characterAuthOptions(token),
      );
      final data = _unwrapEnvelope(res.data, fallback: '获取云端角色卡失败');
      final raw = data['characters'];
      if (raw is! List) return const [];
      return [
        for (final item in raw)
          if (item is Map) Map<String, dynamic>.from(item),
      ];
    } on DioException catch (e) {
      throw ServerApiException(
        _extractMessage(e),
        status: e.response?.statusCode,
      );
    }
  }

  Future<Map<String, dynamic>> createCharacter(
    String token, {
    required String name,
    required String format,
    required Map<String, dynamic> card,
    String? avatarBase64,
  }) async {
    try {
      final res = await _dio.post<dynamic>(
        '/characters',
        data: {
          'name': name,
          'format': format,
          'card': card,
          if (avatarBase64 != null && avatarBase64.isNotEmpty)
            'avatarBase64': avatarBase64,
        },
        options: _characterAuthOptions(token),
      );
      return _unwrapEnvelope(res.data, fallback: '上传角色卡失败');
    } on DioException catch (e) {
      throw ServerApiException(
        _extractMessage(e),
        status: e.response?.statusCode,
      );
    }
  }

  Future<Map<String, dynamic>> characterDetail(String token, int id) async {
    try {
      final res = await _dio.get<dynamic>(
        '/characters/$id',
        options: _characterAuthOptions(token),
      );
      return _unwrapEnvelope(res.data, fallback: '获取云端角色卡失败');
    } on DioException catch (e) {
      throw ServerApiException(
        _extractMessage(e),
        status: e.response?.statusCode,
      );
    }
  }

  Future<Map<String, dynamic>> updateCharacter(
    String token,
    int id, {
    required int revision,
    String? name,
    String? format,
    Map<String, dynamic>? card,
    String? avatarBase64,
    bool removeAvatar = false,
  }) async {
    try {
      final payload = <String, dynamic>{'revision': revision};
      if (name != null) payload['name'] = name;
      if (format != null) payload['format'] = format;
      if (card != null) payload['card'] = card;
      if (avatarBase64 != null && avatarBase64.isNotEmpty) {
        payload['avatarBase64'] = avatarBase64;
      }
      if (removeAvatar) payload['removeAvatar'] = true;
      final res = await _dio.put<dynamic>(
        '/characters/$id',
        data: payload,
        options: _characterAuthOptions(token),
      );
      return _unwrapEnvelope(res.data, fallback: '更新云端角色卡失败');
    } on DioException catch (e) {
      throw ServerApiException(
        _extractMessage(e),
        status: e.response?.statusCode,
      );
    }
  }

  Future<void> deleteCharacter(String token, int id) async {
    try {
      final res = await _dio.delete<dynamic>(
        '/characters/$id',
        options: _characterAuthOptions(token),
      );
      _unwrapEnvelope(res.data, fallback: '删除云端角色卡失败');
    } on DioException catch (e) {
      throw ServerApiException(
        _extractMessage(e),
        status: e.response?.statusCode,
      );
    }
  }

  /// 使用心跳（静默失败，不阻塞界面）。
  Future<void> heartbeat({
    required String installId,
    required String sessionId,
    required String event,
    String? token,
    String? appVersion,
    String platform = 'android',
  }) async {
    try {
      await _dio.post<dynamic>(
        '/usage/heartbeat',
        data: {
          'install_id': installId,
          'session_id': sessionId,
          'event': event,
          if (appVersion != null && appVersion.isNotEmpty)
            'app_version': appVersion,
          'platform': platform,
        },
        options: _authOptions(token),
      );
    } catch (_) {
      // 统计失败不影响正常使用
    }
  }
}
