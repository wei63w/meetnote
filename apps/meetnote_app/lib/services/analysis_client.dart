import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import '../models/transcript.dart';
import 'settings_store.dart';

class AnalysisException implements Exception {
  AnalysisException(this.message, {this.statusCode, this.errorCode});

  final String message;
  final int? statusCode;
  final String? errorCode;

  @override
  String toString() => message;
}

class JobStatusInfo {
  const JobStatusInfo({
    required this.jobId,
    required this.status,
    required this.stage,
    this.errorCode,
    this.errorMessage,
  });

  final String jobId;
  final String status;
  final String stage;
  final String? errorCode;
  final String? errorMessage;

  bool get isTerminal =>
      status == 'succeeded' || status == 'failed';

  factory JobStatusInfo.fromJson(Map<String, dynamic> json) {
    return JobStatusInfo(
      jobId: json['job_id'] as String,
      status: json['status'] as String,
      stage: json['stage'] as String? ?? json['status'] as String,
      errorCode: json['error_code'] as String?,
      errorMessage: json['error_message'] as String?,
    );
  }
}

class JobResult {
  const JobResult({
    required this.jobId,
    required this.speakers,
    required this.segments,
  });

  final String jobId;
  final List<Speaker> speakers;
  final List<Segment> segments;
}

class AnalysisClient {
  AnalysisClient({
    required this.settings,
    http.Client? httpClient,
  }) : _http = httpClient ?? http.Client();

  final AnalysisSettings settings;
  final http.Client _http;

  Uri _uri(String path) {
    final base = settings.baseUri;
    if (base == null) {
      throw AnalysisException('分析服务地址无效，请检查设置');
    }
    final normalized = path.startsWith('/') ? path : '/$path';
    return base.replace(path: '${_trimTrailingSlash(base.path)}$normalized');
  }

  Map<String, String> get _headers => {
        'Authorization': 'Bearer ${settings.accessToken}',
        'Accept': 'application/json',
      };

  Future<Map<String, dynamic>> health() async {
    final response = await _http
        .get(_uri('/v1/health'))
        .timeout(const Duration(seconds: 8));
    return _decodeMap(response, expectStatus: 200);
  }

  Future<String> createJob({
    required File audioFile,
    required String meetingId,
    String language = 'zh',
    int? speakerCountHint,
  }) async {
    if (!await audioFile.exists()) {
      throw AnalysisException('找不到本地录音文件');
    }

    final request = http.MultipartRequest('POST', _uri('/v1/jobs'));
    request.headers.addAll(_headers);
    request.fields['language'] = language;
    request.fields['meeting_id'] = meetingId;
    if (speakerCountHint != null) {
      request.fields['speaker_count_hint'] = '$speakerCountHint';
    }
    request.files.add(
      await http.MultipartFile.fromPath(
        'file',
        audioFile.path,
        filename: p.basename(audioFile.path),
      ),
    );

    final streamed = await request.send().timeout(const Duration(minutes: 2));
    final response = await http.Response.fromStream(streamed);
    final body = _decodeMap(response, expectStatus: 201);
    final jobId = body['job_id'] as String?;
    if (jobId == null || jobId.isEmpty) {
      throw AnalysisException('服务未返回 job_id');
    }
    return jobId;
  }

  Future<JobStatusInfo> getJob(String jobId) async {
    final response = await _http
        .get(_uri('/v1/jobs/$jobId'), headers: _headers)
        .timeout(const Duration(seconds: 15));
    return JobStatusInfo.fromJson(_decodeMap(response, expectStatus: 200));
  }

  Future<JobResult> getResult(String jobId, String meetingId) async {
    final response = await _http
        .get(_uri('/v1/jobs/$jobId/result'), headers: _headers)
        .timeout(const Duration(seconds: 30));
    final body = _decodeMap(response, expectStatus: 200);
    final speakersJson = (body['speakers'] as List<dynamic>? ?? const []);
    final segmentsJson = (body['segments'] as List<dynamic>? ?? const []);
    return JobResult(
      jobId: body['job_id'] as String? ?? jobId,
      speakers: speakersJson
          .map((item) => Speaker.fromApi(item as Map<String, dynamic>, meetingId))
          .toList(),
      segments: segmentsJson
          .map((item) => Segment.fromApi(item as Map<String, dynamic>, meetingId))
          .toList(),
    );
  }

  Future<void> deleteJob(String jobId) async {
    final response = await _http
        .delete(_uri('/v1/jobs/$jobId'), headers: _headers)
        .timeout(const Duration(seconds: 15));
    if (response.statusCode == 404) return;
    _decodeMap(response, expectStatus: 200);
  }

  Map<String, dynamic> _decodeMap(
    http.Response response, {
    required int expectStatus,
  }) {
    Map<String, dynamic>? body;
    if (response.body.isNotEmpty) {
      try {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) {
          body = decoded;
        }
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
      errorCode: body?['error_code']?.toString(),
    );
  }

  static String _trimTrailingSlash(String path) {
    if (path.isEmpty || path == '/') return '';
    return path.endsWith('/') ? path.substring(0, path.length - 1) : path;
  }

  void close() => _http.close();
}
