import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

import '../models/llm_config.dart';
import '../data/meeting_store.dart';
import '../services/analysis_client.dart';
import '../services/llm_client.dart';
import '../services/llm_proxy_client.dart';
import '../services/settings_store.dart';
import '../services/sync_bridge.dart';
import '../theme/meetnote_colors.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.settingsStore,
    this.repository,
    this.initialFocusLlm = false,
  });

  final SettingsStore settingsStore;
  final MeetingStore? repository;
  final bool initialFocusLlm;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _analysisUrlController = TextEditingController();
  final _analysisTokenController = TextEditingController();
  final _cloudUrlController = TextEditingController();
  final _cloudKeyController = TextEditingController();
  final _cloudModelController = TextEditingController();
  final _localUrlController = TextEditingController();
  final _localKeyController = TextEditingController();
  final _localModelController = TextEditingController();

  LlmMode _llmMode = LlmMode.cloud;
  String _transcriptionLanguage = 'zh';
  bool _syncEnabled = false;
  bool _loading = true;
  bool _syncing = false;
  String? _syncMessage;
  bool _savingAnalysis = false;
  bool _savingLlm = false;
  bool _testingAnalysis = false;
  bool _testingLlm = false;
  bool _obscureAnalysisToken = true;
  bool _obscureCloudKey = true;
  bool _obscureLocalKey = true;
  String? _analysisTestMessage;
  bool _analysisTestOk = false;
  String? _llmTestMessage;
  bool _llmTestOk = false;

  final _scrollController = ScrollController();
  final _llmSectionKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _analysisUrlController.dispose();
    _analysisTokenController.dispose();
    _cloudUrlController.dispose();
    _cloudKeyController.dispose();
    _cloudModelController.dispose();
    _localUrlController.dispose();
    _localKeyController.dispose();
    _localModelController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final settings = await widget.settingsStore.loadAll();
    if (!mounted) return;
    setState(() {
      _analysisUrlController.text = settings.analysis.baseUrl;
      _analysisTokenController.text = settings.analysis.accessToken;
      _llmMode = settings.llmMode;
      _transcriptionLanguage = settings.transcriptionLanguage;
      _syncEnabled = settings.syncEnabled;
      _cloudUrlController.text = settings.cloud.baseUrl;
      _cloudKeyController.text = settings.cloud.apiKey;
      _cloudModelController.text = settings.cloud.model;
      _localUrlController.text = settings.local.baseUrl;
      _localKeyController.text = settings.local.apiKey;
      _localModelController.text = settings.local.model;
      _loading = false;
    });
    if (widget.initialFocusLlm) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final ctx = _llmSectionKey.currentContext;
        if (ctx != null) {
          Scrollable.ensureVisible(
            ctx,
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOut,
          );
        }
      });
    }
  }

  LlmProviderConfig get _cloudDraft => LlmProviderConfig(
        baseUrl: _cloudUrlController.text,
        apiKey: _cloudKeyController.text,
        model: _cloudModelController.text,
      );

  LlmProviderConfig get _localDraft => LlmProviderConfig(
        baseUrl: _localUrlController.text,
        apiKey: _localKeyController.text,
        model: _localModelController.text,
      );

  bool get _currentLlmReady =>
      _llmMode == LlmMode.cloud ? _cloudDraft.isCloudReady : _localDraft.isLocalReady;

  Future<void> _saveAnalysis() async {
    setState(() => _savingAnalysis = true);
    await widget.settingsStore.saveAnalysis(
      baseUrl: _analysisUrlController.text,
      accessToken: _analysisTokenController.text,
    );
    if (!mounted) return;
    setState(() => _savingAnalysis = false);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已保存分析服务配置')),
    );
  }

  Future<void> _saveLlm() async {
    if (!_currentLlmReady) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _llmMode == LlmMode.cloud
                ? '云 API 需填写 Base URL、API Key、模型名'
                : '本地 LLM 需填写 Base URL、模型名',
          ),
        ),
      );
      return;
    }
    setState(() => _savingLlm = true);
    await widget.settingsStore.saveLlm(
      mode: _llmMode,
      cloud: _cloudDraft,
      local: _localDraft,
    );
    if (!mounted) return;
    setState(() => _savingLlm = false);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已保存总结模型配置')),
    );
  }

  Future<void> _testAnalysis() async {
    setState(() {
      _testingAnalysis = true;
      _analysisTestMessage = null;
    });
    final client = AnalysisClient(
      settings: AnalysisSettings(
        baseUrl: _analysisUrlController.text,
        accessToken: _analysisTokenController.text,
      ),
    );
    try {
      final health = await client.health();
      if (!mounted) return;
      setState(() {
        _analysisTestOk = true;
        _analysisTestMessage =
            '连接成功 · ${health['asr_engine'] ?? 'unknown'} · v${health['version'] ?? '?'}';
      });
    } on AnalysisException catch (error) {
      if (!mounted) return;
      setState(() {
        _analysisTestOk = false;
        _analysisTestMessage = error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _analysisTestOk = false;
        _analysisTestMessage = '无法连接分析服务，请检查地址与网络';
      });
    } finally {
      client.close();
      if (mounted) setState(() => _testingAnalysis = false);
    }
  }

  Future<void> _runSync() async {
    final repository = widget.repository;
    if (repository == null || kIsWeb || repository.isRemote) return;
    setState(() {
      _syncing = true;
      _syncMessage = null;
    });
    try {
      final message = await runMeetingSync(
        repository: repository,
        settingsStore: widget.settingsStore,
      );
      if (!mounted) return;
      setState(() => _syncMessage = message);
    } on AnalysisException catch (error) {
      if (!mounted) return;
      setState(() => _syncMessage = '同步失败：${error.message}');
    } catch (_) {
      if (!mounted) return;
      setState(() => _syncMessage = '同步失败，请检查网络与后端');
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  Future<void> _testLlm() async {
    if (!_currentLlmReady) {
      setState(() {
        _llmTestOk = false;
        _llmTestMessage = _llmMode == LlmMode.cloud
            ? '请先填齐 Base URL、API Key、模型名'
            : '请先填齐 Base URL、模型名';
      });
      return;
    }
    setState(() {
      _testingLlm = true;
      _llmTestMessage = null;
    });
    final config = _llmMode == LlmMode.cloud ? _cloudDraft : _localDraft;
    try {
      if (kIsWeb) {
        final analysis = AnalysisSettings(
          baseUrl: _analysisUrlController.text.trim(),
          accessToken: _analysisTokenController.text.trim(),
        );
        if (!analysis.isConfigured) {
          setState(() {
            _llmTestOk = false;
            _llmTestMessage = '网页端测试需先填写分析服务地址与令牌';
          });
          return;
        }
        final proxy = LlmProxyClient(analysis: analysis, config: config);
        try {
          await proxy.testConnection();
        } finally {
          proxy.close();
        }
      } else {
        final client = LlmClient(config: config);
        try {
          await client.testConnection();
        } finally {
          client.close();
        }
      }
      if (!mounted) return;
      setState(() {
        _llmTestOk = true;
        _llmTestMessage = '连接成功 · ${config.model.trim()}';
      });
    } on LlmException catch (error) {
      if (!mounted) return;
      setState(() {
        _llmTestOk = false;
        _llmTestMessage = error.message;
      });
    } on AnalysisException catch (error) {
      if (!mounted) return;
      setState(() {
        _llmTestOk = false;
        _llmTestMessage = error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _llmTestOk = false;
        _llmTestMessage = '无法连接模型服务，请检查地址、Key 与网络';
      });
    } finally {
      if (mounted) setState(() => _testingLlm = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              controller: _scrollController,
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 36),
              children: [
                _sectionTitle('分析服务'),
                const SizedBox(height: 8),
                const Text(
                  '自托管 MeetNote 后端。音频只会发到你自己的服务，不会经过开发者服务器。',
                  style: TextStyle(
                    color: MeetNoteColors.ink3,
                    height: 1.45,
                    fontSize: 13.5,
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _analysisUrlController,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  decoration: const InputDecoration(
                    labelText: '服务地址',
                    hintText: 'http://127.0.0.1:8000',
                    helperText: 'iOS 模拟器用 127.0.0.1；Android 模拟器用 10.0.2.2',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _analysisTokenController,
                  obscureText: _obscureAnalysisToken,
                  autocorrect: false,
                  decoration: InputDecoration(
                    labelText: '访问令牌',
                    suffixIcon: IconButton(
                      onPressed: () {
                        setState(
                          () => _obscureAnalysisToken = !_obscureAnalysisToken,
                        );
                      },
                      icon: Icon(
                        _obscureAnalysisToken
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                _actionRow(
                  testing: _testingAnalysis,
                  saving: _savingAnalysis,
                  onTest: _testAnalysis,
                  onSave: _saveAnalysis,
                ),
                if (_analysisTestMessage != null)
                  _statusText(_analysisTestMessage!, ok: _analysisTestOk),
                const SizedBox(height: 20),
                const Text(
                  '转写语言',
                  style: TextStyle(
                    color: MeetNoteColors.ink2,
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: _transcriptionLanguage,
                  decoration: const InputDecoration(
                    labelText: '开始分析时传给后端',
                  ),
                  items: const [
                    DropdownMenuItem(value: 'zh', child: Text('中文（推荐）')),
                    DropdownMenuItem(value: 'en', child: Text('English')),
                    DropdownMenuItem(value: 'auto', child: Text('自动检测')),
                  ],
                  onChanged: (value) async {
                    if (value == null) return;
                    setState(() => _transcriptionLanguage = value);
                    await widget.settingsStore.saveTranscriptionLanguage(value);
                  },
                ),
                const SizedBox(height: 28),
                Container(key: _llmSectionKey, child: _sectionTitle('总结模型')),
                const SizedBox(height: 8),
                const Text(
                  '会议总结由客户端直连你配置的模型服务。使用云 API 时，转写文本会发送到你填写的服务商。',
                  style: TextStyle(
                    color: MeetNoteColors.ink3,
                    height: 1.45,
                    fontSize: 13.5,
                  ),
                ),
                const SizedBox(height: 14),
                SegmentedButton<LlmMode>(
                  segments: const [
                    ButtonSegment(
                      value: LlmMode.cloud,
                      label: Text('云 API'),
                      icon: Icon(Icons.cloud_outlined, size: 18),
                    ),
                    ButtonSegment(
                      value: LlmMode.local,
                      label: Text('本地 LLM'),
                      icon: Icon(Icons.computer_outlined, size: 18),
                    ),
                  ],
                  selected: {_llmMode},
                  onSelectionChanged: (value) {
                    setState(() {
                      _llmMode = value.first;
                      _llmTestMessage = null;
                    });
                  },
                ),
                const SizedBox(height: 16),
                if (_llmMode == LlmMode.cloud) ...[
                  TextField(
                    controller: _cloudUrlController,
                    keyboardType: TextInputType.url,
                    autocorrect: false,
                    decoration: const InputDecoration(
                      labelText: 'Base URL（必填）',
                      hintText: 'https://api.openai.com/v1',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _cloudKeyController,
                    obscureText: _obscureCloudKey,
                    autocorrect: false,
                    decoration: InputDecoration(
                      labelText: 'API Key（必填）',
                      suffixIcon: IconButton(
                        onPressed: () {
                          setState(() => _obscureCloudKey = !_obscureCloudKey);
                        },
                        icon: Icon(
                          _obscureCloudKey
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _cloudModelController,
                    autocorrect: false,
                    decoration: const InputDecoration(
                      labelText: '模型名（必填）',
                      hintText: 'gpt-4o-mini / deepseek-chat',
                    ),
                  ),
                ] else ...[
                  TextField(
                    controller: _localUrlController,
                    keyboardType: TextInputType.url,
                    autocorrect: false,
                    decoration: const InputDecoration(
                      labelText: 'Base URL（必填）',
                      hintText: 'http://127.0.0.1:11434/v1',
                      helperText: '需与手机在同一可达网络',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _localModelController,
                    autocorrect: false,
                    decoration: const InputDecoration(
                      labelText: '模型名（必填）',
                      hintText: 'qwen2.5:7b',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _localKeyController,
                    obscureText: _obscureLocalKey,
                    autocorrect: false,
                    decoration: InputDecoration(
                      labelText: 'API Key（可选）',
                      suffixIcon: IconButton(
                        onPressed: () {
                          setState(() => _obscureLocalKey = !_obscureLocalKey);
                        },
                        icon: Icon(
                          _obscureLocalKey
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                        ),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                _actionRow(
                  testing: _testingLlm,
                  saving: _savingLlm,
                  onTest: _testLlm,
                  onSave: _saveLlm,
                  testEnabled: true,
                ),
                if (_llmTestMessage != null)
                  _statusText(_llmTestMessage!, ok: _llmTestOk),
                if (!kIsWeb && !(widget.repository?.isRemote ?? false)) ...[
                  const SizedBox(height: 28),
                  _sectionTitle('多端同步'),
                  const SizedBox(height: 8),
                  const Text(
                    '默认关闭。开启后，整场会议（含对话与总结）会同步到你的自托管后端，便于网页端查看。冲突时保留版本较新的一侧并提示冲突数量。',
                    style: TextStyle(
                      color: MeetNoteColors.ink3,
                      height: 1.45,
                      fontSize: 13.5,
                    ),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('同步到我的服务器'),
                    value: _syncEnabled,
                    onChanged: (value) async {
                      setState(() => _syncEnabled = value);
                      await widget.settingsStore.saveSyncEnabled(value);
                    },
                  ),
                  if (_syncEnabled && widget.repository != null) ...[
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton(
                        onPressed: _syncing ? null : _runSync,
                        child: Text(_syncing ? '同步中…' : '立即同步'),
                      ),
                    ),
                    if (_syncMessage != null)
                      _statusText(
                        _syncMessage!,
                        ok: !_syncMessage!.contains('失败'),
                      ),
                  ],
                ],
                const SizedBox(height: 28),
                _sectionTitle('隐私与限制'),
                const SizedBox(height: 8),
                Text(
                  kIsWeb || (widget.repository?.isRemote ?? false)
                      ? '网页端会议数据保存在你的自托管后端。总结请求经该后端转发到你配置的云 API 或本地 LLM；密钥保存在当前浏览器。本应用不提供官方云托管。'
                      : '音频与转写默认保存在本机。分析时音频发往你配置的自托管后端；生成总结时文本发往你选择的云 API 或本地 LLM。本应用不提供官方云托管，开发者不中转你的数据。',
                  style: const TextStyle(
                    color: MeetNoteColors.ink3,
                    height: 1.5,
                    fontSize: 13.5,
                  ),
                ),
                if (!kIsWeb) ...[
                  const SizedBox(height: 10),
                  const Text(
                    '录音说明：已申请后台音频能力，熄屏或切到其他 App 时通常可短时续录，但受系统限制，长时间后台不保证完整。重要会议请尽量保持 App 在前台。',
                    style: TextStyle(
                      color: MeetNoteColors.ink3,
                      height: 1.5,
                      fontSize: 13.5,
                    ),
                  ),
                ],
              ],
            ),
    );
  }

  Widget _sectionTitle(String text) {
    return Text(
      text,
      style: GoogleFonts.outfit(
        fontSize: 18,
        fontWeight: FontWeight.w600,
        color: MeetNoteColors.ink,
      ),
    );
  }

  Widget _actionRow({
    required bool testing,
    required bool saving,
    required VoidCallback onTest,
    required VoidCallback onSave,
    bool testEnabled = true,
  }) {
    return Row(
      children: [
        Expanded(
          child: OutlinedButton(
            onPressed: testing || !testEnabled ? null : onTest,
            child: Text(testing ? '测试中…' : '测试连接'),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: FilledButton(
            onPressed: saving ? null : onSave,
            child: Text(saving ? '保存中…' : '保存'),
          ),
        ),
      ],
    );
  }

  Widget _statusText(String message, {required bool ok}) {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Text(
        message,
        style: TextStyle(
          color: ok ? MeetNoteColors.accentDeep : MeetNoteColors.danger,
          height: 1.4,
          fontSize: 13.5,
        ),
      ),
    );
  }
}
