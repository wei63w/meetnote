import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../data/meeting_repository.dart';
import '../models/meeting.dart';
import '../utils/format.dart';

class ImportAudioException implements Exception {
  ImportAudioException(this.message);
  final String message;

  @override
  String toString() => message;
}

class ImportAudioService {
  ImportAudioService({required this.repository});

  final MeetingRepository repository;
  final _uuid = const Uuid();

  /// Opens system file picker and imports m4a/wav/mp3 into a new draft meeting.
  Future<Meeting?> importFromPicker() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['m4a', 'wav', 'mp3', 'aac', 'caf'],
    );
    if (file == null) {
      return null;
    }

    final sourcePath = file.path;
    if (sourcePath == null || sourcePath.isEmpty) {
      throw ImportAudioException('无法读取所选文件路径');
    }

    final source = File(sourcePath);
    if (!await source.exists()) {
      throw ImportAudioException('所选文件不存在');
    }

    final ext = p.extension(sourcePath).toLowerCase().replaceFirst('.', '');
    if (!const {'m4a', 'wav', 'mp3', 'aac', 'caf'}.contains(ext)) {
      throw ImportAudioException('仅支持 m4a / wav / mp3 等常见音频格式');
    }

    final docs = await getApplicationDocumentsDirectory();
    final audioDir = Directory(p.join(docs.path, 'recordings'));
    if (!await audioDir.exists()) {
      await audioDir.create(recursive: true);
    }

    final id = _uuid.v4();
    final destPath = p.join(audioDir.path, '$id.$ext');
    await source.copy(destPath);

    final durationMs = await _probeDurationMs(destPath);
    final now = DateTime.now();
    final baseName = p.basenameWithoutExtension(file.name);
    final title = baseName.trim().isEmpty
        ? defaultMeetingTitle(now)
        : baseName.trim();

    final meeting = Meeting(
      id: id,
      title: title,
      startedAt: now,
      durationMs: durationMs,
      status: MeetingStatus.draft,
      audioPath: destPath,
      updatedAt: now,
    );
    await repository.upsert(meeting);
    return meeting;
  }

  Future<int> _probeDurationMs(String path) async {
    final player = AudioPlayer();
    try {
      await player.setSource(DeviceFileSource(path));
      final duration = await player.getDuration();
      return duration?.inMilliseconds ?? 0;
    } catch (_) {
      return 0;
    } finally {
      await player.dispose();
    }
  }
}
