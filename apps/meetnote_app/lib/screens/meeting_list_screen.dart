import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

import '../data/meeting_store.dart';
import '../models/meeting.dart';
import '../services/import_audio_service.dart';
import '../services/settings_store.dart';
import '../theme/meetnote_colors.dart';
import '../widgets/meeting_tile.dart';
import 'meeting_detail_screen.dart';
import 'recording_entry.dart';
import 'settings_screen.dart';

class MeetingListScreen extends StatefulWidget {
  const MeetingListScreen({
    super.key,
    required this.repository,
    required this.settingsStore,
  });

  final MeetingStore repository;
  final SettingsStore settingsStore;

  @override
  State<MeetingListScreen> createState() => _MeetingListScreenState();
}

class _MeetingListScreenState extends State<MeetingListScreen> {
  final _searchController = TextEditingController();
  List<Meeting> _meetings = const [];
  bool _loading = true;
  bool _importing = false;

  late final ImportAudioService _importService = ImportAudioService(
    repository: widget.repository,
  );

  @override
  void initState() {
    super.initState();
    _reload();
    _searchController.addListener(_reload);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    final items = await widget.repository.listMeetings(
      query: _searchController.text,
    );
    if (!mounted) return;
    setState(() {
      _meetings = items;
      _loading = false;
    });
  }

  Future<void> _openRecording() async {
    final created = await openRecordingScreen(
      context,
      repository: widget.repository,
    );
    if (created != null) {
      await _reload();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已保存到会议列表')),
      );
    }
  }

  Future<void> _importAudio() async {
    if (_importing) return;
    setState(() => _importing = true);
    try {
      final meeting = await _importService.importFromPicker();
      if (!mounted) return;
      if (meeting == null) return;
      await _reload();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已导入音频，可开始分析')),
      );
      await _openDetail(meeting);
    } on ImportAudioException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.message)),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('导入失败，请重试')),
      );
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<void> _openDetail(Meeting meeting) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => MeetingDetailScreen(
          repository: widget.repository,
          settingsStore: widget.settingsStore,
          meetingId: meeting.id,
        ),
      ),
    );
    await _reload();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '会议',
                      style: GoogleFonts.outfit(
                        fontSize: 28,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.4,
                        color: MeetNoteColors.ink,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: '导入音频',
                    onPressed: _importing ? null : _importAudio,
                    icon: _importing
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.file_upload_outlined),
                    color: MeetNoteColors.ink2,
                  ),
                  IconButton(
                    tooltip: '设置',
                    onPressed: () async {
                      await Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => SettingsScreen(
                            settingsStore: widget.settingsStore,
                            repository: widget.repository,
                          ),
                        ),
                      );
                      await _reload();
                    },
                    icon: const Icon(Icons.settings_outlined),
                    color: MeetNoteColors.ink2,
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: TextField(
                controller: _searchController,
                decoration: const InputDecoration(
                  hintText: '搜索会议标题',
                  prefixIcon: Icon(Icons.search, color: MeetNoteColors.ink3),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _meetings.isEmpty
                      ? _EmptyState(
                          onRecord: kIsWeb ? null : _openRecording,
                          onImport: _importAudio,
                          importing: _importing,
                          isWeb: kIsWeb || widget.repository.isRemote,
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                          itemCount: _meetings.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 10),
                          itemBuilder: (context, index) {
                            final meeting = _meetings[index];
                            return MeetingTile(
                              meeting: meeting,
                              onTap: () => _openDetail(meeting),
                            );
                          },
                        ),
            ),
            if (_meetings.isNotEmpty)
              Container(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
                decoration: const BoxDecoration(
                  border: Border(top: BorderSide(color: MeetNoteColors.line)),
                  color: MeetNoteColors.bg,
                ),
                child: SafeArea(
                  top: false,
                  child: Column(
                    children: [
                      if (!kIsWeb) ...[
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton(
                            onPressed: _openRecording,
                            child: const Text('开始录音'),
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                      SizedBox(
                        width: double.infinity,
                        child: kIsWeb
                            ? FilledButton(
                                onPressed: _importing ? null : _importAudio,
                                child: Text(_importing ? '导入中…' : '上传音频'),
                              )
                            : OutlinedButton(
                                onPressed: _importing ? null : _importAudio,
                                child: Text(_importing ? '导入中…' : '导入音频'),
                              ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        kIsWeb || widget.repository.isRemote
                            ? '会议数据保存在你的自托管后端 · 支持 m4a / wav / mp3'
                            : '音频默认保存在本机 · 支持 m4a / wav / mp3',
                        style: const TextStyle(
                          color: MeetNoteColors.ink3,
                          fontSize: 11.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.onRecord,
    required this.onImport,
    required this.importing,
    this.isWeb = false,
  });

  final VoidCallback? onRecord;
  final VoidCallback onImport;
  final bool importing;
  final bool isWeb;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              color: MeetNoteColors.accentSoft,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Icon(
              isWeb ? Icons.upload_file_rounded : Icons.mic_none_rounded,
              size: 34,
              color: MeetNoteColors.accent,
            ),
          ),
          const SizedBox(height: 20),
          Text(
            '还没有会议',
            style: GoogleFonts.outfit(
              fontSize: 22,
              fontWeight: FontWeight.w600,
              color: MeetNoteColors.ink,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            isWeb
                ? '上传一段录音，在网页端整理对话并生成纪要'
                : '录一场会，或导入已有音频，整理对话并生成纪要',
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: MeetNoteColors.ink3,
              fontSize: 14,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 24),
          if (onRecord != null) ...[
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: onRecord,
                child: const Text('开始录音'),
              ),
            ),
            const SizedBox(height: 10),
          ],
          SizedBox(
            width: double.infinity,
            child: onRecord == null
                ? FilledButton(
                    onPressed: importing ? null : onImport,
                    child: Text(importing ? '导入中…' : '上传音频'),
                  )
                : OutlinedButton(
                    onPressed: importing ? null : onImport,
                    child: Text(importing ? '导入中…' : '导入音频'),
                  ),
          ),
        ],
      ),
    );
  }
}
