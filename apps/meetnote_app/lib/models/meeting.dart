enum MeetingStatus {
  draft,
  processing,
  ready,
  failed;

  String get label => switch (this) {
        MeetingStatus.draft => '待分析',
        MeetingStatus.processing => '分析中',
        MeetingStatus.ready => '已完成',
        MeetingStatus.failed => '失败',
      };

  static MeetingStatus fromStorage(String value) {
    return MeetingStatus.values.firstWhere(
      (item) => item.name == value,
      orElse: () => MeetingStatus.draft,
    );
  }
}

class Meeting {
  const Meeting({
    required this.id,
    required this.title,
    required this.startedAt,
    required this.durationMs,
    required this.status,
    required this.audioPath,
    this.updatedAt,
  });

  final String id;
  final String title;
  final DateTime startedAt;
  final int durationMs;
  final MeetingStatus status;
  final String audioPath;
  final DateTime? updatedAt;

  Duration get duration => Duration(milliseconds: durationMs);

  Meeting copyWith({
    String? title,
    int? durationMs,
    MeetingStatus? status,
    String? audioPath,
    DateTime? updatedAt,
  }) {
    return Meeting(
      id: id,
      title: title ?? this.title,
      startedAt: startedAt,
      durationMs: durationMs ?? this.durationMs,
      status: status ?? this.status,
      audioPath: audioPath ?? this.audioPath,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'title': title,
      'started_at': startedAt.toIso8601String(),
      'duration_ms': durationMs,
      'status': status.name,
      'audio_path': audioPath,
      'updated_at': (updatedAt ?? startedAt).toIso8601String(),
    };
  }

  factory Meeting.fromMap(Map<String, Object?> map) {
    return Meeting(
      id: map['id']! as String,
      title: map['title']! as String,
      startedAt: DateTime.parse(map['started_at']! as String),
      durationMs: map['duration_ms']! as int,
      status: MeetingStatus.fromStorage(map['status']! as String),
      audioPath: map['audio_path']! as String,
      updatedAt: DateTime.tryParse(map['updated_at'] as String? ?? ''),
    );
  }
}
