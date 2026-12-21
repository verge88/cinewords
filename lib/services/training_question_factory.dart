import 'dart:math';

import '../models/training_session.dart';
import '../models/word_card.dart';
import 'exercise_data.dart';

class TrainingQuestionFactory {
  TrainingQuestionFactory({Random? random}) : _random = random ?? Random();
  final Random _random;

  List<TrainingQuestion> build({
    required TrainingMode mode,
    required int count,
    required List<WordCard> words,
    required List<TrainingQuestion> mistakes,
  }) {
    if (mode == TrainingMode.grammar) {
      return (_grammar()..shuffle(_random)).take(count).toList();
    }
    final personal = words
        .where((w) =>
            w.word.trim().isNotEmpty &&
            (w.translation?.trim().isNotEmpty ?? false))
        .toList()
      ..shuffle(_random);
    // Only daily and mistake sessions use saved exercises. Refresh them
    // against current vocabulary so deleted words disappear.
    final refreshedMistakes = <TrainingQuestion>[];
    if ((mode == TrainingMode.daily || mode == TrainingMode.mistakes) &&
        mistakes.isNotEmpty) {
      final byId = {for (final word in personal) word.id: word};
      for (final question in mistakes) {
        if (!question.id.startsWith('word:')) {
          refreshedMistakes.add(question);
          continue;
        }
        final word = byId[question.id.split(':')[1]];
        if (word != null) {
          refreshedMistakes.add(_word(word, question.kind, personal));
        }
      }
    }
    if (mode == TrainingMode.mistakes) {
      return (refreshedMistakes..shuffle(_random)).take(count).toList();
    }
    // Stable sort within priority bands: overdue -> new -> extra practice.
    int priority(WordCard w) => w.isDueForReview
        ? 0
        : w.status == 'new'
            ? 1
            : 2;
    personal.sort((a, b) {
      final p = priority(a).compareTo(priority(b));
      if (p != 0) return p;
      return priority(a) == 0 ? a.nextReviewAt.compareTo(b.nextReviewAt) : 0;
    });
    if (mode == TrainingMode.review) {
      return personal
          .where((w) => w.isDueForReview)
          .take(count)
          .map((w) => _word(w, TrainingKind.flashcard, personal))
          .toList();
    }
    final listening = _listening()..shuffle(_random);

    if (mode == TrainingMode.listening) {
      return [
        ...personal
            .take(count ~/ 2)
            .map((w) => _word(w, TrainingKind.listening, personal)),
        ...listening,
      ].take(count).toList()
        ..shuffle(_random);
    }

    final grammar = _grammar()..shuffle(_random);
    // Reserve room for context and listening, even with a large vocabulary.
    final result = <TrainingQuestion>[];
    final recentMistakes = List<TrainingQuestion>.of(refreshedMistakes)
      ..shuffle(_random);
    result.addAll(recentMistakes.take(min(2, count ~/ 3)));
    final kinds = [
      TrainingKind.typing,
      TrainingKind.choice,
      TrainingKind.listening
    ];
    for (var i = 0; i < min(personal.length, count ~/ 2); i++) {
      final q = _word(personal[i], kinds[i % kinds.length], personal);
      if (!result.any((existing) => existing.id == q.id)) result.add(q);
    }
    for (var i = 0; result.length < count && i < grammar.length; i++) {
      final q = i.isEven && i ~/ 2 < listening.length
          ? listening[i ~/ 2]
          : grammar[i];
      if (!result.any((existing) => existing.id == q.id)) result.add(q);
    }
    return result.take(count).toList()..shuffle(_random);
  }

  TrainingQuestion _word(
      WordCard word, TrainingKind kind, List<WordCard> pool) {
    final translation = word.translation!.trim();
    List<String> choices = const [];
    if (kind == TrainingKind.choice) {
      final answer = normalizeAnswer(translation);
      final translations = pool.map((w) => w.translation!.trim()).toList()
        ..shuffle(_random);
      final options = <String, String>{};
      for (final text in translations) {
        final key = normalizeAnswer(text);
        if (key != answer) options[key] = text;
      }
      if (options.length < 2) {
        kind = TrainingKind.typing;
      } else {
        choices = [...options.values.take(3), translation]..shuffle(_random);
      }
    }
    return TrainingQuestion(
      id: 'word:${word.id}:${kind.name}',
      kind: kind,
      prompt: kind == TrainingKind.typing ? translation : word.word,
      answer: kind == TrainingKind.choice || kind == TrainingKind.flashcard
          ? translation
          : word.word,
      options: choices,
      context: word.contextSentence ?? '',
      explanation: '${word.word} — $translation',
      reviewWordId: word.isDueForReview ? word.id : null,
    );
  }

  List<TrainingQuestion> _grammar() => [
        for (var i = 0; i < ExerciseData.clozeItems.length; i++)
          TrainingQuestion(
            id: 'cloze:$i',
            kind: TrainingKind.choice,
            prompt: ExerciseData.clozeItems[i].sentence,
            answer: ExerciseData
                .clozeItems[i].options[ExerciseData.clozeItems[i].correctIndex],
            options: List<String>.of(ExerciseData.clozeItems[i].options)
              ..shuffle(_random),
            explanation: _clozeExplanations[i],
          ),
        for (var i = 0; i < ExerciseData.tenseItems.length; i++)
          TrainingQuestion(
            id: 'tense:$i',
            kind: TrainingKind.typing,
            prompt:
                '${ExerciseData.tenseItems[i].to}\n${ExerciseData.tenseItems[i].base}',
            answer: ExerciseData.tenseItems[i].answers.first,
            alternatives: ExerciseData.tenseItems[i].answers.skip(1).toList(),
            explanation: '${ExerciseData.tenseItems[i].from} → '
                '${ExerciseData.tenseItems[i].to}',
          ),
        for (var i = 0; i < ExerciseData.sentenceBank.length; i++)
          TrainingQuestion(
            id: 'sentence:$i',
            kind: TrainingKind.sentence,
            prompt: '',
            answer: ExerciseData.sentenceBank[i],
            options: ExerciseData.sentenceBank[i].split(' ')..shuffle(_random),
          ),
      ];

  List<TrainingQuestion> _listening() => [
        for (var i = 0; i < ExerciseData.minimalPairs.length; i++) _pair(i),
        for (var i = 0; i < ExerciseData.shadowPhrases.length; i++)
          TrainingQuestion(
            id: 'listen:phrase:$i',
            kind: TrainingKind.listening,
            prompt: ExerciseData.shadowPhrases[i],
            answer: ExerciseData.shadowPhrases[i],
          ),
      ];

  TrainingQuestion _pair(int i) {
    final pair = ExerciseData.minimalPairs[i];
    final target = _random.nextBool() ? pair.a : pair.b;
    return TrainingQuestion(
      id: 'listen:pair:$i:$target',
      kind: TrainingKind.listening,
      prompt: target,
      answer: target,
      options: [pair.a, pair.b]..shuffle(_random),
      explanation: '${pair.a} / ${pair.b} · ${pair.contrast}',
    );
  }

  static const _clozeExplanations = [
    'Present Simple: he / she / it → verb + s. She goes.',
    'Last night → Past Simple. Watch → watched.',
    'Present Perfect: have / has + past participle. Have lived.',
    'Many books → plural → there are.',
    'First conditional: if + Present Simple, will + verb.',
    'Superlative: good → better → the best.',
    'Look forward to + verb-ing. To is a preposition here.',
    'Present Perfect: she has + past participle. Has been.',
    'Could + base form: could you help?',
    'Which refers to a thing: the book which I read.',
  ];
}
