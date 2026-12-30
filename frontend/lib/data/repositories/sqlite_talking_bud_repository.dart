import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../database/app_database.dart';
import 'talking_bud_repository.dart';

/// SQLite implementation of [TalkingBudRepository].
class SqliteTalkingBudRepository implements TalkingBudRepository {
  SqliteTalkingBudRepository({Future<Database> Function()? openDatabase})
    : _openDatabase = openDatabase ?? AppDatabase.open;

  final Future<Database> Function() _openDatabase;

  Future<Database> get _db => _openDatabase();

  @override
  Future<LearnerRecord?> getFirstLearner() async {
    final db = await _db;
    final rows = await db.query(
      'learners',
      orderBy: 'created_at ASC',
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return _learnerFromRow(rows.first);
  }

  @override
  Future<LearnerRecord?> getLearner(String learnerId) async {
    final db = await _db;
    final rows = await db.query(
      'learners',
      where: 'id = ?',
      whereArgs: [learnerId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return _learnerFromRow(rows.first);
  }

  @override
  Future<void> saveLearner(LearnerRecord learner) async {
    final db = await _db;
    await db.insert('learners', {
      'id': learner.id,
      'name': learner.name,
      'native_language': learner.nativeLanguage,
      'target_language': learner.targetLanguage,
      'proficiency_level': learner.proficiencyLevel,
      'interests': jsonEncode(learner.interests),
      'feedback_preference': learner.feedbackPreference,
      'selected_avatar_id': learner.selectedAvatarId,
      'created_at': learner.createdAt.toUtc().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  @override
  Future<void> deleteAllData() async {
    final db = await _db;
    await db.delete('learners');
  }

  @override
  Future<ProgressAggregateRecord?> getProgress(String learnerId) async {
    final db = await _db;
    final rows = await db.query(
      'progress_aggregates',
      where: 'learner_id = ?',
      whereArgs: [learnerId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return _progressFromRow(rows.first);
  }

  @override
  Future<void> saveProgress(ProgressAggregateRecord progress) async {
    final db = await _db;
    await db.insert('progress_aggregates', {
      'learner_id': progress.learnerId,
      'activity_measures': jsonEncode(progress.activityMeasures),
      'recurring_pattern_summary': jsonEncode(progress.recurringPatternSummary),
      'strength_summary': progress.strengthSummary,
      'suggested_focus': progress.suggestedFocus,
      'updated_at': progress.updatedAt.toUtc().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  @override
  Future<List<ConversationSessionRecord>> listSessions(String learnerId) async {
    final db = await _db;
    final rows = await db.query(
      'conversation_sessions',
      where: 'learner_id = ?',
      whereArgs: [learnerId],
      orderBy: 'started_at DESC',
    );
    return rows.map(_sessionFromRow).toList();
  }

  @override
  Future<List<ConversationSessionRecord>> listActiveSessions(
    String learnerId,
  ) async {
    final db = await _db;
    final rows = await db.query(
      'conversation_sessions',
      where: 'learner_id = ? AND status = ?',
      whereArgs: [learnerId, 'active'],
      orderBy: 'started_at DESC',
    );
    return rows.map(_sessionFromRow).toList();
  }

  @override
  Future<ConversationSessionRecord?> getSession(String sessionId) async {
    final db = await _db;
    final rows = await db.query(
      'conversation_sessions',
      where: 'id = ?',
      whereArgs: [sessionId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return _sessionFromRow(rows.first);
  }

  @override
  Future<void> saveSession(ConversationSessionRecord session) async {
    final db = await _db;
    await db.insert('conversation_sessions', {
      'id': session.id,
      'learner_id': session.learnerId,
      'title': session.title,
      'started_at': session.startedAt.toUtc().toIso8601String(),
      'ended_at': session.endedAt?.toUtc().toIso8601String(),
      'duration_seconds': session.durationSeconds,
      'status': session.status,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  @override
  Future<void> deleteSession(String sessionId) async {
    final db = await _db;
    await db.delete(
      'conversation_sessions',
      where: 'id = ?',
      whereArgs: [sessionId],
    );
  }

  @override
  Future<List<CoachingMomentRecord>> listCoachingMoments(
    String sessionId,
  ) async {
    final db = await _db;
    final rows = await db.query(
      'coaching_moments',
      where: 'session_id = ?',
      whereArgs: [sessionId],
      orderBy: 'shown_at ASC',
    );
    return rows.map(_momentFromRow).toList();
  }

  @override
  Future<CoachingMomentRecord?> getCoachingMoment(String momentId) async {
    final db = await _db;
    final rows = await db.query(
      'coaching_moments',
      where: 'id = ?',
      whereArgs: [momentId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return _momentFromRow(rows.first);
  }

  @override
  Future<void> saveCoachingMoment(CoachingMomentRecord moment) async {
    final db = await _db;
    await db.insert('coaching_moments', {
      'id': moment.id,
      'session_id': moment.sessionId,
      'feedback_area': moment.feedbackArea,
      'guidance_type': moment.guidanceType,
      'guidance_summary': moment.guidanceSummary,
      'original_text': moment.originalText,
      'suggested_text': moment.suggestedText,
      'learner_level_context': moment.learnerLevelContext,
      'shown_at': moment.shownAt.toUtc().toIso8601String(),
      'learner_feedback_status': moment.learnerFeedbackStatus,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  @override
  Future<ConversationRecapRecord?> getRecapBySession(String sessionId) async {
    final db = await _db;
    final rows = await db.query(
      'conversation_recaps',
      where: 'session_id = ?',
      whereArgs: [sessionId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return _recapFromRow(rows.first);
  }

  @override
  Future<void> saveRecap(ConversationRecapRecord recap) async {
    final db = await _db;
    await db.insert('conversation_recaps', {
      'id': recap.id,
      'session_id': recap.sessionId,
      'selected_improvement_summaries': jsonEncode(
        recap.selectedImprovementSummaries,
      ),
      'positive_observation': recap.positiveObservation,
      'next_focus': recap.nextFocus,
      'is_flagged': recap.isFlagged ? 1 : 0,
      'created_at': recap.createdAt.toUtc().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  LearnerRecord _learnerFromRow(Map<String, Object?> row) {
    final interestsJson = jsonDecode(row['interests'] as String) as List;
    return LearnerRecord(
      id: row['id'] as String,
      name: row['name'] as String,
      nativeLanguage: row['native_language'] as String,
      targetLanguage: row['target_language'] as String,
      proficiencyLevel: row['proficiency_level'] as String,
      interests: interestsJson.map((e) => e.toString()).toList(),
      feedbackPreference: row['feedback_preference'] as String,
      selectedAvatarId: row['selected_avatar_id'] as String,
      createdAt: DateTime.parse(row['created_at'] as String),
    );
  }

  ProgressAggregateRecord _progressFromRow(Map<String, Object?> row) {
    final rawMeasures =
        jsonDecode(row['activity_measures'] as String) as Map<String, dynamic>;
    final rawPatterns =
        jsonDecode(row['recurring_pattern_summary'] as String) as List;
    return ProgressAggregateRecord(
      learnerId: row['learner_id'] as String,
      activityMeasures: rawMeasures.map(
        (key, value) => MapEntry(key, (value as num).toInt()),
      ),
      recurringPatternSummary: rawPatterns
          .whereType<Map<String, dynamic>>()
          .toList(),
      strengthSummary: row['strength_summary'] as String,
      suggestedFocus: row['suggested_focus'] as String,
      updatedAt: DateTime.parse(row['updated_at'] as String),
    );
  }

  ConversationSessionRecord _sessionFromRow(Map<String, Object?> row) {
    final endedAtStr = row['ended_at'] as String?;
    return ConversationSessionRecord(
      id: row['id'] as String,
      learnerId: row['learner_id'] as String,
      title: row['title'] as String?,
      startedAt: DateTime.parse(row['started_at'] as String),
      endedAt: endedAtStr != null ? DateTime.parse(endedAtStr) : null,
      durationSeconds: (row['duration_seconds'] as num).toInt(),
      status: row['status'] as String,
    );
  }

  CoachingMomentRecord _momentFromRow(Map<String, Object?> row) {
    return CoachingMomentRecord(
      id: row['id'] as String,
      sessionId: row['session_id'] as String,
      feedbackArea: row['feedback_area'] as String,
      guidanceType: row['guidance_type'] as String,
      guidanceSummary: row['guidance_summary'] as String,
      originalText: (row['original_text'] as String?) ?? '',
      suggestedText: (row['suggested_text'] as String?) ?? '',
      learnerLevelContext: row['learner_level_context'] as String,
      shownAt: DateTime.parse(row['shown_at'] as String),
      learnerFeedbackStatus: row['learner_feedback_status'] as String,
    );
  }

  ConversationRecapRecord _recapFromRow(Map<String, Object?> row) {
    final improvements =
        jsonDecode(row['selected_improvement_summaries'] as String) as List;
    return ConversationRecapRecord(
      id: row['id'] as String,
      sessionId: row['session_id'] as String,
      selectedImprovementSummaries: improvements
          .map((e) => e.toString())
          .toList(),
      positiveObservation: row['positive_observation'] as String,
      nextFocus: row['next_focus'] as String,
      isFlagged: (row['is_flagged'] as num?) == 1,
      createdAt: DateTime.parse(row['created_at'] as String),
    );
  }
}
