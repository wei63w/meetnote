import '../models/meeting.dart';
import '../models/summary.dart';
import '../models/transcript.dart';

/// Shared meeting persistence used by mobile (local SQLite) and web (remote API).
abstract class MeetingStore {
  Future<List<Meeting>> listMeetings({String query = ''});

  Future<List<Meeting>> listMeetingsIncludingDeleted();

  Future<Meeting?> getMeeting(String id);

  Future<void> upsert(Meeting meeting);

  Future<MeetingTranscript> getTranscript(String meetingId);

  Future<void> saveTranscript(String meetingId, MeetingTranscript transcript);

  Future<void> renameSpeaker(Speaker speaker, String displayName);

  Future<MeetingSummary?> getSummary(String meetingId);

  Future<void> saveSummary(MeetingSummary summary);

  Future<void> softDelete(Meeting meeting);

  /// Read audio bytes for upload / playback. May hit disk or remote API.
  Future<List<int>> readAudioBytes(Meeting meeting);

  /// Whether this store keeps audio on the analysis server (web / sync target).
  bool get isRemote;

  /// Create a meeting from picked audio bytes (web upload / import).
  Future<Meeting> createFromAudioBytes({
    required List<int> bytes,
    required String filename,
    String? title,
    String language = 'zh',
  });
}
