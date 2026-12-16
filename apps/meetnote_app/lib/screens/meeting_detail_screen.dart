import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

import '../data/meeting_store.dart';
import '../models/meeting.dart';
import '../models/summary.dart';
import '../models/transcript.dart';
import '../platform/local_fs.dart';
import '../services/analysis_client.dart';
import '../services/analysis_service.dart';
import '../services/llm_client.dart';
import '../services/settings_store.dart';
import '../services/summary_service.dart';
import '../theme/meetnote_colors.dart';
import '../utils/format.dart';
import '../widgets/status_chip.dart';
import 'settings_screen.dart';

class MeetingDetailScreen extends StatefulWidget {
  const MeetingDetailScreen({
    super.key,
    required this.repository,
    required this.settingsStore,
    required this.meetingId,
  });

  final MeetingStore repository;
  final SettingsStore settingsStore;
  final String meetingId;

  @override
  State<MeetingDetailScreen> createState() => _MeetingDetailScreenState();
}

class _MeetingDetailScreenState extends State<MeetingDetailScreen> {
  final _player = AudioPlayer();
  Meeting? _meeting;
  MeetingTranscript _transcript = const MeetingTranscript(
    speakers: [],
    segments: [],
  );
  MeetingSummary? _summary;
  bool _playing = false;
  bool _analyzing = false;
  bool _summarizing = false;
  bool _editingSummary = false;
  AnalysisStage? _stage;
  String? _errorMessage;
  String? _summaryError;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<Duration>? _durationSub;
  StreamSubscription<void>? _completeSub;
  late final TextEditingController _summaryEditController;

  late final AnalysisService _analysisService = AnalysisService(
    repository: widget.repository,
    settingsStore: widget.settingsStore,
  );
  late final SummaryService _summaryService = SummaryService(
    repository: widget.repository,
    settingsStore: widget.settingsStore,
  );

  @override
  void initState() {
    super.initState();
    _summaryEditController = TextEditingController();
    _load();
    _positionSub = _player.onPositionChanged.listen((value) {
      if (mounted) setState(() => _position = value);
    });
    _durationSub = _player.onDurationChanged.listen((value) {
      if (mounted) setState(() => _duration = value);
    });
    _completeSub = _player.onPlayerComplete.listen((_) {
      if (mounted) {
        setState(() {
          _playing = false;
          _position = Duration.zero;
        });
      }
    });
  }

  @override
  void dispose() {
    _positionSub?.cancel();
    _durationSub?.cancel();
    _completeSub?.cancel();
    _summaryEditController.dispose();
    unawaited(_player.dispose());
    super.dispose();
  }

  Future<void> _load() async {
    final meeting = await widget.repository.getMeeting(widget.meetingId);
    final transcript = await widget.repository.getTranscript(widget.meetingId);
    final summary = await widget.repository.getSummary(widget.meetingId);
    if (!mounted) return;
    setState(() {
      _meeting = meeting;
      _transcript = transcript;
      _summary = summary;
      _duration = meeting?.duration ?? Duration.zero;
      if (meeting?.status == MeetingStatus.failed) {
        _errorMessage ??= '上次分析失败，可重试';
      }
      if (summary != null) {
        _summaryEditController.text = summary.markdown;
      }
    });
  }

  bool get _usesRemoteAudio =>
      widget.repository.isRemote ||
      (_meeting?.audioPath.startsWith('remote://') ?? false);

  Future<void> _ensureAudioSource() async {
    final meeting = _meeting;
    if (meeting == null) return;
    final state = _player.state;
    if (state != PlayerState.stopped && state != PlayerState.completed) {
      return;
    }
    if (_usesRemoteAudio) {
      final bytes = await widget.repository.readAudioBytes(meeting);
      await _player.setSource(BytesSource(Uint8List.fromList(bytes)));
      return;
    }
    if (!await localFileExists(meeting.audioPath)) {
      throw StateError('missing audio');
    }
    await _player.setSource(DeviceFileSource(meeting.audioPath));
  }

  Future<void> _togglePlay() async {
    final meeting = _meeting;
    if (meeting == null) return;
    if (_playing) {
      await _player.pause();
      setState(() => _playing = false);
      return;
    }

    try {
      if (_usesRemoteAudio) {
        final bytes = await widget.repository.readAudioBytes(meeting);
        await _player.play(BytesSource(Uint8List.fromList(bytes)));
      } else {
        if (!await localFileExists(meeting.audioPath)) {
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('找不到录音文件')),
          );
          return;
        }
        await _player.play(DeviceFileSource(meeting.audioPath));
      }
      setState(() => _playing = true);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('无法播放音频')),
      );
    }
  }

  Future<void> _seekTo(Duration position) async {
    try {
      await _ensureAudioSource();
      await _player.seek(position);
      setState(() => _position = position);
      if (!_playing) {
        await _player.resume();
        setState(() => _playing = true);
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('找不到录音文件')),
      );
    }
  }

  Future<void> _rename() async {
    final meeting = _meeting;
    if (meeting == null) return;
    final controller = TextEditingController(text: meeting.title);
    final next = await showDialog<String>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('编辑标题'),
          content: TextField(
            controller: controller,
            autofocus: true,
            decoration: const InputDecoration(hintText: '会议标题'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, controller.text.trim()),
              child: const Text('保存'),
            ),
          ],
        );
      },
    );
    if (next == null || next.isEmpty || next == meeting.title) return;
    final updated = meeting.copyWith(
      title: next,
      updatedAt: DateTime.now(),
      version: meeting.version + 1,
    );
    await widget.repository.upsert(updated);
    if (!mounted) return;
    setState(() => _meeting = updated);
  }

  Future<void> _renameSpeaker(Speaker speaker) async {
    final controller = TextEditingController(text: speaker.name);
    final next = await showDialog<String>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('改名说话人'),
          content: TextField(
            controller: controller,
            autofocus: true,
            decoration: InputDecoration(hintText: speaker.label),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, controller.text.trim()),
              child: const Text('保存'),
            ),
          ],
        );
      },
    );
    if (next == null || next.isEmpty || next == speaker.name) return;
    await widget.repository.renameSpeaker(speaker, next);
    await _load();
  }

  Future<void> _delete() async {
    final meeting = _meeting;
    if (meeting == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('删除会议？'),
          content: const Text('将同时删除本地录音，此操作不可恢复。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('删除'),
            ),
          ],
        );
      },
    );
    if (confirmed != true) return;
    await _player.stop();
    await widget.repository.softDelete(meeting);
    if (!mounted) return;
    Navigator.pop(context);
  }

  Future<void> _openSettings({bool focusLlm = false}) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SettingsScreen(
          settingsStore: widget.settingsStore,
          repository: widget.repository,
          initialFocusLlm: focusLlm,
        ),
      ),
    );
  }

  Future<void> _copyText(String text, {String tip = '已复制'}) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tip)));
  }

  String _fullTranscriptText() {
    final lines = <String>[];
    for (final segment in _transcript.segments) {
      final speaker = _transcript.speakerById(segment.speakerId);
      lines.add('${speaker?.name ?? '说话人'}: ${segment.text}');
    }
    return lines.join('\n');
  }

  Future<void> _startAnalysis() async {
    final meeting = _meeting;
    if (meeting == null || _analyzing) return;

    final settings = await widget.settingsStore.load();
    if (!settings.isConfigured) {
      if (!mounted) return;
      final go = await showDialog<bool>(
        context: context,
        builder: (context) {
          return AlertDialog(
            title: const Text('尚未配置分析服务'),
            content: const Text('请先填写自托管后端地址与访问令牌。'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('取消'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('前往设置'),
              ),
            ],
          );
        },
      );
      if (go == true) await _openSettings();
      return;
    }

    setState(() {
      _analyzing = true;
      _errorMessage = null;
      _stage = AnalysisStage.uploading;
      _meeting = meeting.copyWith(status: MeetingStatus.processing);
    });

    try {
      final transcript = await _analysisService.analyzeMeeting(
        meeting,
        onProgress: (progress) {
          if (!mounted) return;
          setState(() => _stage = progress.stage);
        },
      );
      if (!mounted) return;
      setState(() {
        _transcript = transcript;
        _meeting = meeting.copyWith(
          status: MeetingStatus.ready,
          updatedAt: DateTime.now(),
        );
        _stage = AnalysisStage.done;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('分析完成')),
      );
    } on AnalysisException catch (error) {
      if (!mounted) return;
      setState(() {
        _errorMessage = error.message;
        _stage = AnalysisStage.failed;
        _meeting = meeting.copyWith(status: MeetingStatus.failed);
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage = '分析过程出现未知错误';
        _stage = AnalysisStage.failed;
        _meeting = meeting.copyWith(status: MeetingStatus.failed);
      });
    } finally {
      if (mounted) setState(() => _analyzing = false);
      await _load();
    }
  }

  Future<void> _generateSummary({bool regenerate = false}) async {
    final meeting = _meeting;
    if (meeting == null || _summarizing) return;
    if (_transcript.segments.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先完成分析，再生成总结')),
      );
      return;
    }

    if (regenerate && _summary != null) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) {
          return AlertDialog(
            title: const Text('重新生成总结？'),
            content: const Text('将覆盖当前总结内容。'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('取消'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('重新生成'),
              ),
            ],
          );
        },
      );
      if (ok != true) return;
    }

    final appSettings = await widget.settingsStore.loadAll();
    if (!appSettings.isLlmConfigured) {
      if (!mounted) return;
      final go = await showDialog<bool>(
        context: context,
        builder: (context) {
          return AlertDialog(
            title: const Text('尚未配置总结模型'),
            content: const Text('请先配置云 API 或本地 LLM（默认云 API）。'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('取消'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('前往设置'),
              ),
            ],
          );
        },
      );
      if (go == true) await _openSettings(focusLlm: true);
      return;
    }

    setState(() {
      _summarizing = true;
      _summaryError = null;
      _editingSummary = false;
    });

    try {
      final summary = await _summaryService.generate(
        meetingId: meeting.id,
        meetingTitle: meeting.title,
        transcript: _transcript,
      );
      if (!mounted) return;
      setState(() {
        _summary = summary;
        _summaryEditController.text = summary.markdown;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('总结已生成')),
      );
    } on LlmException catch (error) {
      if (!mounted) return;
      setState(() => _summaryError = error.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _summaryError = '生成总结失败，请稍后重试');
    } finally {
      if (mounted) setState(() => _summarizing = false);
    }
  }

  Future<void> _saveEditedSummary() async {
    final meeting = _meeting;
    final existing = _summary;
    if (meeting == null) return;
    final markdown = _summaryEditController.text.trim();
    if (markdown.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('总结内容不能为空')),
      );
      return;
    }
    final now = DateTime.now();
    final summary = MeetingSummary(
      meetingId: meeting.id,
      overview: existing?.overview ?? '',
      topics: existing?.topics ?? const [],
      decisions: existing?.decisions ?? const [],
      actionItems: existing?.actionItems ?? const [],
      risks: existing?.risks ?? const [],
      markdown: markdown,
      model: existing?.model,
      generatedAt: existing?.generatedAt ?? now,
      updatedAt: now,
    );
    await widget.repository.saveSummary(summary);
    if (!mounted) return;
    setState(() {
      _summary = summary;
      _editingSummary = false;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('总结已保存')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final meeting = _meeting;
    if (meeting == null) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    final total = _duration.inMilliseconds == 0 ? meeting.duration : _duration;
    final progress = total.inMilliseconds == 0
        ? 0.0
        : (_position.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0);

    return Scaffold(
      appBar: AppBar(
        title: Text(meeting.title),
        actions: [
          IconButton(
            tooltip: '编辑标题',
            onPressed: _rename,
            icon: const Icon(Icons.edit_outlined),
          ),
          IconButton(
            tooltip: '删除',
            onPressed: _delete,
            icon: const Icon(Icons.delete_outline),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
        children: [
          Row(
            children: [
              StatusChip(status: meeting.status),
              const Spacer(),
              Text(
                formatMeetingWhen(meeting.startedAt),
                style: const TextStyle(color: MeetNoteColors.ink3, fontSize: 13),
              ),
            ],
          ),
          const SizedBox(height: 18),
          _PlayerCard(
            playing: _playing,
            progress: progress,
            position: _position,
            total: total,
            onToggle: _togglePlay,
            onSeek: (value) {
              final ms = (total.inMilliseconds * value).round();
              _seekTo(Duration(milliseconds: ms));
            },
          ),
          const SizedBox(height: 24),
          Row(
            children: [
              Text(
                '对话列表',
                style: GoogleFonts.outfit(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  color: MeetNoteColors.ink,
                ),
              ),
              const Spacer(),
              if (_transcript.segments.isNotEmpty)
                TextButton(
                  onPressed: () => _copyText(
                    _fullTranscriptText(),
                    tip: '已复制全文',
                  ),
                  child: const Text('复制全文'),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (_analyzing || meeting.status == MeetingStatus.processing)
            _AnalysisProgressCard(stage: _stage ?? AnalysisStage.uploading)
          else if (_errorMessage != null ||
              meeting.status == MeetingStatus.failed)
            _FailureCard(
              message: _errorMessage ?? '分析失败',
              onRetry: _startAnalysis,
              onSettings: _openSettings,
            )
          else if (_transcript.segments.isEmpty)
            const _EmptyTranscriptCard()
          else
            ..._transcript.segments.map((segment) {
              final speaker = _transcript.speakerById(segment.speakerId);
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _SegmentTile(
                  segment: segment,
                  speaker: speaker,
                  onRename:
                      speaker == null ? null : () => _renameSpeaker(speaker),
                  onSeek: () => _seekTo(
                    Duration(milliseconds: segment.startMs),
                  ),
                  onCopy: () => _copyText(segment.text, tip: '已复制该句'),
                ),
              );
            }),
          if (!_analyzing &&
              meeting.status != MeetingStatus.processing &&
              _transcript.segments.isNotEmpty) ...[
            const SizedBox(height: 4),
            OutlinedButton(
              onPressed: _startAnalysis,
              child: const Text('重新分析'),
            ),
          ],
          if (!_analyzing &&
              meeting.status != MeetingStatus.processing &&
              _transcript.segments.isEmpty &&
              meeting.status != MeetingStatus.failed) ...[
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _startAnalysis,
              child: const Text('开始分析'),
            ),
          ],
          const SizedBox(height: 28),
          Text(
            '会议总结',
            style: GoogleFonts.outfit(
              fontSize: 18,
              fontWeight: FontWeight.w600,
              color: MeetNoteColors.ink,
            ),
          ),
          const SizedBox(height: 8),
          if (_summarizing)
            const _SummaryLoadingCard()
          else if (_summaryError != null)
            _FailureCard(
              message: _summaryError!,
              onRetry: () => _generateSummary(regenerate: _summary != null),
              onSettings: () => _openSettings(focusLlm: true),
              title: '生成失败',
            )
          else if (_summary == null)
            _EmptySummaryCard(
              enabled: _transcript.segments.isNotEmpty && !_analyzing,
              onGenerate: () => _generateSummary(),
            )
          else ...[
            if (_editingSummary) ...[
              TextField(
                controller: _summaryEditController,
                maxLines: 16,
                decoration: const InputDecoration(
                  alignLabelWithHint: true,
                  labelText: '编辑 Markdown',
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () {
                        setState(() {
                          _editingSummary = false;
                          _summaryEditController.text =
                              _summary?.markdown ?? '';
                        });
                      },
                      child: const Text('取消'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      onPressed: _saveEditedSummary,
                      child: const Text('保存'),
                    ),
                  ),
                ],
              ),
            ] else ...[
              _SummaryCard(summary: _summary!),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton(
                    onPressed: () => _generateSummary(regenerate: true),
                    child: const Text('重新生成'),
                  ),
                  OutlinedButton(
                    onPressed: () {
                      setState(() {
                        _editingSummary = true;
                        _summaryEditController.text = _summary!.markdown;
                      });
                    },
                    child: const Text('编辑'),
                  ),
                  OutlinedButton(
                    onPressed: () => _copyText(
                      _summary!.markdown,
                      tip: '已复制 Markdown',
                    ),
                    child: const Text('复制 Markdown'),
                  ),
                ],
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _PlayerCard extends StatelessWidget {
  const _PlayerCard({
    required this.playing,
    required this.progress,
    required this.position,
    required this.total,
    required this.onToggle,
    required this.onSeek,
  });

  final bool playing;
  final double progress;
  final Duration position;
  final Duration total;
  final VoidCallback onToggle;
  final ValueChanged<double> onSeek;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: MeetNoteColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: MeetNoteColors.line),
      ),
      child: Row(
        children: [
          IconButton.filled(
            onPressed: onToggle,
            style: IconButton.styleFrom(
              backgroundColor: MeetNoteColors.accent,
              foregroundColor: MeetNoteColors.onAccent,
            ),
            icon: Icon(playing ? Icons.pause : Icons.play_arrow),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 3,
                    thumbShape: const RoundSliderThumbShape(
                      enabledThumbRadius: 7,
                    ),
                    overlayShape: const RoundSliderOverlayShape(
                      overlayRadius: 14,
                    ),
                  ),
                  child: Slider(
                    value: progress.clamp(0.0, 1.0),
                    onChanged: onSeek,
                  ),
                ),
                Text(
                  '${formatDuration(position)} / ${formatDuration(total)}',
                  style: GoogleFonts.outfit(
                    fontSize: 12.5,
                    color: MeetNoteColors.ink3,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AnalysisProgressCard extends StatelessWidget {
  const _AnalysisProgressCard({required this.stage});

  final AnalysisStage stage;

  @override
  Widget build(BuildContext context) {
    final stages = [
      AnalysisStage.uploading,
      AnalysisStage.transcribing,
      AnalysisStage.postprocessing,
    ];
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: MeetNoteColors.accentSoft,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: MeetNoteColors.accentLine),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '正在分析',
            style: GoogleFonts.outfit(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: MeetNoteColors.accentDeep,
            ),
          ),
          const SizedBox(height: 12),
          ...stages.map((item) {
            final active = item == stage;
            final done = stages.indexOf(item) < stages.indexOf(stage) ||
                stage == AnalysisStage.done;
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Icon(
                    done
                        ? Icons.check_circle
                        : active
                            ? Icons.radio_button_checked
                            : Icons.radio_button_unchecked,
                    size: 18,
                    color: done || active
                        ? MeetNoteColors.accent
                        : MeetNoteColors.ink3,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    item.label,
                    style: TextStyle(
                      color: active
                          ? MeetNoteColors.accentDeep
                          : MeetNoteColors.ink2,
                      fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }
}

class _FailureCard extends StatelessWidget {
  const _FailureCard({
    required this.message,
    required this.onRetry,
    required this.onSettings,
    this.title = '分析失败',
  });

  final String message;
  final VoidCallback onRetry;
  final VoidCallback onSettings;
  final String title;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFFFECEC),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFFFC9C9)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              color: MeetNoteColors.danger,
              fontWeight: FontWeight.w600,
              fontSize: 15,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            message,
            style: const TextStyle(
              color: MeetNoteColors.ink2,
              height: 1.45,
              fontSize: 13.5,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              FilledButton(onPressed: onRetry, child: const Text('重试')),
              const SizedBox(width: 10),
              TextButton(onPressed: onSettings, child: const Text('前往设置')),
            ],
          ),
        ],
      ),
    );
  }
}

class _EmptyTranscriptCard extends StatelessWidget {
  const _EmptyTranscriptCard();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: MeetNoteColors.surface2,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: MeetNoteColors.line),
      ),
      child: const Text(
        '还没有对话列表。开始分析后，会上传录音到自托管后端并返回按说话人整理的内容。',
        style: TextStyle(
          color: MeetNoteColors.ink3,
          height: 1.5,
          fontSize: 14,
        ),
      ),
    );
  }
}

class _EmptySummaryCard extends StatelessWidget {
  const _EmptySummaryCard({
    required this.enabled,
    required this.onGenerate,
  });

  final bool enabled;
  final VoidCallback onGenerate;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: MeetNoteColors.surface2,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: MeetNoteColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            enabled
                ? '根据对话列表生成议题、决议与待办。'
                : '完成分析并得到对话列表后，即可生成会议总结。',
            style: const TextStyle(
              color: MeetNoteColors.ink3,
              height: 1.5,
              fontSize: 14,
            ),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: enabled ? onGenerate : null,
            child: const Text('生成总结'),
          ),
        ],
      ),
    );
  }
}

class _SummaryLoadingCard extends StatelessWidget {
  const _SummaryLoadingCard();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: MeetNoteColors.accentSoft,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: MeetNoteColors.accentLine),
      ),
      child: const Row(
        children: [
          SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          SizedBox(width: 12),
          Text(
            '正在生成总结…',
            style: TextStyle(
              color: MeetNoteColors.accentDeep,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.summary});

  final MeetingSummary summary;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: MeetNoteColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: MeetNoteColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (summary.model != null && summary.model!.isNotEmpty)
            Text(
              '模型 · ${summary.model}',
              style: const TextStyle(
                color: MeetNoteColors.ink3,
                fontSize: 12,
              ),
            ),
          if (summary.model != null && summary.model!.isNotEmpty)
            const SizedBox(height: 8),
          SelectableText(
            summary.markdown,
            style: const TextStyle(
              color: MeetNoteColors.ink2,
              height: 1.55,
              fontSize: 14,
            ),
          ),
        ],
      ),
    );
  }
}

class _SegmentTile extends StatelessWidget {
  const _SegmentTile({
    required this.segment,
    required this.speaker,
    this.onRename,
    this.onSeek,
    this.onCopy,
  });

  final Segment segment;
  final Speaker? speaker;
  final VoidCallback? onRename;
  final VoidCallback? onSeek;
  final VoidCallback? onCopy;

  Color get _dotColor {
    final raw = speaker?.color;
    if (raw == null || raw.isEmpty) return MeetNoteColors.accent;
    final hex = raw.replaceFirst('#', '');
    if (hex.length != 6) return MeetNoteColors.accent;
    return Color(int.parse('FF$hex', radix: 16));
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: MeetNoteColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: MeetNoteColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: _dotColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  speaker?.name ?? '说话人',
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    color: MeetNoteColors.ink,
                  ),
                ),
              ),
              InkWell(
                onTap: onSeek,
                borderRadius: BorderRadius.circular(6),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 4,
                  ),
                  child: Text(
                    formatDuration(Duration(milliseconds: segment.startMs)),
                    style: GoogleFonts.outfit(
                      fontSize: 12,
                      color: MeetNoteColors.accentDeep,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
              if (onCopy != null)
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: onCopy,
                  icon: const Icon(Icons.copy_outlined, size: 18),
                  color: MeetNoteColors.ink3,
                  tooltip: '复制',
                ),
              if (onRename != null)
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: onRename,
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  color: MeetNoteColors.ink3,
                  tooltip: '改名',
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            segment.text,
            style: const TextStyle(
              color: MeetNoteColors.ink2,
              height: 1.45,
              fontSize: 14,
            ),
          ),
        ],
      ),
    );
  }
}
