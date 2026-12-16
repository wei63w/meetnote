import 'dart:async';

import '../data/meeting_store.dart';
import '../data/remote_meeting_repository.dart';
import '../models/meeting.dart';
import '../models/transcript.dart';
import 'analysis_client.dart';
import 'settings_store.dart';

enum AnalysisStage {
  uploading,
  transcribing,
  postprocessing,
  done,
  failed;

  String get label => switch (this) {
        AnalysisStage.uploading => '上传中',
        AnalysisStage.transcribing => 'FunASR 分析中',
        AnalysisStage.postprocessing => '整理对话',
        AnalysisStage.done => '完成',
        AnalysisStage.failed => '失败',
      };

  static AnalysisStage fromApi(String stage) {
    return switch (stage) {
      'uploading' => AnalysisStage.uploading,
      'queued' => AnalysisStage.uploading,
      'transcribing' => AnalysisStage.transcribing,
      'postprocessing' => AnalysisStage.postprocessing,
      'done' => AnalysisStage.done,
      'failed' => AnalysisStage.failed,
      _ => AnalysisStage.transcribing,
    };
  }
}

class AnalysisProgress {
  const AnalysisProgress({
    required this.stage,
    this.jobId,
    this.message,
  });

  final AnalysisStage stage;
  final String? jobId;
  final String? message;
}

class AnalysisService {
  AnalysisService({
    required this.repository,
    required this.settingsStore,
  });

  final MeetingStore repository;
  final SettingsStore settingsStore;

  Future<MeetingTranscript> analyzeMeeting(
    Meeting meeting, {
    void Function(AnalysisProgress progress)? onProgress,
    Duration pollInterval = const Duration(seconds: 1),
  }) async {
    final appSettings = await settingsStore.loadAll();
    final settings = appSettings.analysis;
    if (!settings.isConfigured) {
      throw AnalysisException('请先在设置中填写分析服务地址与访问令牌');
    }

    final client = AnalysisClient(settings: settings);
    String? jobId;
    try {
      onProgress?.call(
        const AnalysisProgress(stage: AnalysisStage.uploading),
      );

      final updated = meeting.copyWith(
        status: MeetingStatus.processing,
        updatedAt: DateTime.now(),
      );
      await repository.upsert(updated);

      if (repository is RemoteMeetingRepository) {
        jobId = await (repository as RemoteMeetingRepository).analyzeStoredMeeting(
          meeting.id,
          language: appSettings.transcriptionLanguage,
        );
      } else {
        final bytes = await repository.readAudioBytes(meeting);
        final filename = meeting.audioPath.isNotEmpty
            ? meeting.audioPath
            : '${meeting.id}.m4a';
        jobId = await client.createJob(
          audioBytes: bytes,
          filename: filename,
          meetingId: meeting.id,
          language: appSettings.transcriptionLanguage,
        );
      }
      onProgress?.call(
        AnalysisProgress(stage: AnalysisStage.uploading, jobId: jobId),
      );

      JobStatusInfo status;
      do {
        await Future<void>.delayed(pollInterval);
        status = await client.getJob(jobId);
        onProgress?.call(
          AnalysisProgress(
            stage: AnalysisStage.fromApi(status.stage),
            jobId: jobId,
            message: status.errorMessage,
          ),
        );
      } while (!status.isTerminal);

      if (status.status == 'failed') {
        final failed = meeting.copyWith(
          status: MeetingStatus.failed,
          updatedAt: DateTime.now(),
        );
        await repository.upsert(failed);
        throw AnalysisException(
          status.errorMessage?.isNotEmpty == true
              ? status.errorMessage!
              : '分析失败（${status.errorCode ?? status.stage}）',
          errorCode: status.errorCode,
        );
      }

      onProgress?.call(
        AnalysisProgress(stage: AnalysisStage.postprocessing, jobId: jobId),
      );
      final result = await client.getResult(jobId, meeting.id);
      final transcript = MeetingTranscript(
        speakers: result.speakers,
        segments: result.segments,
      );
      await repository.saveTranscript(meeting.id, transcript);

      final ready = meeting.copyWith(
        status: MeetingStatus.ready,
        updatedAt: DateTime.now(),
      );
      await repository.upsert(ready);

      try {
        await client.deleteJob(jobId);
      } on AnalysisException {
        // Local result already saved; remote cleanup is best-effort.
      }

      onProgress?.call(
        AnalysisProgress(stage: AnalysisStage.done, jobId: jobId),
      );
      return transcript;
    } catch (error) {
      final failed = meeting.copyWith(
        status: MeetingStatus.failed,
        updatedAt: DateTime.now(),
      );
      try {
        await repository.upsert(failed);
      } catch (_) {
        // Best-effort status update.
      }
      if (error is AnalysisException) rethrow;
      if (error is TimeoutException) {
        throw AnalysisException('连接分析服务超时，请稍后重试');
      }
      throw AnalysisException('分析失败，请稍后重试');
    } finally {
      client.close();
    }
  }
}
