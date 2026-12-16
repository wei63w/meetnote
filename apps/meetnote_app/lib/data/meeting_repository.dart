import 'dart:io';

import 'package:sqflite/sqflite.dart';

import '../models/meeting.dart';
import '../models/summary.dart';
import '../models/transcript.dart';
import 'meeting_database.dart';

class MeetingRepository {
  MeetingRepository({MeetingDatabase? database})
      : _database = database ?? MeetingDatabase.instance;

  final MeetingDatabase _database;

  Future<List<Meeting>> listMeetings({String query = ''}) async {
    final db = await _database.database;
    final rows = query.trim().isEmpty
        ? await db.query(
            'meetings',
            where: 'deleted_at IS NULL',
            orderBy: 'started_at DESC',
          )
        : await db.query(
            'meetings',
            where: 'deleted_at IS NULL AND title LIKE ?',
            whereArgs: ['%${query.trim()}%'],
            orderBy: 'started_at DESC',
          );
    return rows.map(Meeting.fromMap).toList();
  }

  Future<List<Meeting>> listMeetingsIncludingDeleted() async {
    final db = await _database.database;
    final rows = await db.query('meetings', orderBy: 'started_at DESC');
    return rows.map(Meeting.fromMap).toList();
  }

  Future<Meeting?> getMeeting(String id) async {
    final db = await _database.database;
    final rows = await db.query(
      'meetings',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Meeting.fromMap(rows.first);
  }

  Future<void> upsert(Meeting meeting) async {
    final db = await _database.database;
    await db.insert(
      'meetings',
      meeting.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<MeetingTranscript> getTranscript(String meetingId) async {
    final db = await _database.database;
    final speakerRows = await db.query(
      'speakers',
      where: 'meeting_id = ?',
      whereArgs: [meetingId],
      orderBy: 'label ASC',
    );
    final segmentRows = await db.query(
      'segments',
      where: 'meeting_id = ?',
      whereArgs: [meetingId],
      orderBy: 'start_ms ASC',
    );
    return MeetingTranscript(
      speakers: speakerRows.map(Speaker.fromMap).toList(),
      segments: segmentRows.map(Segment.fromMap).toList(),
    );
  }

  Future<void> saveTranscript(
    String meetingId,
    MeetingTranscript transcript,
  ) async {
    final db = await _database.database;
    await db.transaction((txn) async {
      await txn.delete(
        'segments',
        where: 'meeting_id = ?',
        whereArgs: [meetingId],
      );
      await txn.delete(
        'speakers',
        where: 'meeting_id = ?',
        whereArgs: [meetingId],
      );
      for (final speaker in transcript.speakers) {
        await txn.insert(
          'speakers',
          speaker.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      for (final segment in transcript.segments) {
        await txn.insert(
          'segments',
          segment.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    });
  }

  Future<void> renameSpeaker(Speaker speaker, String displayName) async {
    final db = await _database.database;
    await db.update(
      'speakers',
      {'display_name': displayName},
      where: 'id = ?',
      whereArgs: [speaker.id],
    );
  }

  Future<MeetingSummary?> getSummary(String meetingId) async {
    final db = await _database.database;
    final rows = await db.query(
      'summaries',
      where: 'meeting_id = ?',
      whereArgs: [meetingId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return MeetingSummary.fromMap(rows.first);
  }

  Future<void> saveSummary(MeetingSummary summary) async {
    final db = await _database.database;
    await db.insert(
      'summaries',
      summary.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> softDelete(Meeting meeting) async {
    final now = DateTime.now();
    final marked = meeting.copyWith(
      deletedAt: now,
      updatedAt: now,
      version: meeting.version + 1,
    );
    await upsert(marked);
    final file = File(meeting.audioPath);
    if (await file.exists()) {
      await file.delete();
    }
  }

  /// Hard delete local rows (used after sync has already marked deleted remotely).
  Future<void> delete(Meeting meeting) async {
    await softDelete(meeting);
  }

  Future<void> applyRemoteMeeting({
    required Meeting meeting,
    required MeetingTranscript transcript,
    MeetingSummary? summary,
  }) async {
    await upsert(meeting);
    if (meeting.deletedAt != null) {
      return;
    }
    await saveTranscript(meeting.id, transcript);
    if (summary != null) {
      await saveSummary(summary);
    }
  }
}
