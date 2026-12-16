import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:uuid/uuid.dart';

class ActiveRecording {
  ActiveRecording({
    required this.id,
    required this.filePath,
    required this.startedAt,
  });

  final String id;
  final String filePath;
  final DateTime startedAt;
}

class RecordingService {
  RecordingService({AudioRecorder? recorder})
      : _recorder = recorder ?? AudioRecorder();

  final AudioRecorder _recorder;
  final _uuid = const Uuid();

  ActiveRecording? _active;
  bool _paused = false;

  ActiveRecording? get active => _active;
  bool get isPaused => _paused;
  bool get isRecording => _active != null && !_paused;

  Future<bool> hasPermission() => _recorder.hasPermission();

  Future<ActiveRecording> start() async {
    if (_active != null) {
      throw StateError('A recording is already in progress');
    }

    final allowed = await _recorder.hasPermission();
    if (!allowed) {
      throw StateError('microphone_permission_denied');
    }

    final dir = await getApplicationDocumentsDirectory();
    final audioDir = Directory(p.join(dir.path, 'recordings'));
    if (!await audioDir.exists()) {
      await audioDir.create(recursive: true);
    }

    final id = _uuid.v4();
    final filePath = p.join(audioDir.path, '$id.m4a');
    final startedAt = DateTime.now();

    await _recorder.start(
      const RecordConfig(
        encoder: AudioEncoder.aacLc,
        bitRate: 128000,
        sampleRate: 44100,
        numChannels: 1,
      ),
      path: filePath,
    );

    _active = ActiveRecording(id: id, filePath: filePath, startedAt: startedAt);
    _paused = false;
    return _active!;
  }

  Future<void> pause() async {
    if (_active == null || _paused) return;
    await _recorder.pause();
    _paused = true;
  }

  Future<void> resume() async {
    if (_active == null || !_paused) return;
    await _recorder.resume();
    _paused = false;
  }

  Future<ActiveRecording?> stop() async {
    final current = _active;
    if (current == null) return null;
    await _recorder.stop();
    _active = null;
    _paused = false;
    return current;
  }

  Future<void> cancel() async {
    final current = await stop();
    if (current == null) return;
    final file = File(current.filePath);
    if (await file.exists()) {
      await file.delete();
    }
  }

  Future<void> dispose() async {
    await _recorder.dispose();
  }
}
