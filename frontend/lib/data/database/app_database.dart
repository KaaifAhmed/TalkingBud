import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// Local SQLite database storing ONLY the 5 derived SRS entities (NFR-07).
///
/// Raw audio and full conversation transcripts are strictly prohibited here;
/// they live exclusively in memory during an active session.
class AppDatabase {
  AppDatabase._();

  static const int schemaVersion = 1;
  static const String _dbName = 'talkingbud.db';

  static Database? _instance;
  static Future<Database>? _openingFuture;

  static Future<String> databasePath() async {
    final dbPath = await getDatabasesPath();
    return p.join(dbPath, _dbName);
  }

  static Future<Database> open() async {
    if (_instance != null && _instance!.isOpen) {
      return _instance!;
    }
    if (_openingFuture != null) {
      return _openingFuture!;
    }
    _openingFuture = () async {
      final fullPath = await databasePath();
      final db = await openDatabase(
        fullPath,
        version: schemaVersion,
        onConfigure: (db) async {
          await db.execute('PRAGMA foreign_keys = ON');
        },
        onCreate: (db, version) async {
          await _createSchemaV1(db);
        },
        onUpgrade: (db, oldVersion, newVersion) async {
          // Future schema migrations go here.
        },
      );
      _instance = db;
      return db;
    }();
    try {
      return await _openingFuture!;
    } finally {
      _openingFuture = null;
    }
  }

  /// Flushes WAL pages into the main database file before reading bytes.
  static Future<void> checkpointWal() async {
    final db = await open();
    try {
      await db.execute('PRAGMA wal_checkpoint(TRUNCATE)');
    } catch (_) {
      // Safe no-op when journal mode is not WAL.
    }
  }

  static Future<void> close() async {
    final db = _instance;
    _instance = null;
    if (db != null && db.isOpen) {
      await db.close();
    }
  }

  static Future<void> _createSchemaV1(Database db) async {
    await db.execute('''
      CREATE TABLE learners (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        native_language TEXT NOT NULL,
        target_language TEXT NOT NULL DEFAULT 'en',
        proficiency_level TEXT NOT NULL,
        interests TEXT NOT NULL,
        feedback_preference TEXT NOT NULL DEFAULT 'balanced',
        selected_avatar_id TEXT NOT NULL DEFAULT 'avatar_1',
        created_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE progress_aggregates (
        learner_id TEXT PRIMARY KEY,
        activity_measures TEXT NOT NULL,
        recurring_pattern_summary TEXT NOT NULL,
        strength_summary TEXT NOT NULL,
        suggested_focus TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        FOREIGN KEY (learner_id) REFERENCES learners(id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE conversation_sessions (
        id TEXT PRIMARY KEY,
        learner_id TEXT NOT NULL,
        title TEXT,
        started_at TEXT NOT NULL,
        ended_at TEXT,
        duration_seconds INTEGER NOT NULL DEFAULT 0,
        status TEXT NOT NULL DEFAULT 'active',
        FOREIGN KEY (learner_id) REFERENCES learners(id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE INDEX idx_sessions_learner_started
      ON conversation_sessions(learner_id, started_at DESC)
    ''');

    await db.execute('''
      CREATE TABLE coaching_moments (
        id TEXT PRIMARY KEY,
        session_id TEXT NOT NULL,
        feedback_area TEXT NOT NULL,
        guidance_type TEXT NOT NULL,
        guidance_summary TEXT NOT NULL,
        original_text TEXT NOT NULL DEFAULT '',
        suggested_text TEXT NOT NULL DEFAULT '',
        learner_level_context TEXT NOT NULL,
        shown_at TEXT NOT NULL,
        learner_feedback_status TEXT NOT NULL DEFAULT 'none',
        FOREIGN KEY (session_id) REFERENCES conversation_sessions(id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE INDEX idx_coaching_session
      ON coaching_moments(session_id)
    ''');

    await db.execute('''
      CREATE TABLE conversation_recaps (
        id TEXT PRIMARY KEY,
        session_id TEXT NOT NULL UNIQUE,
        selected_improvement_summaries TEXT NOT NULL,
        positive_observation TEXT NOT NULL,
        next_focus TEXT NOT NULL,
        is_flagged INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL,
        FOREIGN KEY (session_id) REFERENCES conversation_sessions(id) ON DELETE CASCADE
      )
    ''');
  }
}
