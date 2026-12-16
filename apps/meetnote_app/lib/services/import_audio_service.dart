import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;

import '../data/meeting_store.dart';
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

  final MeetingStore repository;

  /// Opens system file picker and imports m4a/wav/mp3 into a new draft meeting.
  Future<Meeting?> importFromPicker({String language = 'zh'}) async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['m4a', 'wav', 'mp3', 'aac', 'caf'],
    );
    if (file == null) {
      return null;
    }

    final bytes = await file.readAsBytes();
    if (bytes.isEmpty) {
      throw ImportAudioException('无法读取所选文件，请重试');
    }

    final name = file.name;
    final ext = (file.extension ?? '').toLowerCase();
    if (!const {'m4a', 'wav', 'mp3', 'aac', 'caf'}.contains(ext)) {
      throw ImportAudioException('仅支持 m4a / wav / mp3 等常见音频格式');
    }

    final baseName = p.basenameWithoutExtension(name);
    final title = baseName.trim().isEmpty
        ? defaultMeetingTitle(DateTime.now())
        : baseName.trim();

    return repository.createFromAudioBytes(
      bytes: bytes,
      filename: name.isEmpty ? 'audio.m4a' : name,
      title: title,
      language: language,
    );
  }
}
