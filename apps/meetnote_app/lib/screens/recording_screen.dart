import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../data/meeting_repository.dart';
import '../models/meeting.dart';
import '../services/recording_service.dart';
import '../theme/meetnote_colors.dart';
import '../utils/format.dart';

class RecordingScreen extends StatefulWidget {
  const RecordingScreen({super.key, required this.repository});

  final MeetingRepository repository;

  @override
  State<RecordingScreen> createState() => _RecordingScreenState();
}

class _RecordingScreenState extends State<RecordingScreen> {
  final _recordingService = RecordingService();
  Timer? _ticker;
  Duration _elapsed = Duration.zero;
  DateTime? _runningSince;
  bool _paused = false;
  bool _starting = true;
  String? _error;

  Duration get _displayElapsed {
    final since = _runningSince;
    if (since == null || _paused) return _elapsed;
    return _elapsed + DateTime.now().difference(since);
  }

  @override
  void initState() {
    super.initState();
    SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle.light);
    _begin();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle.dark);
    unawaited(_recordingService.dispose());
    super.dispose();
  }

  Future<void> _begin() async {
    try {
      await _recordingService.start();
      _runningSince = DateTime.now();
      _startTicker();
      if (!mounted) return;
      setState(() {
        _starting = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _starting = false;
        _error = error.toString().contains('microphone_permission_denied')
            ? '需要麦克风权限才能录音'
            : '无法开始录音';
      });
    }
  }

  void _startTicker() {
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _paused) return;
      setState(() {});
    });
  }

  void _commitRunningSegment() {
    final since = _runningSince;
    if (since == null) return;
    _elapsed += DateTime.now().difference(since);
    _runningSince = null;
  }

  Future<void> _togglePause() async {
    if (_paused) {
      await _recordingService.resume();
      _runningSince = DateTime.now();
      setState(() => _paused = false);
    } else {
      _commitRunningSegment();
      await _recordingService.pause();
      setState(() => _paused = true);
    }
  }

  Future<void> _confirmEnd() async {
    final shouldEnd = await showDialog<bool>(
      context: context,
      barrierColor: const Color(0x8C080C16),
      builder: (context) {
        return Dialog(
          backgroundColor: MeetNoteColors.surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 20, 18, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '结束录音？',
                  style: GoogleFonts.outfit(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    color: MeetNoteColors.ink,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  '结束后将保存到会议列表，可随时开始分析',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: MeetNoteColors.ink3,
                    fontSize: 13.5,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.pop(context, false),
                        child: const Text('继续录'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton(
                        onPressed: () => Navigator.pop(context, true),
                        child: const Text('结束并保存'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );

    if (shouldEnd == true) {
      await _saveAndClose();
    }
  }

  Future<void> _saveAndClose() async {
    if (!_paused) {
      _commitRunningSegment();
    }
    final active = await _recordingService.stop();
    if (active == null) {
      if (mounted) Navigator.pop(context);
      return;
    }

    final startedAt = active.startedAt;
    final meeting = Meeting(
      id: active.id,
      title: defaultMeetingTitle(startedAt),
      startedAt: startedAt,
      durationMs: _elapsed.inMilliseconds,
      status: MeetingStatus.draft,
      audioPath: active.filePath,
      updatedAt: DateTime.now(),
    );
    await widget.repository.upsert(meeting);
    if (!mounted) return;
    Navigator.pop(context, meeting);
  }

  Future<void> _discardAndClose() async {
    final shouldLeave = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('退出录音？'),
        content: const Text('当前录音将丢弃，不会保存到会议列表。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('继续录'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('丢弃并退出'),
          ),
        ],
      ),
    );
    if (shouldLeave == true) {
      await _recordingService.cancel();
      if (mounted) Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: MeetNoteColors.darkBg,
      body: SafeArea(
        child: _starting
            ? const Center(
                child: CircularProgressIndicator(color: MeetNoteColors.accent),
              )
            : _error != null
                ? _ErrorBody(
                    message: _error!,
                    onBack: () => Navigator.pop(context),
                    onRetry: () {
                      setState(() {
                        _starting = true;
                        _error = null;
                      });
                      _begin();
                    },
                  )
                : Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                        child: Row(
                          children: [
                            IconButton(
                              onPressed: _discardAndClose,
                              icon: const Icon(Icons.close),
                              color: MeetNoteColors.darkInk2,
                            ),
                            Expanded(
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Container(
                                    width: 7,
                                    height: 7,
                                    decoration: BoxDecoration(
                                      color: _paused
                                          ? MeetNoteColors.darkInk3
                                          : MeetNoteColors.accent,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 7),
                                  Text(
                                    _paused ? '已暂停' : '录音中',
                                    style: TextStyle(
                                      color: _paused
                                          ? MeetNoteColors.darkInk3
                                          : MeetNoteColors.darkInk2,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 48),
                          ],
                        ),
                      ),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            _Waveform(paused: _paused),
                            const SizedBox(height: 18),
                            Text(
                              formatDuration(_displayElapsed),
                              style: GoogleFonts.outfit(
                                fontSize: 58,
                                fontWeight: FontWeight.w500,
                                letterSpacing: -1.5,
                                color: _paused
                                    ? MeetNoteColors.darkInk2
                                    : MeetNoteColors.darkInk,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                            const SizedBox(height: 12),
                            const Text(
                              '请将手机靠近发言人',
                              style: TextStyle(
                                color: MeetNoteColors.darkInk3,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                        child: Row(
                          children: [
                            Expanded(
                              child: OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: MeetNoteColors.darkInk,
                                  side: const BorderSide(
                                    color: MeetNoteColors.darkLine,
                                  ),
                                  backgroundColor: MeetNoteColors.darkSurface,
                                ),
                                onPressed: _togglePause,
                                child: Text(_paused ? '继续' : '暂停'),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: FilledButton(
                                onPressed: _confirmEnd,
                                child: const Text('结束'),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
      ),
    );
  }
}

class _Waveform extends StatelessWidget {
  const _Waveform({required this.paused});

  final bool paused;

  @override
  Widget build(BuildContext context) {
    const heights = [0.28, 0.55, 0.9, 0.45, 0.7, 1.0, 0.52, 0.82, 0.4, 0.65];
    return SizedBox(
      height: 44,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (final h in heights)
            AnimatedContainer(
              duration: const Duration(milliseconds: 240),
              margin: const EdgeInsets.symmetric(horizontal: 1.5),
              width: 3,
              height: 44 * (paused ? h * 0.35 : h),
              decoration: BoxDecoration(
                color: MeetNoteColors.accent.withValues(
                  alpha: paused ? 0.38 : 0.9,
                ),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
        ],
      ),
    );
  }
}

class _ErrorBody extends StatelessWidget {
  const _ErrorBody({
    required this.message,
    required this.onBack,
    required this.onRetry,
  });

  final String message;
  final VoidCallback onBack;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: MeetNoteColors.darkInk,
              fontSize: 16,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 24),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: MeetNoteColors.darkInk,
                    side: const BorderSide(color: MeetNoteColors.darkLine),
                  ),
                  onPressed: onBack,
                  child: const Text('返回'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  onPressed: onRetry,
                  child: const Text('重试'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
