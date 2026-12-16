import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;

import '../data/meeting_store.dart';
import '../models/summary.dart';
import '../models/transcript.dart';
import 'llm_client.dart';
import 'llm_proxy_client.dart';
import 'settings_store.dart';

const defaultSummarySystemPrompt = '''
你是会议纪要助手。根据用户提供的按说话人整理的会议转写，输出严格 JSON（不要 Markdown 围栏，不要多余说明），字段如下：
{
  "overview": "一句话概述",
  "topics": ["议题1", "议题2"],
  "decisions": ["决议1"],
  "action_items": ["待办1（负责人若可识别则写上，否则写未指定）"],
  "risks": ["风险或待确认点，可为空数组"]
}
要求：使用中文；忠实于原文，不要编造未出现的事实；若某类信息缺失则用空数组或简短说明。
''';

class SummaryService {
  SummaryService({
    required this.repository,
    required this.settingsStore,
  });

  final MeetingStore repository;
  final SettingsStore settingsStore;

  Future<MeetingSummary> generate({
    required String meetingId,
    required String meetingTitle,
    required MeetingTranscript transcript,
  }) async {
    if (transcript.segments.isEmpty) {
      throw LlmException('没有对话内容，请先完成分析');
    }

    final settings = await settingsStore.loadAll();
    if (!settings.isLlmConfigured) {
      throw LlmException('请先在设置中完成总结模型配置');
    }

    final config = settings.activeLlm;
    final transcriptText = _formatTranscript(transcript);
    final messages = [
      {'role': 'system', 'content': defaultSummarySystemPrompt},
      {
        'role': 'user',
        'content':
            '会议标题：$meetingTitle\n\n转写内容：\n$transcriptText\n\n请输出 JSON。',
      },
    ];

    late final String content;
    if (kIsWeb || repository.isRemote) {
      if (!settings.analysis.isConfigured) {
        throw LlmException('网页端总结需先配置分析服务地址与令牌（经后端转发）');
      }
      final proxy = LlmProxyClient(
        analysis: settings.analysis,
        config: config,
      );
      try {
        content = await proxy.chat(messages: messages);
      } finally {
        proxy.close();
      }
    } else {
      final client = LlmClient(config: config);
      try {
        content = await client.chat(messages: messages);
      } finally {
        client.close();
      }
    }

    final parsed = _parseModelJson(content);
    final overview = (parsed['overview'] ?? '').toString().trim();
    final topics = _asStringList(parsed['topics']);
    final decisions = _asStringList(parsed['decisions']);
    final actionItems = _asStringList(parsed['action_items']);
    final risks = _asStringList(parsed['risks']);

    final markdown = MeetingSummary.toMarkdown(
      overview: overview.isEmpty ? content.trim() : overview,
      topics: topics,
      decisions: decisions,
      actionItems: actionItems,
      risks: risks,
    );

    final now = DateTime.now();
    final summary = MeetingSummary(
      meetingId: meetingId,
      overview: overview.isEmpty ? '（见下方 Markdown）' : overview,
      topics: topics,
      decisions: decisions,
      actionItems: actionItems,
      risks: risks,
      markdown: markdown,
      model: config.model.trim(),
      generatedAt: now,
      updatedAt: now,
    );
    await repository.saveSummary(summary);
    return summary;
  }

  String _formatTranscript(MeetingTranscript transcript) {
    final lines = <String>[];
    for (final segment in transcript.segments) {
      final speaker = transcript.speakerById(segment.speakerId);
      final name = speaker?.name ?? '说话人';
      lines.add('$name: ${segment.text}');
    }
    return lines.join('\n');
  }

  Map<String, dynamic> _parseModelJson(String raw) {
    final trimmed = raw.trim();
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map<String, dynamic>) return decoded;
    } catch (_) {
      // Try extract fenced or embedded JSON object.
    }

    final fence = RegExp(r'```(?:json)?\s*([\s\S]*?)```', multiLine: true);
    final fenceMatch = fence.firstMatch(trimmed);
    if (fenceMatch != null) {
      try {
        final decoded = jsonDecode(fenceMatch.group(1)!.trim());
        if (decoded is Map<String, dynamic>) return decoded;
      } catch (_) {}
    }

    final start = trimmed.indexOf('{');
    final end = trimmed.lastIndexOf('}');
    if (start >= 0 && end > start) {
      try {
        final decoded = jsonDecode(trimmed.substring(start, end + 1));
        if (decoded is Map<String, dynamic>) return decoded;
      } catch (_) {}
    }

    // Fallback: treat whole reply as overview-only markdown source.
    return {
      'overview': trimmed,
      'topics': <String>[],
      'decisions': <String>[],
      'action_items': <String>[],
      'risks': <String>[],
    };
  }

  List<String> _asStringList(Object? value) {
    if (value is! List) return const [];
    return value
        .map((item) => item.toString().trim())
        .where((item) => item.isNotEmpty)
        .toList();
  }
}
