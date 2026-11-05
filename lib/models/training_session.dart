enum TrainingMode { daily, review, mistakes, listening, grammar }

enum TrainingKind { choice, typing, listening, sentence, flashcard }

/// Content is stored with the session so a vocabulary refresh cannot change an
/// exercise halfway through a lesson. IDs remain stable across sessions.
class TrainingQuestion {
  const TrainingQuestion({
    required this.id,
    required this.kind,
    required this.prompt,
    required this.answer,
    this.options = const [],
    this.alternatives = const [],
    this.explanation = '',
    this.context = '',
    this.reviewWordId,
  });

  final String id;
  final TrainingKind kind;
  final String prompt;
  final String answer;
  final List<String> options;
  final List<String> alternatives;
  final String explanation;
  final String context;
  final String? reviewWordId;

  bool accepts(String value) => [answer, ...alternatives]
      .any((answer) => normalizeAnswer(answer) == normalizeAnswer(value));

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind.name,
        'prompt': prompt,
        'answer': answer,
        'options': options,
        'alternatives': alternatives,
        'explanation': explanation,
        'context': context,
        'reviewWordId': reviewWordId,
      };

  factory TrainingQuestion.fromJson(Map<String, dynamic> json) =>
      TrainingQuestion(
        id: json['id'] as String,
        kind: TrainingKind.values.byName(json['kind'] as String),
        prompt: json['prompt'] as String,
        answer: json['answer'] as String,
        options: List<String>.from(json['options'] as List),
        alternatives: List<String>.from(json['alternatives'] as List),
        explanation: json['explanation'] as String,
        context: json['context'] as String,
        reviewWordId: json['reviewWordId'] as String?,
      );
}

/// Ignore case, repeated spaces, curly apostrophes and sentence punctuation.
/// Keep internal punctuation: "well-being" and "well being" are distinct.
String normalizeAnswer(String value) => value
    .toLowerCase()
    .replaceAll(RegExp('[’‘]'), "'")
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim()
    .replaceAll(RegExp(r'[.!?,;:]+$'), '')
    .trim();

class TrainingStep {
  const TrainingStep(this.question, {this.isRetry = false});
  final TrainingQuestion question;
  final bool isRetry;

  Map<String, dynamic> toJson() => {
        'question': question.toJson(),
        'retry': isRetry,
      };

  factory TrainingStep.fromJson(Map<String, dynamic> json) => TrainingStep(
        TrainingQuestion.fromJson(
            Map<String, dynamic>.from(json['question'] as Map)),
        isRetry: json['retry'] as bool,
      );
}

class TrainingAttempt {
  const TrainingAttempt({
    required this.questionId,
    required this.correct,
    required this.hinted,
    required this.retry,
    required this.input,
  });
  final String questionId;
  final bool correct;
  final bool hinted;
  final bool retry;
  final String input;
  bool get independent => correct && !hinted;

  Map<String, dynamic> toJson() => {
        'id': questionId,
        'correct': correct,
        'hinted': hinted,
        'retry': retry,
        'input': input,
      };

  factory TrainingAttempt.fromJson(Map<String, dynamic> json) =>
      TrainingAttempt(
        questionId: json['id'] as String,
        correct: json['correct'] as bool,
        hinted: json['hinted'] as bool,
        retry: json['retry'] as bool,
        input: json['input'] as String,
      );
}

class TrainingSession {
  TrainingSession({
    required this.id,
    required this.mode,
    required this.steps,
    required this.startedAt,
    required this.initialCount,
    List<TrainingAttempt>? attempts,
    Map<String, int>? reviewGrades,
    this.index = 0,
    this.hintUsed = false,
  })  : attempts = attempts ?? [],
        reviewGrades = reviewGrades ?? {};

  final String id;
  final TrainingMode mode;
  final List<TrainingStep> steps;
  final DateTime startedAt;
  final int initialCount;
  final List<TrainingAttempt> attempts;
  final Map<String, int> reviewGrades;
  int index;
  bool hintUsed;

  TrainingStep get current => steps[index];
  bool get answered => attempts.length > index;
  TrainingAttempt? get feedback => answered ? attempts.last : null;
  int get firstCorrect =>
      attempts.where((a) => !a.retry && a.independent).length;
  int get accuracy => (100 * firstCorrect / initialCount).round();
  int get xp => attempts.fold(
      0, (xp, a) => xp + (a.correct ? (a.retry || a.hinted ? 5 : 10) : 0));

  Map<String, dynamic> toJson() => {
        'id': id,
        'mode': mode.name,
        'steps': steps.map((s) => s.toJson()).toList(),
        'startedAt': startedAt.toIso8601String(),
        'initialCount': initialCount,
        'attempts': attempts.map((a) => a.toJson()).toList(),
        'reviewGrades': reviewGrades,
        'index': index,
        'hintUsed': hintUsed,
      };

  factory TrainingSession.fromJson(Map<String, dynamic> json) =>
      TrainingSession(
        id: json['id'] as String,
        mode: TrainingMode.values.byName(json['mode'] as String),
        steps: (json['steps'] as List)
            .map((s) =>
                TrainingStep.fromJson(Map<String, dynamic>.from(s as Map)))
            .toList(),
        startedAt: DateTime.parse(json['startedAt'] as String),
        initialCount: json['initialCount'] as int,
        attempts: (json['attempts'] as List)
            .map((a) =>
                TrainingAttempt.fromJson(Map<String, dynamic>.from(a as Map)))
            .toList(),
        reviewGrades: Map<String, int>.from(json['reviewGrades'] as Map),
        index: json['index'] as int,
        hintUsed: json['hintUsed'] as bool,
      );
}

class TrainingResult {
  const TrainingResult({
    required this.id,
    required this.mode,
    required this.completedAt,
    required this.total,
    required this.correct,
    required this.recovered,
    required this.xp,
  });
  final String id;
  final TrainingMode mode;
  final DateTime completedAt;
  final int total;
  final int correct;
  final int recovered;
  final int xp;
  int get accuracy => (correct * 100 / total).round();

  Map<String, dynamic> toJson() => {
        'id': id,
        'mode': mode.name,
        'completedAt': completedAt.toIso8601String(),
        'total': total,
        'correct': correct,
        'recovered': recovered,
        'xp': xp,
      };

  factory TrainingResult.fromJson(Map<String, dynamic> json) => TrainingResult(
        id: json['id'] as String,
        mode: TrainingMode.values.byName(json['mode'] as String),
        completedAt: DateTime.parse(json['completedAt'] as String),
        total: json['total'] as int,
        correct: json['correct'] as int,
        recovered: json['recovered'] as int,
        xp: json['xp'] as int,
      );
}
