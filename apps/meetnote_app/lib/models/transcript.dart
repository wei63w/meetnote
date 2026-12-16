class Speaker {
  const Speaker({
    required this.id,
    required this.meetingId,
    required this.label,
    this.displayName,
    this.color,
  });

  final String id;
  final String meetingId;
  final String label;
  final String? displayName;
  final String? color;

  String get name =>
      (displayName != null && displayName!.trim().isNotEmpty)
          ? displayName!.trim()
          : label;

  Speaker copyWith({String? displayName, String? color}) {
    return Speaker(
      id: id,
      meetingId: meetingId,
      label: label,
      displayName: displayName ?? this.displayName,
      color: color ?? this.color,
    );
  }

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'meeting_id': meetingId,
      'label': label,
      'display_name': displayName,
      'color': color,
    };
  }

  factory Speaker.fromMap(Map<String, Object?> map) {
    return Speaker(
      id: map['id']! as String,
      meetingId: map['meeting_id']! as String,
      label: map['label']! as String,
      displayName: map['display_name'] as String?,
      color: map['color'] as String?,
    );
  }

  factory Speaker.fromApi(Map<String, dynamic> json, String meetingId) {
    return Speaker(
      id: json['id'] as String,
      meetingId: meetingId,
      label: json['label'] as String? ?? 'SPEAKER',
      displayName: json['display_name'] as String?,
      color: json['color'] as String?,
    );
  }
}

class Segment {
  const Segment({
    required this.id,
    required this.meetingId,
    required this.speakerId,
    required this.startMs,
    required this.endMs,
    required this.text,
  });

  final String id;
  final String meetingId;
  final String speakerId;
  final int startMs;
  final int endMs;
  final String text;

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'meeting_id': meetingId,
      'speaker_id': speakerId,
      'start_ms': startMs,
      'end_ms': endMs,
      'text': text,
    };
  }

  factory Segment.fromMap(Map<String, Object?> map) {
    return Segment(
      id: map['id']! as String,
      meetingId: map['meeting_id']! as String,
      speakerId: map['speaker_id']! as String,
      startMs: map['start_ms']! as int,
      endMs: map['end_ms']! as int,
      text: map['text']! as String,
    );
  }

  factory Segment.fromApi(Map<String, dynamic> json, String meetingId) {
    return Segment(
      id: json['id'] as String,
      meetingId: meetingId,
      speakerId: json['speaker_id'] as String,
      startMs: (json['start_ms'] as num).toInt(),
      endMs: (json['end_ms'] as num).toInt(),
      text: json['text'] as String? ?? '',
    );
  }
}

class MeetingTranscript {
  const MeetingTranscript({
    required this.speakers,
    required this.segments,
  });

  final List<Speaker> speakers;
  final List<Segment> segments;

  Speaker? speakerById(String id) {
    for (final speaker in speakers) {
      if (speaker.id == id) return speaker;
    }
    return null;
  }
}
