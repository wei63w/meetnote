import 'dart:io';

import 'package:sqflite/sqflite.dart';

import '../models/meeting.dart';
import 'meeting_database.dart';

class MeetingRepository {
  MeetingRepository({MeetingDatabase? database})
      : _database = database ?? MeetingDatabase.instance;

  final MeetingDatabase _database;

  Future<List<Meeting>> listMeetings({String query = ''}) async {
    final db = await _database.database;
    final rows = query.trim().isEmpty
        ? await db.query('meetings', orderBy: 'started_at DESC')
        : await db.query(
            'meetings',
            where: 'title LIKE ?',
            whereArgs: ['%${query.trim()}%'],
            orderBy: 'started_at DESC',
          );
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

  Future<void> delete(Meeting meeting) async {
    final db = await _database.database;
    await db.delete('meetings', where: 'id = ?', whereArgs: [meeting.id]);
    final file = File(meeting.audioPath);
    if (await file.exists()) {
      await file.delete();
    }
  }
}
