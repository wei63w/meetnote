import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:google_fonts/google_fonts.dart';

import '../data/meeting_repository.dart';
import '../models/meeting.dart';
import '../theme/meetnote_colors.dart';
import '../utils/format.dart';
import '../widgets/status_chip.dart';

class MeetingDetailScreen extends StatefulWidget {
  const MeetingDetailScreen({
    super.key,
    required this.repository,
    required this.meetingId,
  });

  final MeetingRepository repository;
  final String meetingId;

  @override
  State<MeetingDetailScreen> createState() => _MeetingDetailScreenState();
}

class _MeetingDetailScreenState extends State<MeetingDetailScreen> {
  final _player = AudioPlayer();
  Meeting? _meeting;
  bool _playing = false;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<Duration>? _durationSub;
  StreamSubscription<void>? _completeSub;

  @override
  void initState() {
    super.initState();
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
    unawaited(_player.dispose());
    super.dispose();
  }

  Future<void> _load() async {
    final meeting = await widget.repository.getMeeting(widget.meetingId);
    if (!mounted) return;
    setState(() {
      _meeting = meeting;
      _duration = meeting?.duration ?? Duration.zero;
    });
  }

  Future<void> _togglePlay() async {
    final meeting = _meeting;
    if (meeting == null) return;
    if (_playing) {
      await _player.pause();
      setState(() => _playing = false);
      return;
    }

    final file = File(meeting.audioPath);
    if (!await file.exists()) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('找不到录音文件')),
      );
      return;
    }

    await _player.play(DeviceFileSource(meeting.audioPath));
    setState(() => _playing = true);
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
    final updated = meeting.copyWith(title: next, updatedAt: DateTime.now());
    await widget.repository.upsert(updated);
    if (!mounted) return;
    setState(() => _meeting = updated);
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
    await widget.repository.delete(meeting);
    if (!mounted) return;
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final meeting = _meeting;
    if (meeting == null) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    final total = _duration.inMilliseconds == 0
        ? meeting.duration
        : _duration;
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
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: MeetNoteColors.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: MeetNoteColors.line),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    IconButton.filled(
                      onPressed: _togglePlay,
                      style: IconButton.styleFrom(
                        backgroundColor: MeetNoteColors.accent,
                        foregroundColor: MeetNoteColors.onAccent,
                      ),
                      icon: Icon(_playing ? Icons.pause : Icons.play_arrow),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(999),
                            child: LinearProgressIndicator(
                              value: progress,
                              minHeight: 4,
                              backgroundColor: MeetNoteColors.line,
                              color: MeetNoteColors.accent,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '${formatDuration(_position)} / ${formatDuration(total)}',
                            style: GoogleFonts.outfit(
                              fontSize: 12.5,
                              color: MeetNoteColors.ink3,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          Text(
            '对话与总结',
            style: GoogleFonts.outfit(
              fontSize: 18,
              fontWeight: FontWeight.w600,
              color: MeetNoteColors.ink,
            ),
          ),
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: MeetNoteColors.surface2,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: MeetNoteColors.line),
            ),
            child: const Text(
              '分析管线尚未接入。下一步将对接自托管 Job API，展示按说话人的对话列表与会议总结。',
              style: TextStyle(
                color: MeetNoteColors.ink3,
                height: 1.5,
                fontSize: 14,
              ),
            ),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('开始分析将在联调 Job API 后启用')),
              );
            },
            child: const Text('开始分析'),
          ),
        ],
      ),
    );
  }
}
