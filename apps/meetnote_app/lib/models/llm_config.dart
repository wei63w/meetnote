enum LlmMode {
  cloud,
  local;

  String get label => switch (this) {
        LlmMode.cloud => '云 API（BYOK）',
        LlmMode.local => '本地 LLM',
      };

  static LlmMode fromStorage(String? value) {
    return LlmMode.values.firstWhere(
      (item) => item.name == value,
      orElse: () => LlmMode.cloud,
    );
  }
}

class LlmProviderConfig {
  const LlmProviderConfig({
    this.baseUrl = '',
    this.apiKey = '',
    this.model = '',
  });

  final String baseUrl;
  final String apiKey;
  final String model;

  bool get isCloudReady =>
      baseUrl.trim().isNotEmpty &&
      apiKey.trim().isNotEmpty &&
      model.trim().isNotEmpty;

  bool get isLocalReady =>
      baseUrl.trim().isNotEmpty && model.trim().isNotEmpty;

  bool isReady(LlmMode mode) =>
      mode == LlmMode.cloud ? isCloudReady : isLocalReady;

  Uri? get baseUri {
    final raw = baseUrl.trim();
    if (raw.isEmpty) return null;
    final withScheme = raw.contains('://') ? raw : 'http://$raw';
    return Uri.tryParse(withScheme);
  }

  LlmProviderConfig copyWith({
    String? baseUrl,
    String? apiKey,
    String? model,
  }) {
    return LlmProviderConfig(
      baseUrl: baseUrl ?? this.baseUrl,
      apiKey: apiKey ?? this.apiKey,
      model: model ?? this.model,
    );
  }
}
