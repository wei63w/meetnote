import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import '../models/meeting.dart';
import '../models/summary.dart';
import '../models/transcript.dart';
import '../services/analysis_client.dart';
import '../services/settings_store.dart';
import 'meeting_store.dart';

/// Web / server-backed meeting store. Data lives on the self-hosted backend.
class RemoteMeetingRepository implements MeetingStore {
  RemoteMeetingRepository({
    required this.settingsStore,
    http.Client? httpClient,
  }) : _http = httpClient ?? http.Client();

  final SettingsStore settingsStore;
  final http.Client _http;

  @override
  bool get isRemote => true;

  Future<AnalysisSettings> _settings() async {
    final settings = await settingsStore.loadAnalysis();
    if (!settings.isConfigured) {
      throw AnalysisException('请先在设置中填写分析服务地址与访问令牌');
    }
    return settings;
  }

  Uri _uri(AnalysisSettings settings, String path) {
    final base = settings.baseUri;
    if (base == null) {
      throw AnalysisException('分析服务地址无效，请检查设置');
    }
    final basePath = base.path.endsWith('/')
        ? base.path.substring(0, base.path.length - 1)
        : base.path;
    final normalized = path.startsWith('/') ? path : '/$path';
    final joined =
        (basePath.isEmpty || basePath == '/') ? normalized : '$basePath$normalized';
    return base.replace(path: joined);
  }

  Map<String, String> _headers(AnalysisSettings settings, {bool json = false}) {
    return {
      'Authorization': 'Bearer ${settings.accessToken}',
      'Accept': 'application/json',
      if (json) 'Content-Type': 'application/json',
    };
  }

  @override
  Future<List<Meeting>> listMeetings({String query = ''}) async {
    final settings = await _settings();
    final response = await _http
        .get(_uri(settings, '/v1/meetings'), headers: _headers(settings))
        .timeout(const Duration(seconds: 20));
    final body = _decodeMap(response, expectStatus: 200);
    final items = (body['meetings'] as List<dynamic>? ?? const [])
        .map((raw) => _meetingFromJson(raw as Map<String, dynamic>))
        .toList();
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return items;
    return items.where((m) => m.title.toLowerCase().contains(q)).toList();
  }

  @override
  Future<List<Meeting>> listMeetingsIncludingDeleted() => listMeetings();

  @override
  Future<Meeting?> getMeeting(String id) async {
    final settings = await _settings();
    final response = await _http
        .get(_uri(settings, '/v1/meetings/$id'), headers: _headers(settings))
        .timeout(const Duration(seconds: 20));
    if (response.statusCode == 404) return null;
    final body = _decodeMap(response, expectStatus: 200);
    return _meetingFromJson(body);
  }

  @override
  Future<void> upsert(Meeting meeting) async {
    final settings = await _settings();
    final transcript = await getTranscript(meeting.id);
    final summary = await getSummary(meeting.id);
    final payload = {
      'push': [
        _snapshotJson(meeting, transcript, summary),
      ],
    };
    final response = await _http
        .post(
          _uri(settings, '/v1/sync'),
          headers: _headers(settings, json: true),
          body: jsonEncode(payload),
        )
        .timeout(const Duration(seconds: 30));
    _decodeMap(response, expectStatus: 200);
  }

  @override
  Future<MeetingTranscript> getTranscript(String meetingId) async {
    final meeting = await getMeeting(meetingId);
    if (meeting == null) {
      return const MeetingTranscript(speakers: [], segments: []);
    }
    final settings = await _settings();
    final response = await _http
        .get(
          _uri(settings, '/v1/meetings/$meetingId'),
          headers: _headers(settings),
        )
        .timeout(const Duration(seconds: 20));
    final body = _decodeMap(response, expectStatus: 200);
    return _transcriptFromJson(body, meetingId);
  }

  @override
  Future<void> saveTranscript(
    String meetingId,
    MeetingTranscript transcript,
  ) async {
    final meeting = await getMeeting(meetingId);
    if (meeting == null) {
      throw AnalysisException('会议不存在');
    }
    final summary = await getSummary(meetingId);
    final bumped = meeting.copyWith(
      version: meeting.version + 1,
      updatedAt: DateTime.now(),
      status: MeetingStatus.ready,
    );
    final settings = await _settings();
    final response = await _http
        .post(
          _uri(settings, '/v1/sync'),
          headers: _headers(settings, json: true),
          body: jsonEncode({
            'push': [_snapshotJson(bumped, transcript, summary)],
          }),
        )
        .timeout(const Duration(seconds: 30));
    _decodeMap(response, expectStatus: 200);
  }

  @override
  Future<void> renameSpeaker(Speaker speaker, String displayName) async {
    final settings = await _settings();
    final transcript = await getTranscript(speaker.meetingId);
    final speakers = transcript.speakers
        .map(
          (s) => s.id == speaker.id ? s.copyWith(displayName: displayName) : s,
        )
        .toList();
    final response = await _http
        .patch(
          _uri(settings, '/v1/meetings/${speaker.meetingId}'),
          headers: _headers(settings, json: true),
          body: jsonEncode({
            'speakers': speakers
                .map(
                  (s) => {
                    'id': s.id,
                    'label': s.label,
                    'display_name': s.displayName,
                    'color': s.color,
                  },
                )
                .toList(),
          }),
        )
        .timeout(const Duration(seconds: 20));
    _decodeMap(response, expectStatus: 200);
  }

  @override
  Future<MeetingSummary?> getSummary(String meetingId) async {
    final settings = await _settings();
    final response = await _http
        .get(
          _uri(settings, '/v1/meetings/$meetingId'),
          headers: _headers(settings),
        )
        .timeout(const Duration(seconds: 20));
    if (response.statusCode == 404) return null;
    final body = _decodeMap(response, expectStatus: 200);
    final raw = body['summary'];
    if (raw is! Map<String, dynamic>) return null;
    return _summaryFromJson(raw, meetingId);
  }

  @override
  Future<void> saveSummary(MeetingSummary summary) async {
    final settings = await _settings();
    final response = await _http
        .put(
          _uri(settings, '/v1/meetings/${summary.meetingId}/summary'),
          headers: _headers(settings, json: true),
          body: jsonEncode({
            'overview': summary.overview,
            'topics': summary.topics,
            'decisions': summary.decisions,
            'action_items': summary.actionItems,
            'risks': summary.risks,
            'markdown': summary.markdown,
            'model': summary.model,
            'generated_at': summary.generatedAt?.toUtc().toIso8601String(),
            'updated_at': summary.updatedAt?.toUtc().toIso8601String(),
          }),
        )
        .timeout(const Duration(seconds: 20));
    _decodeMap(response, expectStatus: 200);
  }

  @override
  Future<void> softDelete(Meeting meeting) async {
    final settings = await _settings();
    final response = await _http
        .delete(
          _uri(settings, '/v1/meetings/${meeting.id}'),
          headers: _headers(settings),
        )
        .timeout(const Duration(seconds: 20));
    if (response.statusCode == 404) return;
    if (response.statusCode != 204 && response.statusCode != 200) {
      _decodeMap(response, expectStatus: 204);
    }
  }

  @override
  Future<List<int>> readAudioBytes(Meeting meeting) async {
    final settings = await _settings();
    final response = await _http
        .get(
          _uri(settings, '/v1/meetings/${meeting.id}/audio'),
          headers: {
            'Authorization': 'Bearer ${settings.accessToken}',
          },
        )
        .timeout(const Duration(minutes: 2));
    if (response.statusCode != 200) {
      throw AnalysisException(
        '无法下载会议音频（HTTP ${response.statusCode}）',
        statusCode: response.statusCode,
      );
    }
    return response.bodyBytes;
  }

  @override
  Future<Meeting> createFromAudioBytes({
    required List<int> bytes,
    required String filename,
    String? title,
    String language = 'zh',
  }) async {
    final settings = await _settings();
    final request =
        http.MultipartRequest('POST', _uri(settings, '/v1/meetings'));
    request.headers.addAll(_headers(settings));
    if (title != null && title.trim().isNotEmpty) {
      request.fields['title'] = title.trim();
    }
    request.fields['language'] = language;
    request.files.add(
      http.MultipartFile.fromBytes(
        'file',
        bytes,
        filename: p.basename(filename),
      ),
    );
    final streamed = await request.send().timeout(const Duration(minutes: 3));
    final response = await http.Response.fromStream(streamed);
    final body = _decodeMap(response, expectStatus: 201);
    return _meetingFromJson(body);
  }

  /// Queue ASR for a meeting that already has audio on the server.
  Future<String> analyzeStoredMeeting(
    String meetingId, {
    String language = 'zh',
  }) async {
    final settings = await _settings();
    final response = await _http
        .post(
          _uri(settings, '/v1/meetings/$meetingId/analyze'),
          headers: _headers(settings, json: true),
          body: jsonEncode({'language': language}),
        )
        .timeout(const Duration(seconds: 30));
    final body = _decodeMap(response, expectStatus: 201);
    final jobId = body['job_id'] as String?;
    if (jobId == null || jobId.isEmpty) {
      throw AnalysisException('服务未返回 job_id');
    }
    return jobId;
  }

  Map<String, dynamic> _snapshotJson(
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
      'has_audio': true,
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
    final id = map['id'] as String;
    return Meeting(
      id: id,
      title: map['title'] as String? ?? '',
      startedAt: DateTime.parse(map['started_at'] as String),
      durationMs: (map['duration_ms'] as num?)?.toInt() ?? 0,
      status: MeetingStatus.fromStorage(map['status'] as String? ?? 'draft'),
      audioPath: (map['has_audio'] == true) ? 'remote://$id' : '',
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

  MeetingSummary _summaryFromJson(Map<String, dynamic> map, String meetingId) {
    List<String> asList(Object? raw) {
      if (raw is! List) return const [];
      return raw.map((e) => e.toString()).toList();
    }

    return MeetingSummary(
      meetingId: meetingId,
      overview: map['overview'] as String? ?? '',
      topics: asList(map['topics']),
      decisions: asList(map['decisions']),
      actionItems: asList(map['action_items']),
      risks: asList(map['risks']),
      markdown: map['markdown'] as String? ?? '',
      model: map['model'] as String?,
      generatedAt: DateTime.tryParse(map['generated_at'] as String? ?? ''),
      updatedAt: DateTime.tryParse(map['updated_at'] as String? ?? ''),
    );
  }

  Map<String, dynamic> _decodeMap(
    http.Response response, {
    required int expectStatus,
  }) {
    Map<String, dynamic>? body;
    if (response.body.isNotEmpty) {
      try {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) body = decoded;
      } on FormatException {
        body = null;
      }
    }
    if (response.statusCode == expectStatus) {
      return body ?? <String, dynamic>{};
    }
    final detail = body?['detail']?.toString();
    if (response.statusCode == 401) {
      throw AnalysisException(
        '访问令牌无效，请在设置中检查 Token',
        statusCode: 401,
      );
    }
    throw AnalysisException(
      detail?.isNotEmpty == true
          ? detail!
          : '请求失败（HTTP ${response.statusCode}）',
      statusCode: response.statusCode,
    );
  }
}
