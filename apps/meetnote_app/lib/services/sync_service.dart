import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../data/meeting_repository.dart';
import '../models/meeting.dart';
import '../models/summary.dart';
import '../models/transcript.dart';
import '../platform/local_fs.dart';
import 'analysis_client.dart';
import 'settings_store.dart';

class SyncResult {
  const SyncResult({
    required this.pushed,
    required this.pulled,
    required this.conflicts,
  });

  final int pushed;
  final int pulled;
  final int conflicts;
}

class SyncService {
  SyncService({
    required this.repository,
    required this.settingsStore,
  });

  final MeetingRepository repository;
  final SettingsStore settingsStore;

  Future<SyncResult> syncNow() async {
    final app = await settingsStore.loadAll();
    if (!app.syncEnabled) {
      throw AnalysisException('同步未开启');
    }
    if (!app.analysis.isConfigured) {
      throw AnalysisException('请先配置分析服务地址与令牌');
    }

    final client = http.Client();
    try {
      final meetings = await repository.listMeetingsIncludingDeleted();
      final push = <Map<String, dynamic>>[];
      for (final meeting in meetings) {
        final transcript = await repository.getTranscript(meeting.id);
        final summary = await repository.getSummary(meeting.id);
        push.add(_meetingJson(meeting, transcript, summary));
      }

      final pullSince = app.lastSyncAt?.toUtc().toIso8601String();
      final response = await client
          .post(
            _uri(app.analysis, '/v1/sync'),
            headers: {
              'Authorization': 'Bearer ${app.analysis.accessToken}',
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: jsonEncode({
              'push': push,
              'pull_since': ?pullSince,
            }),
          )
          .timeout(const Duration(seconds: 60));

      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw AnalysisException('同步失败（HTTP ${response.statusCode}）');
      }

      final body = jsonDecode(response.body) as Map<String, dynamic>;
      final accepted = (body['accepted'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toSet();
      final conflicts = body['conflicts'] as List<dynamic>? ?? const [];
      final remoteMeetings = body['meetings'] as List<dynamic>? ?? const [];

      var pulled = 0;
      for (final raw in remoteMeetings) {
        final map = raw as Map<String, dynamic>;
        final remote = _meetingFromJson(map);
        final local = await repository.getMeeting(remote.id);

        if (local != null &&
            local.version > remote.version &&
            !accepted.contains(remote.id)) {
          continue;
        }

        final existingPath = local?.audioPath ?? '';
        final merged = remote.copyWith(
          audioPath: existingPath.isNotEmpty ? existingPath : remote.audioPath,
        );
        final transcript = _transcriptFromJson(map, remote.id);
        final summary = _summaryFromJson(map, remote.id);
        await repository.applyRemoteMeeting(
          meeting: merged,
          transcript: transcript,
          summary: summary,
        );

        final needsAudio = map['has_audio'] == true &&
            (merged.audioPath.isEmpty ||
                !(await localFileExists(merged.audioPath)));
        if (needsAudio && merged.deletedAt == null) {
          await _downloadAudio(app.analysis, remote.id, client);
        }
        pulled += 1;
      }

      for (final meetingId in accepted) {
        final meeting = await repository.getMeeting(meetingId);
        if (meeting == null || meeting.deletedAt != null) continue;
        final file = File(meeting.audioPath);
        if (await file.exists()) {
          await _uploadAudio(app.analysis, meeting, client);
        }
      }

      await settingsStore.saveLastSyncAt(DateTime.now().toUtc());
      return SyncResult(
        pushed: accepted.length,
        pulled: pulled,
        conflicts: conflicts.length,
      );
    } finally {
      client.close();
    }
  }

  Uri _uri(AnalysisSettings settings, String path) {
    final base = settings.baseUri;
    if (base == null) {
      throw AnalysisException('分析服务地址无效');
    }
    final basePath = base.path.endsWith('/')
        ? base.path.substring(0, base.path.length - 1)
        : base.path;
    final normalized = path.startsWith('/') ? path : '/$path';
    final joined =
        (basePath.isEmpty || basePath == '/') ? normalized : '$basePath$normalized';
    return base.replace(path: joined);
  }

  Map<String, dynamic> _meetingJson(
    Meeting meeting,
    MeetingTranscript transcript,
    MeetingSummary? summary,
  ) {
    return {
      'id': meeting.id,
      'title': meeting.title,
      'started_at': meeting.startedAt.toUtc().toIso8601String(),
      'duration_ms': meeting.durationMs,
      'status': meeting.status.name,
      'language': meeting.language,
      'version': meeting.version,
      'updated_at':
          (meeting.updatedAt ?? meeting.startedAt).toUtc().toIso8601String(),
      'deleted_at': meeting.deletedAt?.toUtc().toIso8601String(),
      'has_audio':
          meeting.audioPath.isNotEmpty && File(meeting.audioPath).existsSync(),
      'speakers': transcript.speakers
          .map(
            (s) => {
              'id': s.id,
              'label': s.label,
              'display_name': s.displayName,
              'color': s.color,
            },
          )
          .toList(),
      'segments': transcript.segments
          .map(
            (s) => {
              'id': s.id,
              'speaker_id': s.speakerId,
              'start_ms': s.startMs,
              'end_ms': s.endMs,
              'text': s.text,
            },
          )
          .toList(),
      'summary': summary == null
          ? null
          : {
              'overview': summary.overview,
              'topics': summary.topics,
              'decisions': summary.decisions,
              'action_items': summary.actionItems,
              'risks': summary.risks,
              'markdown': summary.markdown,
              'model': summary.model,
              'generated_at': summary.generatedAt?.toUtc().toIso8601String(),
              'updated_at': summary.updatedAt?.toUtc().toIso8601String(),
            },
    };
  }

  Meeting _meetingFromJson(Map<String, dynamic> map) {
    return Meeting(
      id: map['id'] as String,
      title: map['title'] as String? ?? '',
      startedAt: DateTime.parse(map['started_at'] as String),
      durationMs: (map['duration_ms'] as num?)?.toInt() ?? 0,
      status: MeetingStatus.fromStorage(map['status'] as String? ?? 'draft'),
      audioPath: '',
      updatedAt: DateTime.tryParse(map['updated_at'] as String? ?? ''),
      language: map['language'] as String? ?? 'zh',
      version: (map['version'] as num?)?.toInt() ?? 1,
      deletedAt: DateTime.tryParse(map['deleted_at'] as String? ?? ''),
    );
  }

  MeetingTranscript _transcriptFromJson(
    Map<String, dynamic> map,
    String meetingId,
  ) {
    final speakers = (map['speakers'] as List<dynamic>? ?? const [])
        .map((raw) {
          final item = raw as Map<String, dynamic>;
          return Speaker(
            id: item['id'] as String,
            meetingId: meetingId,
            label: item['label'] as String? ?? 'SPEAKER',
            displayName: item['display_name'] as String?,
            color: item['color'] as String?,
          );
        })
        .toList();
    final segments = (map['segments'] as List<dynamic>? ?? const [])
        .map((raw) {
          final item = raw as Map<String, dynamic>;
          return Segment(
            id: item['id'] as String,
            meetingId: meetingId,
            speakerId: item['speaker_id'] as String,
            startMs: (item['start_ms'] as num).toInt(),
            endMs: (item['end_ms'] as num).toInt(),
            text: item['text'] as String? ?? '',
          );
        })
        .toList();
    return MeetingTranscript(speakers: speakers, segments: segments);
  }

  MeetingSummary? _summaryFromJson(Map<String, dynamic> map, String meetingId) {
    final raw = map['summary'];
    if (raw is! Map<String, dynamic>) return null;
    List<String> asList(Object? value) {
      if (value is! List) return const [];
      return value.map((e) => e.toString()).toList();
    }

    return MeetingSummary(
      meetingId: meetingId,
      overview: raw['overview'] as String? ?? '',
      topics: asList(raw['topics']),
      decisions: asList(raw['decisions']),
      actionItems: asList(raw['action_items']),
      risks: asList(raw['risks']),
      markdown: raw['markdown'] as String? ?? '',
      model: raw['model'] as String?,
      generatedAt: DateTime.tryParse(raw['generated_at'] as String? ?? ''),
      updatedAt: DateTime.tryParse(raw['updated_at'] as String? ?? ''),
    );
  }

  Future<void> _uploadAudio(
    AnalysisSettings settings,
    Meeting meeting,
    http.Client client,
  ) async {
    final request = http.MultipartRequest(
      'PUT',
      _uri(settings, '/v1/meetings/${meeting.id}/audio'),
    );
    request.headers['Authorization'] = 'Bearer ${settings.accessToken}';
    request.files.add(
      await http.MultipartFile.fromPath(
        'file',
        meeting.audioPath,
        filename: p.basename(meeting.audioPath),
      ),
    );
    final streamed = await request.send().timeout(const Duration(minutes: 2));
    await streamed.stream.drain<void>();
  }

  Future<void> _downloadAudio(
    AnalysisSettings settings,
    String meetingId,
    http.Client client,
  ) async {
    final response = await client.get(
      _uri(settings, '/v1/meetings/$meetingId/audio'),
      headers: {'Authorization': 'Bearer ${settings.accessToken}'},
    );
    if (response.statusCode != 200) return;

    final docs = await getApplicationDocumentsDirectory();
    final audioDir = Directory(p.join(docs.path, 'recordings'));
    if (!await audioDir.exists()) {
      await audioDir.create(recursive: true);
    }
    final dest = File(p.join(audioDir.path, '$meetingId.m4a'));
    await dest.writeAsBytes(response.bodyBytes);
    final meeting = await repository.getMeeting(meetingId);
    if (meeting != null) {
      await repository.upsert(meeting.copyWith(audioPath: dest.path));
    }
  }
}
