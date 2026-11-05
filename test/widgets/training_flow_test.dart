import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cinewords/models/training_session.dart';
import 'package:cinewords/models/word_card.dart';
import 'package:cinewords/providers/training_provider.dart';
import 'package:cinewords/providers/vocabulary_provider.dart';
import 'package:cinewords/screens/exercises/exercises_hub_screen.dart';
import 'package:cinewords/screens/exercises/training_session_screen.dart';
import 'package:cinewords/services/training_question_factory.dart';

class _Vocabulary extends VocabularyProvider {
  @override
  Future<void> loadAll({bool silent = false}) async {}
}

class _Questions extends TrainingQuestionFactory {
  _Questions(this.questions);
  final List<TrainingQuestion> questions;
  @override
  List<TrainingQuestion> build(
          {required TrainingMode mode,
          required int count,
          required List<WordCard> words,
          required List<TrainingQuestion> mistakes}) =>
      questions;
}

const question = TrainingQuestion(
    id: 'cloze:test',
    kind: TrainingKind.choice,
    prompt: 'She ___ to school every day.',
    answer: 'goes',
    options: ['go', 'goes', 'going', 'went'],
    explanation: 'Present Simple: she goes.');

Future<TrainingProvider> createStore(
    {List<TrainingQuestion> questions = const [question],
    SaveReview? save}) async {
  final training = TrainingProvider(
      userId: 'test',
      saveReview: save ?? (_, __) async {},
      factory: _Questions(questions));
  await training.load();
  return training;
}

Widget app(TrainingProvider training,
        {Widget? home,
        double scale = 1,
        String locale = 'ru',
        bool dark = false}) =>
    ChangeNotifierProvider<VocabularyProvider>(
        create: (_) => _Vocabulary(),
        child: MaterialApp(
          locale: Locale(locale),
          supportedLocales: const [Locale('ru'), Locale('en')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate
          ],
          theme: ThemeData(
              useMaterial3: true,
              colorScheme: ColorScheme.fromSeed(
                  seedColor: const Color(0xff6750a4),
                  brightness: dark ? Brightness.dark : Brightness.light),
              fontFamily: 'Preview'),
          builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scale)),
              child: child!),
          home: RepaintBoundary(
              key: const ValueKey('preview'),
              child: home ?? ExercisesHubScreen(training: training)),
        ));

void resize(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> preview(WidgetTester tester, String name) async {
  if (!const bool.fromEnvironment('TRAINING_PREVIEWS')) return;
  await tester.runAsync(() async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const ValueKey('preview')));
    final image = await boundary.toImage(pixelRatio: 1.5);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final file = File('build/training_previews/$name.png');
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    // Real glyphs make exported previews useful; tests remain portable elsewhere.
    final font = File('C:/Windows/Fonts/arial.ttf');
    if (font.existsSync()) {
      final loader = FontLoader('Preview')
        ..addFont(Future.value(ByteData.sublistView(await font.readAsBytes())));
      await loader.load();
    }
    final icons = File(
        'C:/Users/niyaz/Documents/flutter_sdk/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    if (icons.existsSync()) {
      final loader = FontLoader('MaterialIcons')
        ..addFont(
            Future.value(ByteData.sublistView(await icons.readAsBytes())));
      await loader.load();
    }
  });
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('flutter_tts'), (_) async => 1);
  });

  testWidgets(
      'daily lesson completes, shows honest results and updates dashboard',
      (tester) async {
    resize(tester, const Size(390, 844));
    final training = await createStore();
    await tester.pumpWidget(app(training));
    await tester.pumpAndSettle();
    await preview(tester, 'dashboard-mobile');
    await tester.tap(find.text('Начать тренировку'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('go'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('training-continue')));
    await tester.pumpAndSettle();
    expect(find.text('Разберём ответ'), findsOneWidget);
    expect(training.active!.steps.length, 2);
    await tester.tap(find.text('Продолжить'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('goes'));
    await tester.pump();
    await tester.tap(find.text('Проверить'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Завершить'));
    await tester.pumpAndSettle();
    expect(find.text('Тренировка завершена'), findsOneWidget);
    expect(find.text('0%'), findsOneWidget);
    expect(training.latest!.recovered, 1);
    await tester.ensureVisible(find.text('К тренировкам'));
    await tester.tap(find.text('К тренировкам'));
    await tester.pumpAndSettle();
    expect(find.text('1/10'), findsOneWidget);
    expect(training.history.length, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('closing and reopening resumes feedback without grading twice',
      (tester) async {
    final training = await createStore();
    await tester.pumpWidget(app(training));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Начать тренировку'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('goes'));
    await tester.pump();
    await tester.tap(find.text('Проверить'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Продолжить тренировку'));
    await tester.pumpAndSettle();
    expect(find.text('Верно!'), findsOneWidget);
    expect(training.active!.attempts.length, 1);
    await tester.tap(find.text('Завершить'));
    await tester.pumpAndSettle();
    expect(training.latest!.xp, 10);
  });

  testWidgets('sentence builder supports repeated words as separate tokens',
      (tester) async {
    const sentence = TrainingQuestion(
        id: 'sentence:test',
        kind: TrainingKind.sentence,
        prompt: '',
        answer: 'I had had enough',
        options: ['had', 'I', 'enough', 'had']);
    final training = await createStore(questions: [sentence]);
    await training.start(TrainingMode.grammar, []);
    await tester.pumpWidget(
        app(training, home: TrainingSessionScreen(training: training)));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(OutlinedButton, 'I'));
    await tester.pump();
    await tester.tap(find.widgetWithText(OutlinedButton, 'had').first);
    await tester.pump();
    await tester.tap(find.widgetWithText(OutlinedButton, 'had').last);
    await tester.pump();
    await tester.tap(find.widgetWithText(OutlinedButton, 'enough'));
    await tester.tap(find.text('Проверить'));
    await tester.pumpAndSettle();
    expect(find.text('Верно!'), findsOneWidget);
    expect(training.active!.feedback!.input, 'I had had enough');
  });

  testWidgets(
      'SRS opens directly and waits for reveal and explicit recall rating',
      (tester) async {
    const card = TrainingQuestion(
        id: 'word:a:flashcard',
        kind: TrainingKind.flashcard,
        prompt: 'journey',
        answer: 'путешествие',
        reviewWordId: 'a');
    final sent = <int>[];
    final training = await createStore(
        questions: [card],
        save: (_, grade) async {
          sent.add(grade);
        });
    await tester.pumpWidget(app(training,
        home: ExercisesHubScreen(
            training: training, initialMode: TrainingMode.review)));
    await tester.pumpAndSettle();
    expect(find.text('journey'), findsOneWidget);
    expect(find.text('путешествие'), findsNothing);
    expect(find.text('Легко'), findsNothing);
    await tester.tap(find.text('Показать перевод'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Легко'));
    await tester.pumpAndSettle();
    expect(sent, isEmpty);
    await tester.tap(find.text('Завершить'));
    await tester.pumpAndSettle();
    expect(sent, [5]);
    expect(training.pendingReviews, isEmpty);
  });

  testWidgets('dashboard supports small screens, larger text and dark mode',
      (tester) async {
    resize(tester, const Size(320, 640));
    final training = await createStore();
    await tester.pumpWidget(app(training, scale: 1.6, dark: true));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Выберите фокус'), 250,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(find.text('Практикум'), 250,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('typing remains usable above the keyboard at large text scale',
      (tester) async {
    resize(tester, const Size(320, 640));
    const q = TrainingQuestion(
        id: 'word:test:typing',
        kind: TrainingKind.typing,
        prompt: 'путешествие',
        answer: 'journey');
    final training = await createStore(questions: [q]);
    await training.start(TrainingMode.daily, []);
    await tester.pumpWidget(app(training,
        home: TrainingSessionScreen(training: training), scale: 1.6));
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 260);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('training-answer')));
    await tester.enterText(
        find.byKey(const ValueKey('training-answer')), 'JOURNEY!');
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Проверить'));
    await tester.pumpAndSettle();
    expect(training.active!.feedback!.correct, isTrue);
  });

  testWidgets('English dashboard uses responsive two-column focus cards',
      (tester) async {
    resize(tester, const Size(1100, 1000));
    final training = await createStore();
    await tester.pumpWidget(app(training, locale: 'en', dark: true));
    await tester.pumpAndSettle();
    expect(find.text('Start practice'), findsOneWidget);
    await preview(tester, 'dashboard-desktop');
    await tester.scrollUntilVisible(find.text('Choose your focus'), 180,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    final a = tester.getTopLeft(find.text('Word review'));
    final b = tester.getTopLeft(find.text('Mistake review'));
    expect(a.dy, b.dy);
    expect(a.dx, lessThan(b.dx));
    expect(tester.takeException(), isNull);
  });

  testWidgets('audio exercise keeps target hidden until the answer is checked',
      (tester) async {
    resize(tester, const Size(390, 844));
    const audio = TrainingQuestion(
        id: 'listen:test',
        kind: TrainingKind.listening,
        prompt: 'Could you please repeat that more slowly?',
        answer: 'Could you please repeat that more slowly?');
    final training = await createStore(questions: [audio]);
    await training.start(TrainingMode.listening, []);
    await tester.pumpWidget(app(training,
        home: TrainingSessionScreen(training: training), dark: true));
    await tester.pumpAndSettle();
    expect(find.text(audio.answer), findsNothing);
    await preview(tester, 'listening-mobile');
    await tester.tap(find.text('Прослушать'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
