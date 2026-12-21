import 'dart:convert';
import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cinewords/models/training_session.dart';
import 'package:cinewords/models/word_card.dart';
import 'package:cinewords/providers/training_provider.dart';
import 'package:cinewords/providers/vocabulary_provider.dart';
import 'package:cinewords/services/training_question_factory.dart';

WordCard word(String id,
        {String? translation = 'перевод',
        String status = 'review',
        int dueDays = -1}) =>
    WordCard(
      id: id,
      userId: 'user',
      word: 'word$id',
      translation: translation,
      nextReviewAt: DateTime.now().add(Duration(days: dueDays)),
      status: status,
    );

TrainingProvider store(
        {String user = 'user', SaveReview? save, DateTime Function()? now}) =>
    TrainingProvider(
      userId: user,
      saveReview: save ?? (_, __) async {},
      now: now,
      factory: TrainingQuestionFactory(random: Random(7)),
    );

Future<TrainingResult> finish(TrainingProvider training,
    {bool wrong = false}) async {
  TrainingResult? result;
  while (training.active != null) {
    final q = training.active!.current.question;
    if (!training.active!.answered) {
      await training.submit(wrong ? 'incorrect' : q.answer,
          flashcardQuality:
              q.kind == TrainingKind.flashcard ? (wrong ? 1 : 4) : null);
    }
    result = await training.next();
  }
  return result!;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('vocabulary groups preserve ordering and separate review counts', () {
    final cards = [
      for (final status in [
        'review',
        'learning',
        'new',
        'review',
        'mastered',
        'unknown'
      ])
        word(status, status: status),
    ];
    final groups = VocabularyGroups(cards);
    expect(groups.all, cards);
    expect(groups.learning, [cards[0], cards[1], cards[3]]);
    expect(groups.learningCount, 1);
    expect(groups.reviewCount, 2);
    expect(groups.fresh, [cards[2]]);
    expect(groups.mastered, [cards[4]]);
  });
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('answers accept punctuation, spacing, case and supported alternatives',
      () {
    const q = TrainingQuestion(
        id: 'q',
        kind: TrainingKind.typing,
        prompt: '',
        answer: 'He will work at a bank.',
        alternatives: ["He'll work at a bank."]);
    expect(q.accepts('  HE  WILL work at a bank! '), isTrue);
    expect(q.accepts('He’ll work at a bank'), isTrue);
    expect(q.accepts('He works at a bank'), isFalse);
    expect(q.accepts('He will work at bank'), isFalse);
  });

  test(
      'review includes due mastered words and excludes future or untranslated cards',
      () {
    final factory = TrainingQuestionFactory(random: Random(1));
    final questions =
        factory.build(mode: TrainingMode.review, count: 15, words: [
      word('later', dueDays: 5),
      word('due'),
      word('old', dueDays: -7),
      word('mastered', status: 'mastered'),
      word('empty', translation: ''),
      word('missing', translation: null),
    ], mistakes: []);
    expect(questions.map((q) => q.reviewWordId), ['old', 'due', 'mastered']);
    expect(questions.every((q) => q.kind == TrainingKind.flashcard), isTrue);
  });

  test('daily lesson is bounded, mixed and playable with an empty vocabulary',
      () {
    final questions = TrainingQuestionFactory(random: Random(1))
        .build(mode: TrainingMode.daily, count: 15, words: [], mistakes: []);
    expect(questions.length, 15);
    expect(questions.map((q) => q.id).toSet().length, 15);
    expect(questions.any((q) => q.kind == TrainingKind.listening), isTrue);
    expect(questions.any((q) => q.kind != TrainingKind.listening), isTrue);
    expect(questions.every((q) => q.accepts(q.answer)), isTrue);
  });

  test(
      'personal quiz avoids ambiguous duplicate translations and one-answer quizzes',
      () {
    final questions = TrainingQuestionFactory(random: Random(1)).build(
        mode: TrainingMode.daily,
        count: 10,
        words: [word('a'), word('b'), word('c')],
        mistakes: []);
    expect(questions.where((q) => q.id.startsWith('word:')).length, 3);
    expect(
        questions
            .where((q) => q.id.startsWith('word:'))
            .any((q) => q.kind == TrainingKind.choice),
        isFalse);
  });

  test('daily lesson does not duplicate a saved grammar mistake', () {
    final factory = TrainingQuestionFactory(random: Random(2));
    final mistakes = factory
        .build(mode: TrainingMode.grammar, count: 15, words: [], mistakes: []);
    for (var i = 0; i < 20; i++) {
      final questions = factory.build(
          mode: TrainingMode.daily, count: 15, words: [], mistakes: mistakes);
      expect(questions.map((q) => q.id).toSet().length, questions.length);
    }
  });

  test('mistake review refreshes due eligibility and omits deleted vocabulary',
      () {
    final factory = TrainingQuestionFactory();
    final questions = factory.build(
        mode: TrainingMode.review,
        count: 10,
        words: [word('a'), word('b')],
        mistakes: []);
    final retry = factory.build(
        mode: TrainingMode.mistakes,
        count: 10,
        words: [word('a', dueDays: 5)],
        mistakes: questions);
    expect(retry.length, 1);
    expect(retry.single.reviewWordId, isNull);
  });

  test(
      'wrong answer has one delayed retry and does not inflate first-pass accuracy',
      () async {
    final training = store();
    await training.load();
    await training.setLength(5);
    await training.start(TrainingMode.grammar, []);
    final id = training.active!.current.question.id;
    await training.submit('incorrect');
    await training.submit(training.active!.current.question.answer);
    expect(training.active!.attempts.length, 1);
    expect(training.active!.steps.length, 6);
    expect(training.active!.steps[4].isRetry, isTrue);
    expect(training.mistakes.containsKey(id), isTrue);
    final result = await finish(training);
    expect(result.total, 5);
    expect(result.accuracy, 80);
    expect(result.recovered, 1);
    expect(result.xp, 45);
    expect(training.mistakes.containsKey(id), isFalse);
    expect(training.todayCount, 5);
  });

  test('hints remain assisted after restart and schedule a retry', () async {
    final training = store();
    await training.load();
    await training.start(TrainingMode.grammar, []);
    await training.useHint();
    final restored = store();
    await restored.load();
    expect(restored.active!.hintUsed, isTrue);
    await restored.submit(restored.active!.current.question.answer);
    expect(restored.active!.firstCorrect, 0);
    expect(restored.active!.xp, 5);
    expect(restored.active!.steps.length, 11);
  });

  test('session, answer feedback and retry queue survive a restart', () async {
    final training = store();
    await training.load();
    await training.start(TrainingMode.grammar, []);
    await training.submit('incorrect');
    final snapshot = jsonEncode(training.active!.toJson());
    final restored = store();
    await restored.load();
    expect(jsonEncode(restored.active!.toJson()), snapshot);
    expect(restored.active!.answered, isTrue);
    await restored.next();
    expect(restored.active!.index, 1);
    expect(restored.active!.answered, isFalse);
  });

  test('all-wrong lessons finish after at most two attempts per item',
      () async {
    final training = store();
    await training.load();
    await training.setLength(5);
    await training.start(TrainingMode.grammar, []);
    final result = await finish(training, wrong: true);
    expect(result.accuracy, 0);
    expect(result.xp, 0);
    expect(result.recovered, 0);
    expect(training.mistakes.length, 5);
    expect(training.history.length, 1);
    expect(await training.next(), isNull);
    expect(training.history.length, 1);
  });

  test('failed sync survives restart; acknowledged reviews are not resent',
      () async {
    final calls = <String>[];
    var offline = true;
    Future<void> save(String id, int grade) async {
      if (id == 'b' && offline) throw StateError('offline');
      calls.add(id);
    }

    final training = store(save: save);
    await training.load();
    await training
        .start(TrainingMode.review, [word('a', dueDays: -2), word('b')]);
    await finish(training);
    await training.syncReviews();
    expect(calls, ['a']);
    expect(training.pendingReviews.keys, ['b']);
    final restored = store(save: save);
    await restored.load();
    expect(restored.pendingReviews.keys, ['b']);
    offline = false;
    await restored.syncReviews();
    await restored.syncReviews();
    expect(calls, ['a', 'b']);
    expect(restored.pendingReviews, isEmpty);
  });

  test('SRS uses worst grade once per word even after a successful retry',
      () async {
    final grades = <int>[];
    final training = store(save: (_, quality) async {
      grades.add(quality);
    });
    await training.load();
    await training.start(TrainingMode.review, [word('a')]);
    await training.submit('', flashcardQuality: 1);
    await training.next();
    await training.submit('', flashcardQuality: 5);
    await training.next();
    await training.syncReviews();
    expect(grades, [1]);
  });

  test('accounts have independent history, lessons and mistake banks',
      () async {
    final a = store(user: 'a');
    await a.load();
    await a.start(TrainingMode.grammar, []);
    await a.submit('incorrect');
    final b = store(user: 'b');
    await b.load();
    expect(b.active, isNull);
    expect(b.mistakes, isEmpty);
    expect(b.history, isEmpty);
  });

  test('corrupt saved data is preserved and cannot be silently overwritten',
      () async {
    SharedPreferences.setMockInitialValues(
        {'cinewords.training.v1.user': '{broken'});
    final training = store();
    await training.load();
    expect(training.loadFailed, isTrue);
    expect(await training.start(TrainingMode.daily, []), isFalse);
    expect(
        (await SharedPreferences.getInstance())
            .getString('cinewords.training.v1.user'),
        '{broken');
    await training.resetLocalData();
    expect(await training.start(TrainingMode.daily, []), isTrue);
  });

  test(
      'streak allows yesterday, counts unique local dates and resets after gaps',
      () async {
    var now = DateTime(2026, 11, 2, 23, 55);
    final training = store(now: () => now);
    await training.load();
    await training.setLength(5);
    await training.start(TrainingMode.grammar, []);
    await finish(training);
    await training.start(TrainingMode.grammar, []);
    await finish(training);
    expect(training.streak, 1);
    now = DateTime(2026, 11, 3, 0, 10);
    expect(training.streak, 1);
    expect(training.todayCount, 0);
    await training.start(TrainingMode.grammar, []);
    await finish(training);
    expect(training.streak, 2);
    expect(training.weekActivity.where((active) => active).length, 2);
    now = DateTime(2026, 11, 5);
    expect(training.streak, 0);
  });
}
