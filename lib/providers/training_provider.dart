import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/training_session.dart';
import '../models/word_card.dart';
import '../services/training_question_factory.dart';

typedef SaveReview = Future<void> Function(String wordId, int quality);

/// Account-scoped local lessons. Server review failures remain visible and can
/// be retried without replaying the lesson or resending acknowledged reviews.
class TrainingProvider extends ChangeNotifier {
  TrainingProvider({
    required this.userId,
    required this.saveReview,
    DateTime Function()? now,
    TrainingQuestionFactory? factory,
  })  : _now = now ?? DateTime.now,
        _factory = factory ?? TrainingQuestionFactory();

  final String userId;
  final SaveReview saveReview;
  final DateTime Function() _now;
  final TrainingQuestionFactory _factory;
  SharedPreferences? _preferences;
  TrainingSession? active;
  final List<TrainingResult> history = [];
  final Map<String, TrainingQuestion> mistakes = {};
  final Map<String, int> pendingReviews = {};
  int sessionLength = 10;
  bool ready = false;
  bool busy = false;
  bool syncing = false;
  bool storageFailed = false;
  bool loadFailed = false;
  bool _disposed = false;
  String get _key => 'cinewords.training.v1.$userId';
  TrainingResult? get latest => history.isEmpty ? null : history.last;
  Iterable<TrainingResult> get _todayResults {
    final date = _date(_now());
    return history.where((r) => _date(r.completedAt) == date);
  }

  List<TrainingResult> get today => _todayResults.toList();
  int get todayCount => _todayResults.fold(0, (count, r) => count + r.total);
  int get todayXp => _todayResults.fold(0, (xp, r) => xp + r.xp);
  static const dailyGoal = 10;

  int get streak {
    final days = history.map((r) => _date(r.completedAt)).toSet();
    final now = _now();
    var day = DateTime(now.year, now.month, now.day);
    if (!days.contains(_date(day))) {
      day = DateTime(day.year, day.month, day.day - 1);
    }
    var count = 0;
    while (days.contains(_date(day))) {
      count++;
      day = DateTime(day.year, day.month, day.day - 1);
    }
    return count;
  }

  List<bool> get weekActivity {
    final now = _now();
    final days = history.map((r) => _date(r.completedAt)).toSet();
    return List.generate(
        7,
        (i) => days
            .contains(_date(DateTime(now.year, now.month, now.day - 6 + i))));
  }

  Future<void> load() async {
    loadFailed = false;
    try {
      _preferences = await SharedPreferences.getInstance();
      final raw = _preferences!.getString(_key);
      if (raw != null) {
        final json = jsonDecode(raw) as Map<String, dynamic>;
        final length = json['sessionLength'] as int;
        final loadedHistory = (json['history'] as List)
            .map((r) =>
                TrainingResult.fromJson(Map<String, dynamic>.from(r as Map)))
            .toList();
        final loadedMistakes = (json['mistakes'] as List)
            .map((q) =>
                TrainingQuestion.fromJson(Map<String, dynamic>.from(q as Map)))
            .toList();
        final loadedActive = json['active'] == null
            ? null
            : TrainingSession.fromJson(
                Map<String, dynamic>.from(json['active'] as Map));
        if (loadedActive != null &&
            (loadedActive.steps.isEmpty ||
                loadedActive.index < 0 ||
                loadedActive.index >= loadedActive.steps.length ||
                loadedActive.initialCount <= 0)) {
          throw const FormatException('Invalid training session');
        }
        final loadedPending =
            Map<String, int>.from(json['pendingReviews'] as Map);
        sessionLength = [5, 10, 15].contains(length) ? length : 10;
        history
          ..clear()
          ..addAll(loadedHistory);
        mistakes
          ..clear()
          ..addEntries(loadedMistakes.map((q) => MapEntry(q.id, q)));
        pendingReviews
          ..clear()
          ..addAll(loadedPending);
        active = loadedActive;
      }
    } catch (_) {
      // Preserve unreadable storage until the user explicitly resets it.
      loadFailed = true;
    }
    ready = true;
    _emit();
  }

  Future<void> resetLocalData() async {
    if (busy || syncing) return;
    try {
      _preferences ??= await SharedPreferences.getInstance();
      if (!await _preferences!.remove(_key)) {
        throw StateError('Could not reset training storage');
      }
    } catch (_) {
      storageFailed = true;
      _emit();
      return;
    }
    active = null;
    history.clear();
    mistakes.clear();
    pendingReviews.clear();
    loadFailed = false;
    await _persist();
  }

  Future<void> setLength(int length) async {
    if (busy || syncing || ![5, 10, 15].contains(length)) return;
    sessionLength = length;
    await _persist();
  }

  Future<bool> start(TrainingMode mode, List<WordCard> words) async {
    if (!ready || busy || syncing || active != null || loadFailed) return false;
    final ids = words.map((word) => word.id).toSet();
    mistakes.removeWhere(
        (id, _) => id.startsWith('word:') && !ids.contains(id.split(':')[1]));
    final questions = _factory.build(
        mode: mode,
        count: sessionLength,
        words: words,
        mistakes: mistakes.values.toList());
    if (questions.isEmpty) return false;
    active = TrainingSession(
      id: '${_now().microsecondsSinceEpoch}-${Random().nextInt(1 << 32)}',
      mode: mode,
      steps: questions.map(TrainingStep.new).toList(),
      startedAt: _now(),
      initialCount: questions.length,
    );
    await _persist();
    return true;
  }

  Future<void> useHint() async {
    if (active == null || active!.answered || busy) return;
    active!.hintUsed = true;
    await _persist();
  }

  Future<void> submit(String input, {int? flashcardQuality}) async {
    final session = active;
    if (session == null || session.answered || busy) return;
    final step = session.current;
    final question = step.question;
    if (question.kind == TrainingKind.flashcard &&
        ![1, 3, 4, 5].contains(flashcardQuality)) {
      return;
    }
    final correct = question.kind == TrainingKind.flashcard
        ? flashcardQuality! >= 3
        : question.accepts(input);
    final attempt = TrainingAttempt(
        questionId: question.id,
        correct: correct,
        hinted: session.hintUsed,
        retry: step.isRetry,
        input: input);
    session.attempts.add(attempt);
    if (attempt.independent) {
      mistakes.remove(question.id);
    } else {
      mistakes[question.id] = question;
      // Exactly one delayed retry per original item, keeping sessions bounded.
      if (!step.isRetry) {
        session.steps.insert(min(session.index + 4, session.steps.length),
            TrainingStep(question, isRetry: true));
      }
    }
    final wordId = question.reviewWordId;
    if (wordId != null) {
      final grade = !correct
          ? 1
          : session.hintUsed
              ? 3
              : flashcardQuality ?? 4;
      session.reviewGrades[wordId] =
          min(session.reviewGrades[wordId] ?? 5, grade);
    }
    await _persist();
  }

  Future<TrainingResult?> next() async {
    final session = active;
    if (session == null || !session.answered || busy) return null;
    if (session.index + 1 < session.steps.length) {
      session.index++;
      session.hintUsed = false;
      await _persist();
      return null;
    }
    final result = TrainingResult(
      id: session.id,
      mode: session.mode,
      completedAt: _now(),
      total: session.initialCount,
      correct: session.firstCorrect,
      recovered: session.attempts.where((a) => a.retry && a.independent).length,
      xp: session.xp,
    );
    history.add(result);
    // Keep compact lesson history; an active lesson and pending reviews are
    // never removed by this retention limit.
    if (history.length > 2000) history.removeRange(0, history.length - 2000);
    for (final entry in session.reviewGrades.entries) {
      pendingReviews[entry.key] =
          min(pendingReviews[entry.key] ?? 5, entry.value);
    }
    active = null;
    await _persist();
    return result;
  }

  Future<void> discard() async {
    if (busy) return;
    active = null;
    await _persist();
  }

  Future<void> syncReviews() async {
    if (syncing || pendingReviews.isEmpty || loadFailed) return;
    syncing = true;
    _emit();
    try {
      for (final entry in pendingReviews.entries.toList()) {
        await saveReview(entry.key, entry.value)
            .timeout(const Duration(seconds: 12));
        pendingReviews.remove(entry.key);
        await _persist();
      }
    } catch (_) {
      // Unacknowledged reviews stay in the local outbox for an explicit retry.
    } finally {
      syncing = false;
      _emit();
    }
  }

  Future<void> retrySave() async {
    if (!busy) await _persist();
  }

  Future<void> _persist() async {
    busy = true;
    _emit();
    try {
      if (loadFailed) throw StateError('Storage must be recovered first');
      _preferences ??= await SharedPreferences.getInstance();
      final saved = await _preferences!.setString(
          _key,
          jsonEncode({
            'sessionLength': sessionLength,
            'active': active?.toJson(),
            'history': history.map((r) => r.toJson()).toList(),
            'mistakes': mistakes.values.map((q) => q.toJson()).toList(),
            'pendingReviews': pendingReviews,
          }));
      storageFailed = !saved;
    } catch (_) {
      storageFailed = true;
    } finally {
      busy = false;
      _emit();
    }
  }

  void _emit() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  static String _date(DateTime date) =>
      '${date.year}-${date.month}-${date.day}';
}
