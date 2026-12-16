import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/llm_config.dart';

class AnalysisSettings {
  const AnalysisSettings({
    required this.baseUrl,
    required this.accessToken,
  });

  final String baseUrl;
  final String accessToken;

  bool get isConfigured =>
      baseUrl.trim().isNotEmpty && accessToken.trim().isNotEmpty;

  Uri? get baseUri {
    final raw = baseUrl.trim();
    if (raw.isEmpty) return null;
    final withScheme = raw.contains('://') ? raw : 'http://$raw';
    return Uri.tryParse(withScheme);
  }
}

class AppSettings {
  const AppSettings({
    required this.analysis,
    required this.llmMode,
    required this.cloud,
    required this.local,
    this.transcriptionLanguage = 'zh',
    this.syncEnabled = false,
    this.lastSyncAt,
  });

  final AnalysisSettings analysis;
  final LlmMode llmMode;
  final LlmProviderConfig cloud;
  final LlmProviderConfig local;
  /// ISO-ish code passed to Job API: zh | en | auto
  final String transcriptionLanguage;
  final bool syncEnabled;
  final DateTime? lastSyncAt;

  LlmProviderConfig get activeLlm =>
      llmMode == LlmMode.cloud ? cloud : local;

  bool get isLlmConfigured => activeLlm.isReady(llmMode);
}

class SettingsStore {
  SettingsStore({
    SharedPreferences? prefs,
    FlutterSecureStorage? secureStorage,
  }) : _secure = secureStorage ?? const FlutterSecureStorage() {
    _prefs = prefs;
  }

  static const _analysisBaseUrlKey = 'analysis_base_url';
  static const _analysisTokenKey = 'analysis_access_token';
  static const _llmModeKey = 'llm_mode';
  static const _cloudBaseUrlKey = 'llm_cloud_base_url';
  static const _cloudModelKey = 'llm_cloud_model';
  static const _cloudApiKeyKey = 'llm_cloud_api_key';
  static const _localBaseUrlKey = 'llm_local_base_url';
  static const _localModelKey = 'llm_local_model';
  static const _localApiKeyKey = 'llm_local_api_key';
  static const _transcriptionLanguageKey = 'transcription_language';
  static const _syncEnabledKey = 'sync_enabled';
  static const _lastSyncAtKey = 'last_sync_at';

  static const defaultAnalysisBaseUrl = 'http://127.0.0.1:8000';
  static const defaultCloudBaseUrl = 'https://api.openai.com/v1';
  static const defaultLocalBaseUrl = 'http://127.0.0.1:11434/v1';
  static const defaultTranscriptionLanguage = 'zh';

  SharedPreferences? _prefs;
  final FlutterSecureStorage _secure;

  Future<SharedPreferences> _preferences() async {
    return _prefs ??= await SharedPreferences.getInstance();
  }

  Future<AnalysisSettings> loadAnalysis() async {
    final prefs = await _preferences();
    final baseUrl =
        prefs.getString(_analysisBaseUrlKey) ?? defaultAnalysisBaseUrl;
    final token = await _secure.read(key: _analysisTokenKey) ?? '';
    return AnalysisSettings(baseUrl: baseUrl, accessToken: token);
  }

  /// Backward-compatible alias used by analysis services.
  Future<AnalysisSettings> load() => loadAnalysis();

  Future<AppSettings> loadAll() async {
    final prefs = await _preferences();
    final analysis = await loadAnalysis();
    final mode = LlmMode.fromStorage(prefs.getString(_llmModeKey));
    final cloud = LlmProviderConfig(
      baseUrl: prefs.getString(_cloudBaseUrlKey) ?? defaultCloudBaseUrl,
      model: prefs.getString(_cloudModelKey) ?? '',
      apiKey: await _secure.read(key: _cloudApiKeyKey) ?? '',
    );
    final local = LlmProviderConfig(
      baseUrl: prefs.getString(_localBaseUrlKey) ?? defaultLocalBaseUrl,
      model: prefs.getString(_localModelKey) ?? '',
      apiKey: await _secure.read(key: _localApiKeyKey) ?? '',
    );
    final language = prefs.getString(_transcriptionLanguageKey) ??
        defaultTranscriptionLanguage;
    final syncEnabled = prefs.getBool(_syncEnabledKey) ?? false;
    final lastSyncRaw = prefs.getString(_lastSyncAtKey);
    return AppSettings(
      analysis: analysis,
      llmMode: mode,
      cloud: cloud,
      local: local,
      transcriptionLanguage: language,
      syncEnabled: syncEnabled,
      lastSyncAt: lastSyncRaw == null ? null : DateTime.tryParse(lastSyncRaw),
    );
  }

  Future<void> saveAnalysis({
    required String baseUrl,
    required String accessToken,
  }) async {
    final prefs = await _preferences();
    await prefs.setString(_analysisBaseUrlKey, baseUrl.trim());
    await _secure.write(key: _analysisTokenKey, value: accessToken.trim());
  }

  /// Backward-compatible alias.
  Future<void> save({
    required String baseUrl,
    required String accessToken,
  }) =>
      saveAnalysis(baseUrl: baseUrl, accessToken: accessToken);

  Future<void> saveLlm({
    required LlmMode mode,
    required LlmProviderConfig cloud,
    required LlmProviderConfig local,
  }) async {
    final prefs = await _preferences();
    await prefs.setString(_llmModeKey, mode.name);
    await prefs.setString(_cloudBaseUrlKey, cloud.baseUrl.trim());
    await prefs.setString(_cloudModelKey, cloud.model.trim());
    await prefs.setString(_localBaseUrlKey, local.baseUrl.trim());
    await prefs.setString(_localModelKey, local.model.trim());
    await _secure.write(key: _cloudApiKeyKey, value: cloud.apiKey.trim());
    await _secure.write(key: _localApiKeyKey, value: local.apiKey.trim());
  }

  Future<void> saveTranscriptionLanguage(String language) async {
    final prefs = await _preferences();
    await prefs.setString(_transcriptionLanguageKey, language.trim());
  }

  Future<void> saveSyncEnabled(bool enabled) async {
    final prefs = await _preferences();
    await prefs.setBool(_syncEnabledKey, enabled);
  }

  Future<void> saveLastSyncAt(DateTime value) async {
    final prefs = await _preferences();
    await prefs.setString(_lastSyncAtKey, value.toUtc().toIso8601String());
  }
}
