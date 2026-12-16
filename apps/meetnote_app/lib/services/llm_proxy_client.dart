import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/llm_config.dart';
import 'analysis_client.dart';
import 'llm_client.dart';
import 'settings_store.dart';

/// Forwards chat completions through the self-hosted backend (web CORS / HTTPS).
class LlmProxyClient {
  LlmProxyClient({
    required this.analysis,
    required this.config,
    http.Client? httpClient,
  }) : _http = httpClient ?? http.Client();

  final AnalysisSettings analysis;
  final LlmProviderConfig config;
  final http.Client _http;

  Uri _uri(String path) {
    final base = analysis.baseUri;
    if (base == null) {
      throw LlmException('分析服务地址无效');
    }
    final basePath = base.path.endsWith('/')
        ? base.path.substring(0, base.path.length - 1)
        : base.path;
    final normalized = path.startsWith('/') ? path : '/$path';
    final joined =
        (basePath.isEmpty || basePath == '/') ? normalized : '$basePath$normalized';
    return base.replace(path: joined);
  }

  Map<String, String> get _headers => {
        'Authorization': 'Bearer ${analysis.accessToken}',
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      };

  Future<String> chat({
    required List<Map<String, dynamic>> messages,
    double temperature = 0.2,
    int maxTokens = 2048,
  }) async {
    final response = await _http
        .post(
          _uri('/v1/llm/chat'),
          headers: _headers,
          body: jsonEncode({
            'base_url': config.baseUrl,
            'api_key': config.apiKey.isEmpty ? null : config.apiKey,
            'model': config.model,
            'messages': messages,
            'temperature': temperature,
            'max_tokens': maxTokens,
          }),
        )
        .timeout(const Duration(seconds: 120));

    if (response.statusCode == 401) {
      throw LlmException('访问令牌无效', statusCode: 401);
    }
    if (response.statusCode >= 400) {
      throw LlmException(
        'LLM 转发失败（HTTP ${response.statusCode}）',
        statusCode: response.statusCode,
      );
    }

    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw LlmException('模型返回格式异常');
    }
    final choices = decoded['choices'];
    if (choices is! List || choices.isEmpty) {
      throw LlmException('模型未返回内容');
    }
    final message = (choices.first as Map<String, dynamic>)['message'];
    final content = message is Map ? message['content']?.toString() : null;
    if (content == null || content.trim().isEmpty) {
      throw LlmException('模型返回为空');
    }
    return content;
  }

  Future<void> testConnection() async {
    final response = await _http
        .post(
          _uri('/v1/llm/test'),
          headers: _headers,
          body: jsonEncode({
            'base_url': config.baseUrl,
            'api_key': config.apiKey.isEmpty ? null : config.apiKey,
            'model': config.model,
          }),
        )
        .timeout(const Duration(seconds: 20));
    if (response.statusCode >= 400) {
      throw AnalysisException(
        'LLM 测试失败（HTTP ${response.statusCode}）',
        statusCode: response.statusCode,
      );
    }
  }

  void close() => _http.close();
}
