import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/llm_config.dart';

class LlmException implements Exception {
  LlmException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class LlmClient {
  LlmClient({
    required this.config,
    http.Client? httpClient,
  }) : _http = httpClient ?? http.Client();

  final LlmProviderConfig config;
  final http.Client _http;

  Uri _endpoint(String path) {
    final base = config.baseUri;
    if (base == null) {
      throw LlmException('模型服务地址无效');
    }
    final normalized = path.startsWith('/') ? path : '/$path';
    final basePath = base.path.endsWith('/')
        ? base.path.substring(0, base.path.length - 1)
        : base.path;
    // Accept both http://host/v1 and http://host
    final joined = basePath.isEmpty || basePath == '/'
        ? normalized
        : '$basePath$normalized';
    return base.replace(path: joined);
  }

  Map<String, String> get _headers {
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };
    final key = config.apiKey.trim();
    if (key.isNotEmpty) {
      headers['Authorization'] = 'Bearer $key';
    }
    return headers;
  }

  Future<void> testConnection() async {
    final model = config.model.trim();
    if (model.isEmpty) {
      throw LlmException('请填写模型名');
    }

    // Prefer models list; fall back to a tiny chat completion.
    try {
      final response = await _http
          .get(_endpoint('/models'), headers: _headers)
          .timeout(const Duration(seconds: 12));
      if (response.statusCode >= 200 && response.statusCode < 300) {
        return;
      }
      if (response.statusCode == 401 || response.statusCode == 403) {
        throw LlmException('API Key 无效或无权限', statusCode: response.statusCode);
      }
    } on LlmException {
      rethrow;
    } catch (_) {
      // Fall through to chat probe.
    }

    await chat(
      messages: const [
        {'role': 'user', 'content': 'ping'},
      ],
      maxTokens: 8,
      temperature: 0,
    );
  }

  Future<String> chat({
    required List<Map<String, String>> messages,
    int maxTokens = 2048,
    double temperature = 0.2,
  }) async {
    final model = config.model.trim();
    if (model.isEmpty) {
      throw LlmException('请填写模型名');
    }

    final body = <String, dynamic>{
      'model': model,
      'messages': messages,
      'temperature': temperature,
      'max_tokens': maxTokens,
    };

    final response = await _http
        .post(
          _endpoint('/chat/completions'),
          headers: _headers,
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 120));

    Map<String, dynamic>? decoded;
    if (response.body.isNotEmpty) {
      try {
        final raw = jsonDecode(response.body);
        if (raw is Map<String, dynamic>) decoded = raw;
      } on FormatException {
        decoded = null;
      }
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      final err = decoded?['error'];
      String detail = '请求失败（HTTP ${response.statusCode}）';
      if (err is Map && err['message'] != null) {
        detail = err['message'].toString();
      } else if (decoded?['detail'] != null) {
        detail = decoded!['detail'].toString();
      }
      if (response.statusCode == 401 || response.statusCode == 403) {
        throw LlmException('API Key 无效或无权限：$detail', statusCode: response.statusCode);
      }
      throw LlmException(detail, statusCode: response.statusCode);
    }

    final choices = decoded?['choices'];
    if (choices is! List || choices.isEmpty) {
      throw LlmException('模型未返回内容');
    }
    final message = choices.first['message'];
    final content = message is Map ? message['content']?.toString() : null;
    if (content == null || content.trim().isEmpty) {
      throw LlmException('模型返回内容为空');
    }
    return content.trim();
  }

  void close() => _http.close();
}
