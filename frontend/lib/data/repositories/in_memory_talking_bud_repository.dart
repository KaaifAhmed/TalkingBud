import 'talking_bud_repository.dart';

/// In-memory implementation of [TalkingBudRepository] for fast offline tests.
class InMemoryTalkingBudRepository implements TalkingBudRepository {
  final Map<String, LearnerRecord> _learners = {};
  final Map<String, ProgressAggregateRecord> _progress = {};
  final Map<String, ConversationSessionRecord> _sessions = {};
  final Map<String, CoachingMomentRecord> _moments = {};
  final Map<String, ConversationRecapRecord> _recapsBySession = {};

  @override
  Future<LearnerRecord?> getFirstLearner() async {
    if (_learners.isEmpty) return null;
    final list = _learners.values.toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return list.first;
  }

  @override
  Future<LearnerRecord?> getLearner(String learnerId) async =>
      _learners[learnerId];

  @override
  Future<void> saveLearner(LearnerRecord learner) async {
    _learners[learner.id] = learner;
  }

  @override
  Future<void> deleteAllData() async {
    _learners.clear();
    _progress.clear();
    _sessions.clear();
    _moments.clear();
    _recapsBySession.clear();
  }

  @override
  Future<ProgressAggregateRecord?> getProgress(String learnerId) async =>
      _progress[learnerId];

  @override
  Future<void> saveProgress(ProgressAggregateRecord progress) async {
    _progress[progress.learnerId] = progress;
  }

  @override
  Future<List<ConversationSessionRecord>> listSessions(String learnerId) async {
    final list = _sessions.values
        .where((s) => s.learnerId == learnerId)
        .toList();
    list.sort((a, b) => b.startedAt.compareTo(a.startedAt));
    return list;
  }

  @override
  Future<List<ConversationSessionRecord>> listActiveSessions(
    String learnerId,
  ) async {
    final list = _sessions.values
        .where((s) => s.learnerId == learnerId && s.status == 'active')
        .toList();
    list.sort((a, b) => b.startedAt.compareTo(a.startedAt));
    return list;
  }

  @override
  Future<ConversationSessionRecord?> getSession(String sessionId) async =>
      _sessions[sessionId];

  @override
  Future<void> saveSession(ConversationSessionRecord session) async {
    _sessions[session.id] = session;
  }

  @override
  Future<void> deleteSession(String sessionId) async {
    _sessions.remove(sessionId);
    _moments.removeWhere((_, m) => m.sessionId == sessionId);
    _recapsBySession.remove(sessionId);
  }

  @override
  Future<List<CoachingMomentRecord>> listCoachingMoments(
    String sessionId,
  ) async {
    final list = _moments.values
        .where((m) => m.sessionId == sessionId)
        .toList();
    list.sort((a, b) => a.shownAt.compareTo(b.shownAt));
    return list;
  }

  @override
  Future<CoachingMomentRecord?> getCoachingMoment(String momentId) async =>
      _moments[momentId];

  @override
  Future<void> saveCoachingMoment(CoachingMomentRecord moment) async {
    _moments[moment.id] = moment;
  }

  @override
  Future<ConversationRecapRecord?> getRecapBySession(String sessionId) async =>
      _recapsBySession[sessionId];

  @override
  Future<void> saveRecap(ConversationRecapRecord recap) async {
    _recapsBySession[recap.sessionId] = recap;
  }
}
