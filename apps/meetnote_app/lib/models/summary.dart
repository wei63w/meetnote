import 'dart:convert';

class MeetingSummary {
  const MeetingSummary({
    required this.meetingId,
    required this.overview,
    required this.topics,
    required this.decisions,
    required this.actionItems,
    required this.risks,
    required this.markdown,
    this.model,
    this.generatedAt,
    this.updatedAt,
  });

  final String meetingId;
  final String overview;
  final List<String> topics;
  final List<String> decisions;
  final List<String> actionItems;
  final List<String> risks;
  final String markdown;
  final String? model;
  final DateTime? generatedAt;
  final DateTime? updatedAt;

  bool get isEmpty =>
      overview.trim().isEmpty &&
      topics.isEmpty &&
      decisions.isEmpty &&
      actionItems.isEmpty &&
      risks.isEmpty &&
      markdown.trim().isEmpty;

  MeetingSummary copyWith({
    String? overview,
    List<String>? topics,
    List<String>? decisions,
    List<String>? actionItems,
    List<String>? risks,
    String? markdown,
    String? model,
    DateTime? generatedAt,
    DateTime? updatedAt,
  }) {
    return MeetingSummary(
      meetingId: meetingId,
      overview: overview ?? this.overview,
      topics: topics ?? this.topics,
      decisions: decisions ?? this.decisions,
      actionItems: actionItems ?? this.actionItems,
      risks: risks ?? this.risks,
      markdown: markdown ?? this.markdown,
      model: model ?? this.model,
      generatedAt: generatedAt ?? this.generatedAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, Object?> toMap() {
    return {
      'meeting_id': meetingId,
      'overview': overview,
      'topics_json': jsonEncode(topics),
      'decisions_json': jsonEncode(decisions),
      'action_items_json': jsonEncode(actionItems),
      'risks_json': jsonEncode(risks),
      'markdown': markdown,
      'model': model,
      'generated_at': generatedAt?.toIso8601String(),
      'updated_at': (updatedAt ?? generatedAt ?? DateTime.now())
          .toIso8601String(),
    };
  }

  factory MeetingSummary.fromMap(Map<String, Object?> map) {
    return MeetingSummary(
      meetingId: map['meeting_id']! as String,
      overview: map['overview'] as String? ?? '',
      topics: _decodeStringList(map['topics_json']),
      decisions: _decodeStringList(map['decisions_json']),
      actionItems: _decodeStringList(map['action_items_json']),
      risks: _decodeStringList(map['risks_json']),
      markdown: map['markdown'] as String? ?? '',
      model: map['model'] as String?,
      generatedAt: DateTime.tryParse(map['generated_at'] as String? ?? ''),
      updatedAt: DateTime.tryParse(map['updated_at'] as String? ?? ''),
    );
  }

  static List<String> _decodeStringList(Object? raw) {
    if (raw == null) return const [];
    try {
      final decoded = jsonDecode(raw as String);
      if (decoded is! List) return const [];
      return decoded.map((item) => item.toString()).toList();
    } catch (_) {
      return const [];
    }
  }

  static String toMarkdown({
    required String overview,
    required List<String> topics,
    required List<String> decisions,
    required List<String> actionItems,
    required List<String> risks,
  }) {
    final buffer = StringBuffer()
      ..writeln('# 会议总结')
      ..writeln()
      ..writeln('## 一句话概述')
      ..writeln(overview.trim().isEmpty ? '（无）' : overview.trim())
      ..writeln()
      ..writeln('## 主要议题');
    _writeBullets(buffer, topics);
    buffer
      ..writeln()
      ..writeln('## 关键决议');
    _writeBullets(buffer, decisions);
    buffer
      ..writeln()
      ..writeln('## 待办事项');
    _writeBullets(buffer, actionItems);
    buffer
      ..writeln()
      ..writeln('## 待确认 / 风险点');
    _writeBullets(buffer, risks);
    return buffer.toString().trimRight();
  }

  static void _writeBullets(StringBuffer buffer, List<String> items) {
    if (items.isEmpty) {
      buffer.writeln('- （无）');
      return;
    }
    for (final item in items) {
      buffer.writeln('- ${item.trim()}');
    }
  }
}
