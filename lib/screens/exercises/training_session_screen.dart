import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../models/training_session.dart';
import '../../providers/training_provider.dart';
import '../../services/tts_service.dart';
import 'training_widgets.dart';

class TrainingSessionScreen extends StatefulWidget {
  const TrainingSessionScreen({super.key, required this.training});
  final TrainingProvider training;

  @override
  State<TrainingSessionScreen> createState() => _TrainingSessionScreenState();
}

class _TrainingSessionScreenState extends State<TrainingSessionScreen> {
  final _input = TextEditingController();
  final _focus = FocusNode();
  final List<int> _selectedTokens = [];
  String? _selection;
  bool _revealed = false;
  bool _audioBusy = false;
  bool _advancing = false;
  int _audioEpoch = 0;
  TrainingResult? _result;
  TrainingProvider get training => widget.training;
  String t(String ru, String en) => trainingText(context, ru, en);

  @override
  void initState() {
    super.initState();
    _input.addListener(_inputChanged);
  }

  void _inputChanged() => setState(() {});

  @override
  void dispose() {
    _audioEpoch++;
    _input.removeListener(_inputChanged);
    _input.dispose();
    _focus.dispose();
    unawaited(TtsService.stop()
        .then((_) => TtsService.setSpeechRate(.45))
        .catchError((Object _) {}));
    super.dispose();
  }

  Future<void> _speak(String text, {bool slow = false}) async {
    if (_audioBusy) return;
    final epoch = ++_audioEpoch;
    setState(() => _audioBusy = true);
    try {
      await TtsService.init();
      if (!mounted || epoch != _audioEpoch) return;
      await TtsService.stop();
      if (!mounted || epoch != _audioEpoch) return;
      await TtsService.setSpeechRate(slow ? .28 : .45);
      if (!mounted || epoch != _audioEpoch) return;
      await TtsService.speak(text);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(t(
                'Не удалось воспроизвести звук. Проверьте английский голос в настройках устройства.',
                'Audio unavailable. Check the English voice in your device settings.'))));
      }
    } finally {
      if (mounted) setState(() => _audioBusy = false);
    }
  }

  String _answer(TrainingQuestion q) => q.kind == TrainingKind.sentence
      ? _selectedTokens.map((i) => q.options[i]).join(' ')
      : q.options.isNotEmpty
          ? _selection ?? ''
          : _input.text;

  Future<void> _submit({int? quality}) async {
    final session = training.active;
    if (session == null || training.busy || session.answered) return;
    _focus.unfocus();
    await training.submit(_answer(session.current.question),
        flashcardQuality: quality);
    if (mounted && training.active?.feedback?.independent == true) {
      unawaited(HapticFeedback.lightImpact());
    }
  }

  Future<void> _next() async {
    if (training.busy || _advancing) return;
    _advancing = true;
    _audioEpoch++;
    await TtsService.stop().catchError((Object _) {});
    final result = await training.next();
    if (!mounted) return;
    setState(() {
      _input.clear();
      _selectedTokens.clear();
      _selection = null;
      _revealed = false;
      _result = result;
      _advancing = false;
    });
    if (result != null) await training.syncReviews();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: training,
      builder: (context, _) {
        final session = training.active;
        final cs = Theme.of(context).colorScheme;
        final tt = Theme.of(context).textTheme;
        return PopScope(
          canPop: !training.busy && !training.syncing,
          child: Scaffold(
            appBar: AppBar(
              leading: IconButton(
                  tooltip: t(
                      'Закрыть и продолжить позже', 'Close and continue later'),
                  onPressed: training.busy || training.syncing
                      ? null
                      : () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded)),
              title: Text(_result != null
                  ? t('Результаты', 'Results')
                  : trainingModeTitle(
                      context, session?.mode ?? TrainingMode.daily)),
            ),
            body: SafeArea(
                child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: _result != null
                    ? _buildResult(_result!)
                    : session == null
                        ? const SizedBox.shrink()
                        : Column(children: [
                            Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(24, 8, 24, 0),
                                child: Column(children: [
                                  Row(children: [
                                    Expanded(
                                        child: Text(
                                            '${session.index + 1} / ${session.steps.length}',
                                            style: tt.labelLarge)),
                                    Text('${session.xp} XP',
                                        style: tt.labelLarge
                                            ?.copyWith(color: cs.primary)),
                                  ]),
                                  const SizedBox(height: 12),
                                  LinearProgressIndicator(
                                      value: (session.index +
                                              (session.answered ? 1 : 0)) /
                                          session.steps.length,
                                      minHeight: 8,
                                      borderRadius: BorderRadius.circular(8),
                                      semanticsLabel: t('Прогресс тренировки',
                                          'Lesson progress')),
                                ])),
                            Expanded(
                                child: SingleChildScrollView(
                                    padding: const EdgeInsets.all(24),
                                    child: _buildQuestion(session))),
                            _buildFooter(session),
                          ]),
              ),
            )),
          ),
        );
      });

  Widget _buildQuestion(TrainingSession session) {
    final q = session.current.question;
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final audio = q.kind == TrainingKind.listening;
    final flashcard = q.kind == TrainingKind.flashcard;
    final sentence = q.kind == TrainingKind.sentence;
    final instruction = switch (q.kind) {
      TrainingKind.choice => q.prompt.contains('___')
          ? t('Заполните пропуск', 'Fill in the gap')
          : t('Выберите перевод', 'Choose the translation'),
      TrainingKind.typing => q.id.startsWith('tense:')
          ? t('Измените время предложения', 'Change the tense')
          : t('Напишите по-английски', 'Write in English'),
      TrainingKind.listening => t('Что вы услышали?', 'What did you hear?'),
      TrainingKind.sentence => t('Соберите предложение', 'Build the sentence'),
      TrainingKind.flashcard =>
        t('Вспомните перевод', 'Recall the translation'),
    };
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (training.storageFailed) ...[
        TrainingNotice(
            action: TextButton(
                onPressed: training.busy ? null : training.retrySave,
                child: Text(t('Повторить сохранение', 'Retry save'))),
            message: t(
                'Не удалось сохранить прогресс на устройстве. Не закрывайте приложение до следующего успешного сохранения.',
                'Progress could not be saved on this device. Keep the app open until the next successful save.')),
        const SizedBox(height: 16),
      ],
      if (session.current.isRetry) ...[
        Chip(
            avatar: const Icon(Icons.replay_rounded, size: 18),
            label: Text(t('Закрепляем сложное', 'Try it again'))),
        const SizedBox(height: 16),
      ],
      Text(instruction, style: tt.headlineSmall),
      const SizedBox(height: 8),
      Text(
          audio
              ? t('Можно слушать в обычном и медленном темпе.',
                  'Listen at normal or slower speed.')
              : sentence
                  ? t('Нажимайте на слова по порядку. Нажмите ещё раз, чтобы убрать.',
                      'Tap the words in order. Tap a selected word to remove it.')
                  : t('Не торопитесь — важнее вспомнить самостоятельно.',
                      'Take your time and try to recall the answer.'),
          style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
      const SizedBox(height: 24),
      if (audio)
        TrainingSurface(
            child: Column(children: [
          Icon(Icons.graphic_eq_rounded, size: 48, color: cs.primary),
          const SizedBox(height: 20),
          Wrap(
              spacing: 12,
              runSpacing: 12,
              alignment: WrapAlignment.center,
              children: [
                FilledButton.icon(
                    onPressed: _audioBusy ? null : () => _speak(q.prompt),
                    icon: const Icon(Icons.volume_up_rounded),
                    label: Text(t('Прослушать', 'Listen'))),
                OutlinedButton.icon(
                    onPressed:
                        _audioBusy ? null : () => _speak(q.prompt, slow: true),
                    icon: const Icon(Icons.slow_motion_video_rounded),
                    label: Text(t('Медленнее', 'Slower'))),
              ]),
        ]))
      else if (!sentence)
        TrainingSurface(
            color: cs.primaryContainer,
            child: Column(children: [
              SelectableText(q.prompt,
                  textAlign: TextAlign.center,
                  style: tt.headlineMedium
                      ?.copyWith(color: cs.onPrimaryContainer)),
              if (flashcard) ...[
                const SizedBox(height: 12),
                IconButton(
                    tooltip: t('Произношение', 'Pronunciation'),
                    onPressed: () => _speak(q.prompt),
                    icon: const Icon(Icons.volume_up_rounded)),
              ],
            ])),
      const SizedBox(height: 24),
      if (flashcard) ...[
        if (_revealed || session.answered)
          TrainingSurface(
              child: Text(q.answer,
                  textAlign: TextAlign.center, style: tt.headlineSmall))
        else
          OutlinedButton(
              onPressed: () => setState(() => _revealed = true),
              child: Text(t('Показать перевод', 'Show translation'))),
      ] else if (sentence) ...[
        TrainingSurface(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
              if (_selectedTokens.isEmpty)
                Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Text(
                        t('Ваше предложение появится здесь',
                            'Your sentence will appear here'),
                        style: TextStyle(color: cs.onSurfaceVariant)))
              else
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final token in _selectedTokens)
                    InputChip(
                        label: Text(q.options[token]),
                        onDeleted: session.answered || training.busy
                            ? null
                            : () =>
                                setState(() => _selectedTokens.remove(token))),
                ]),
            ])),
        const SizedBox(height: 16),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (var i = 0; i < q.options.length; i++)
            OutlinedButton(
                onPressed: session.answered ||
                        training.busy ||
                        _selectedTokens.contains(i)
                    ? null
                    : () => setState(() => _selectedTokens.add(i)),
                child: Text(q.options[i])),
        ]),
      ] else if (q.options.isNotEmpty) ...[
        for (var i = 0; i < q.options.length; i++) ...[
          _option(q.options[i], i, session),
          const SizedBox(height: 10)
        ],
      ] else
        TextField(
            key: const ValueKey('training-answer'),
            controller: _input,
            focusNode: _focus,
            readOnly: session.answered || training.busy,
            autocorrect: false,
            enableSuggestions: false,
            minLines: 1,
            maxLines: 4,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) {
              if (_input.text.trim().isNotEmpty && !session.answered) _submit();
            },
            decoration: InputDecoration(
                labelText: t('Ваш ответ', 'Your answer'),
                hintText: t('На английском', 'In English'))),
      if (!flashcard && !session.answered) ...[
        const SizedBox(height: 12),
        Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
                onPressed:
                    training.busy || session.hintUsed ? null : training.useHint,
                icon: const Icon(Icons.lightbulb_outline_rounded, size: 18),
                label: Text(t('Подсказка', 'Hint')))),
        if (session.hintUsed)
          Text(
              '${q.answer.characters.first}… · ${q.answer.characters.length} '
              '${t('символов. Задание повторится для закрепления.', 'characters. You will retry this item.')}',
              style: tt.bodyMedium?.copyWith(color: cs.primary)),
      ],
      // Context often contains the target word, so it is revealed afterwards.
      if (session.answered && q.context.isNotEmpty) ...[
        const SizedBox(height: 20),
        Text(t('Из вашего словаря', 'From your vocabulary'),
            style: tt.labelLarge),
        const SizedBox(height: 8),
        Text(q.context,
            style: tt.bodyLarge?.copyWith(fontStyle: FontStyle.italic)),
      ],
      if (session.answered && session.feedback != null) ...[
        const SizedBox(height: 20),
        Semantics(
            liveRegion: true,
            child: TrainingSurface(
              color: session.feedback!.independent
                  ? cs.secondaryContainer
                  : cs.tertiaryContainer,
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Icon(session.feedback!.correct
                          ? Icons.check_circle_outline_rounded
                          : Icons.info_outline_rounded),
                      const SizedBox(width: 8),
                      Expanded(
                          child: Text(
                              session.feedback!.independent
                                  ? t('Верно!', 'Correct!')
                                  : session.feedback!.correct
                                      ? t('Верно, с подсказкой',
                                          'Correct, with a hint')
                                      : t('Разберём ответ', 'Let’s review'),
                              style: tt.titleMedium)),
                    ]),
                    const SizedBox(height: 12),
                    if (!session.feedback!.correct &&
                        session.feedback!.input.trim().isNotEmpty) ...[
                      Text(
                          '${t('Ваш ответ', 'Your answer')}: ${session.feedback!.input}'),
                      const SizedBox(height: 8),
                    ],
                    Text(q.answer, style: tt.titleLarge),
                    if (q.explanation.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(q.explanation)
                    ],
                    if (!session.feedback!.independent) ...[
                      const SizedBox(height: 12),
                      Text(session.current.isRetry
                          ? t('Это задание сохранено в разделе ошибок.',
                              'This item is saved in Mistake review.')
                          : t('Вернёмся к этому заданию чуть позже.',
                              'You will try this again in a moment.'))
                    ],
                  ]),
            )),
      ],
    ]);
  }

  Widget _option(String option, int index, TrainingSession session) {
    final cs = Theme.of(context).colorScheme;
    final chosen = _selection == option || session.feedback?.input == option;
    final correct =
        session.answered && session.current.question.accepts(option);
    final wrong = session.answered && chosen && !correct;
    final color = correct
        ? cs.secondaryContainer
        : wrong
            ? cs.errorContainer
            : chosen
                ? cs.primaryContainer
                : cs.surfaceContainerLow;
    return Semantics(
        selected: chosen,
        child: Material(
          color: color,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: BorderSide(
                  color: chosen || correct ? cs.primary : cs.outlineVariant)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: session.answered || training.busy
                ? null
                : () => setState(() => _selection = option),
            child: Padding(
                padding: const EdgeInsets.all(18),
                child: Row(children: [
                  Text('${index + 1}',
                      style: Theme.of(context).textTheme.labelLarge),
                  const SizedBox(width: 16),
                  Expanded(
                      child: Text(option,
                          style: Theme.of(context).textTheme.titleMedium)),
                  if (correct || chosen)
                    Icon(correct
                        ? Icons.check_circle_rounded
                        : wrong
                            ? Icons.cancel_outlined
                            : Icons.radio_button_checked_rounded),
                ])),
          ),
        ));
  }

  Widget _buildFooter(TrainingSession session) {
    final q = session.current.question;
    final flashcard = q.kind == TrainingKind.flashcard;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (!session.answered && flashcard && _revealed)
          Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                for (final rating in [
                  (1, t('Не помню', 'Again')),
                  (3, t('Трудно', 'Hard')),
                  (4, t('Помню', 'Good')),
                  (5, t('Легко', 'Easy'))
                ])
                  OutlinedButton(
                      onPressed: training.busy
                          ? null
                          : () => _submit(quality: rating.$1),
                      child: Text(rating.$2)),
              ])
        else if (!flashcard || session.answered)
          FilledButton(
              key: const ValueKey('training-continue'),
              onPressed: training.busy
                  ? null
                  : session.answered
                      ? _next
                      : _answer(q).trim().isEmpty
                          ? null
                          : _submit,
              child: Text(session.answered
                  ? session.index == session.steps.length - 1
                      ? t('Завершить', 'Finish')
                      : t('Продолжить', 'Continue')
                  : t('Проверить', 'Check'))),
        const SizedBox(height: 8),
        Text(
            t('Прогресс сохраняется после каждого ответа',
                'Progress is saved after each answer'),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall),
      ]),
    );
  }

  Widget _buildResult(TrainingResult result) {
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const SizedBox(height: 16),
          Icon(Icons.task_alt_rounded, color: cs.primary, size: 88),
          const SizedBox(height: 24),
          Text(t('Тренировка завершена', 'Practice complete'),
              textAlign: TextAlign.center, style: tt.headlineMedium),
          const SizedBox(height: 12),
          Text(
              result.accuracy >= 80
                  ? t('Отличная работа. Продолжайте в том же ритме!',
                      'Great work. Keep up the habit!')
                  : t('Каждая попытка помогает запомнить. Сложные задания ждут в разделе ошибок.',
                      'Every attempt helps. Difficult items are saved in Mistake review.'),
              textAlign: TextAlign.center,
              style: tt.bodyLarge),
          const SizedBox(height: 28),
          Wrap(spacing: 12, runSpacing: 12, children: [
            for (final metric in [
              (
                '${result.accuracy}%',
                t('Без подсказок с первого раза', 'Unassisted first attempts'),
                Icons.track_changes_rounded
              ),
              (
                '+${result.xp}',
                t('Опыт за тренировку', 'Lesson XP'),
                Icons.bolt_rounded
              ),
              (
                '${result.recovered}',
                t('Закреплено при повторе', 'Recovered on retry'),
                Icons.replay_rounded
              ),
            ])
              SizedBox(
                  width: 180,
                  child: TrainingMetric(
                      value: metric.$1, label: metric.$2, icon: metric.$3)),
          ]),
          const SizedBox(height: 24),
          TrainingSurface(
              child: Text(
                  '${t('Цель дня', 'Daily goal')}: ${training.todayCount} / ${TrainingProvider.dailyGoal} ${t('заданий', 'items')}')),
          if (training.storageFailed) ...[
            const SizedBox(height: 16),
            TrainingNotice(
                action: TextButton(
                    onPressed: training.busy ? null : training.retrySave,
                    child: Text(t('Повторить сохранение', 'Retry save'))),
                message: t('Результат пока не сохранён на устройстве.',
                    'The result has not been saved on this device.'))
          ],
          if (training.pendingReviews.isNotEmpty || training.syncing) ...[
            const SizedBox(height: 16),
            TrainingSurface(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  Text(training.syncing
                      ? t('Сохраняем интервалы повторения…',
                          'Saving review intervals…')
                      : t('Результат сохранён на устройстве. Интервалы слов ожидают отправки.',
                          'Your result is saved on this device. Word review intervals are waiting to sync.')),
                  if (!training.syncing)
                    TextButton(
                        onPressed: training.syncReviews,
                        child: Text(t('Повторить отправку', 'Retry sync'))),
                ])),
          ],
          const SizedBox(height: 24),
          FilledButton.icon(
              onPressed: training.busy || training.syncing
                  ? null
                  : () => Navigator.pop(context),
              icon: const Icon(Icons.done_rounded),
              label: Text(t('К тренировкам', 'Back to practice'))),
        ]));
  }
}
