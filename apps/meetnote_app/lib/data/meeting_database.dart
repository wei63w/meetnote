import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

class MeetingDatabase {
  MeetingDatabase._();
  static final MeetingDatabase instance = MeetingDatabase._();

  Database? _db;

  Future<Database> get database async {
    final existing = _db;
    if (existing != null) return existing;
    final opened = await _open();
    _db = opened;
    return opened;
  }

  Future<Database> _open() async {
    final dir = await getApplicationDocumentsDirectory();
    final dbPath = p.join(dir.path, 'meetnote.db');
    return openDatabase(
      dbPath,
      version: 4,
      onCreate: (db, version) async {
        await _createV1(db);
        await _createV2(db);
        await _createV3(db);
        await _createV4(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await _createV2(db);
        }
        if (oldVersion < 3) {
          await _createV3(db);
        }
        if (oldVersion < 4) {
          await _createV4(db);
        }
      },
    );
  }

  Future<void> _createV1(Database db) async {
    await db.execute('''
      CREATE TABLE meetings (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        started_at TEXT NOT NULL,
        duration_ms INTEGER NOT NULL,
        status TEXT NOT NULL,
        audio_path TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX idx_meetings_started_at ON meetings(started_at DESC)',
    );
  }

  Future<void> _createV2(Database db) async {
    await db.execute('''
      CREATE TABLE speakers (
        id TEXT PRIMARY KEY,
        meeting_id TEXT NOT NULL,
        label TEXT NOT NULL,
        display_name TEXT,
        color TEXT,
        FOREIGN KEY(meeting_id) REFERENCES meetings(id) ON DELETE CASCADE
      )
    ''');
    await db.execute('''
      CREATE TABLE segments (
        id TEXT PRIMARY KEY,
        meeting_id TEXT NOT NULL,
        speaker_id TEXT NOT NULL,
        start_ms INTEGER NOT NULL,
        end_ms INTEGER NOT NULL,
        text TEXT NOT NULL,
        FOREIGN KEY(meeting_id) REFERENCES meetings(id) ON DELETE CASCADE
      )
    ''');
    await db.execute(
      'CREATE INDEX idx_speakers_meeting ON speakers(meeting_id)',
    );
    await db.execute(
      'CREATE INDEX idx_segments_meeting ON segments(meeting_id, start_ms)',
    );
  }

  Future<void> _createV3(Database db) async {
    await db.execute('''
      CREATE TABLE summaries (
        meeting_id TEXT PRIMARY KEY,
        overview TEXT NOT NULL,
        topics_json TEXT NOT NULL,
        decisions_json TEXT NOT NULL,
        action_items_json TEXT NOT NULL,
        risks_json TEXT NOT NULL,
        markdown TEXT NOT NULL,
        model TEXT,
        generated_at TEXT,
        updated_at TEXT NOT NULL,
        FOREIGN KEY(meeting_id) REFERENCES meetings(id) ON DELETE CASCADE
      )
    ''');
  }

  Future<void> _createV4(Database db) async {
    // Additive columns for whole-meeting sync (P1).
    final info = await db.rawQuery('PRAGMA table_info(meetings)');
    final columns = info.map((row) => row['name'] as String).toSet();
    if (!columns.contains('language')) {
      await db.execute(
        "ALTER TABLE meetings ADD COLUMN language TEXT NOT NULL DEFAULT 'zh'",
      );
    }
    if (!columns.contains('version')) {
      await db.execute(
        'ALTER TABLE meetings ADD COLUMN version INTEGER NOT NULL DEFAULT 1',
      );
    }
    if (!columns.contains('deleted_at')) {
      await db.execute('ALTER TABLE meetings ADD COLUMN deleted_at TEXT');
    }
  }
}
