import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/training_session.dart';
import '../../models/word_card.dart';
import '../../providers/auth_provider.dart';
import '../../providers/training_provider.dart';
import '../../providers/vocabulary_provider.dart';
import '../../services/supabase_service.dart';
import 'definition_to_word_screen.dart';
import 'invisible_words_screen.dart';
import 'semantic_clusters_screen.dart';
import 'shadow_repetition_screen.dart';
import 'tap_reader_screen.dart';
import 'training_session_screen.dart';
import 'training_widgets.dart';

class ExercisesHubScreen extends StatefulWidget {
  const ExercisesHubScreen({super.key, this.training, this.initialMode});
  final TrainingProvider? training;
  final TrainingMode? initialMode;

  @override
  State<ExercisesHubScreen> createState() => _ExercisesHubScreenState();
}

class _ExercisesHubScreenState extends State<ExercisesHubScreen> {
  late final TrainingProvider training;
  bool _opening = false;
  String t(String ru, String en) => trainingText(context, ru, en);

  @override
  void initState() {
    super.initState();
    training = widget.training ??
        TrainingProvider(
          userId: context.read<AuthProvider>().user?.id ?? 'guest',
          saveReview: SupabaseService.reviewWord,
        );
    _initialize();
  }

  Future<void> _initialize() async {
    if (!training.ready) await training.load();
    if (!mounted || widget.initialMode == null || training.loadFailed) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _open(widget.initialMode!, context.read<VocabularyProvider>().allWords);
    });
  }

  @override
  void dispose() {
    if (widget.training == null) training.dispose();
    super.dispose();
  }

  Future<void> _open(TrainingMode mode, List<WordCard> words) async {
    if (_opening || training.busy || training.syncing) return;
    _opening = true;
    try {
      if (training.active == null && !await training.start(mode, words)) return;
      if (!mounted) return;
      await Navigator.push<void>(
          context,
          MaterialPageRoute(
              builder: (_) => TrainingSessionScreen(training: training)));
      if (!mounted) return;
      await context.read<VocabularyProvider>().loadAll(silent: true);
    } finally {
      _opening = false;
    }
  }

  Future<void> _discard() async {
    final discard = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
              title: Text(t('Начать заново?', 'Start over?')),
              content: Text(t(
                  'Незавершённая сессия будет удалена. Завершённые тренировки и сохранённые ошибки останутся.',
                  'This unfinished session will be removed. Completed lessons and saved mistakes will remain.')),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: Text(t('Отмена', 'Cancel'))),
                FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: Text(t('Начать заново', 'Start over'))),
              ],
            ));
    if (discard == true) await training.discard();
  }

  @override
  Widget build(BuildContext context) {
    final vocabulary = context.watch<VocabularyProvider>();
    final words = vocabulary.allWords;
    final due = words
        .where((w) =>
            w.isDueForReview &&
            w.word.trim().isNotEmpty &&
            (w.translation?.trim().isNotEmpty ?? false))
        .length;
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return ListenableBuilder(
        listenable: training,
        builder: (context, _) => Scaffold(
              appBar: AppBar(title: Text(t('Тренировки', 'Practice'))),
              body: !training.ready
                  ? const Center(child: CircularProgressIndicator())
                  : Align(
                      alignment: Alignment.topCenter,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 1000),
                        child: RefreshIndicator(
                          onRefresh: vocabulary.loadAll,
                          child: ListView(
                              padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                              children: [
                                Text(
                                    t('Немного каждый день.',
                                        'A little, every day.'),
                                    style: tt.headlineLarge),
                                const SizedBox(height: 8),
                                Text(
                                    t('Вспоминайте слова, слушайте и закрепляйте сложное.',
                                        'Recall words, train your ear and revisit what’s difficult.'),
                                    style: tt.bodyLarge
                                        ?.copyWith(color: cs.onSurfaceVariant)),
                                const SizedBox(height: 24),
                                if (training.loadFailed) ...[
                                  TrainingNotice(
                                      message: t(
                                          'Не удалось прочитать сохранённые тренировки. Попробуйте загрузить их снова.',
                                          'Saved practice data could not be loaded. Try loading it again.'),
                                      action: Wrap(spacing: 8, children: [
                                        TextButton(
                                            onPressed: training.load,
                                            child:
                                                Text(t('Повторить', 'Retry'))),
                                        TextButton(
                                            onPressed: _resetStorage,
                                            child: Text(t(
                                                'Сбросить локальные данные',
                                                'Reset local data'))),
                                      ])),
                                  const SizedBox(height: 16),
                                ],
                                if (training.storageFailed) ...[
                                  TrainingNotice(
                                      action: TextButton(
                                          onPressed: training.busy ||
                                                  training.loadFailed
                                              ? null
                                              : training.retrySave,
                                          child: Text(t('Повторить сохранение',
                                              'Retry save'))),
                                      message: t(
                                          'Не удалось сохранить данные на устройстве. Прогресс может потеряться при закрытии приложения.',
                                          'Unable to save on this device. Progress may be lost when the app closes.')),
                                  const SizedBox(height: 16),
                                ],
                                _hero(words),
                                const SizedBox(height: 16),
                                _stats(),
                                const SizedBox(height: 24),
                                _week(),
                                if (training.pendingReviews.isNotEmpty) ...[
                                  const SizedBox(height: 16),
                                  TrainingSurface(
                                      child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                        Text(t(
                                            'Есть неотправленные результаты повторения слов.',
                                            'Some word reviews are waiting to sync.')),
                                        TextButton.icon(
                                            onPressed: training.syncing
                                                ? null
                                                : () async {
                                                    await training
                                                        .syncReviews();
                                                    if (mounted) {
                                                      await vocabulary.loadAll(
                                                          silent: true);
                                                    }
                                                  },
                                            icon:
                                                const Icon(Icons.sync_rounded),
                                            label: Text(training.syncing
                                                ? t('Отправляем…', 'Syncing…')
                                                : t('Повторить отправку',
                                                    'Retry sync'))),
                                      ])),
                                ],
                                const SizedBox(height: 28),
                                Text(t('Выберите фокус', 'Choose your focus'),
                                    style: tt.titleLarge),
                                const SizedBox(height: 16),
                                LayoutBuilder(builder: (context, constraints) {
                                  final width = constraints.maxWidth >= 620
                                      ? (constraints.maxWidth - 12) / 2
                                      : constraints.maxWidth;
                                  return Wrap(
                                      spacing: 12,
                                      runSpacing: 12,
                                      children: [
                                        for (final info in [
                                          (
                                            TrainingMode.review,
                                            Icons.style_rounded,
                                            t('$due слов к повторению',
                                                '$due words due'),
                                            t('Вспомните перевод и оцените, насколько легко он дался.',
                                                'Recall the translation and rate how easily it came to mind.'),
                                            due > 0
                                          ),
                                          (
                                            TrainingMode.mistakes,
                                            Icons.auto_fix_high_rounded,
                                            t('${training.mistakes.length} сложных заданий',
                                                '${training.mistakes.length} difficult items'),
                                            t('Вернитесь к ошибкам и ответьте без подсказки.',
                                                'Revisit mistakes and answer without hints.'),
                                            training.mistakes.isNotEmpty
                                          ),
                                          (
                                            TrainingMode.listening,
                                            Icons.headphones_rounded,
                                            t('Звуки и фразы',
                                                'Sounds and phrases'),
                                            t('Различайте похожие слова и записывайте услышанное.',
                                                'Distinguish similar words and type what you hear.'),
                                            true
                                          ),
                                          (
                                            TrainingMode.grammar,
                                            Icons.extension_outlined,
                                            t('Времена и порядок слов',
                                                'Tenses and word order'),
                                            t('Заполняйте пропуски, собирайте и изменяйте предложения.',
                                                'Fill gaps, build sentences and change tenses.'),
                                            true
                                          ),
                                        ])
                                          SizedBox(
                                              width: width,
                                              child: _modeCard(
                                                  info.$1,
                                                  info.$2,
                                                  info.$3,
                                                  info.$4,
                                                  info.$5 &&
                                                      training.active == null &&
                                                      !vocabulary.isLoading,
                                                  words)),
                                      ]);
                                }),
                                if (due == 0)
                                  Padding(
                                      padding: const EdgeInsets.only(top: 12),
                                      child: Text(
                                          words.isEmpty
                                              ? t('Добавляйте слова из субтитров — они появятся в персональных тренировках. Пока доступна базовая программа.',
                                                  'Save words from subtitles for personal practice. You can start with the built-in lessons now.')
                                              : t('Повторение откроется, когда подойдёт срок слов с переводом. Тренировка дня доступна уже сейчас.',
                                                  'Review opens when words with translations are due. Daily practice is available now.'),
                                          style: tt.bodySmall?.copyWith(
                                              color: cs.onSurfaceVariant))),
                                const SizedBox(height: 28),
                                Text(t('Практикум', 'Explore more'),
                                    style: tt.titleLarge),
                                const SizedBox(height: 8),
                                Text(
                                    t('Свободная практика вне дневной статистики.',
                                        'Free practice, separate from daily lesson statistics.'),
                                    style: tt.bodySmall
                                        ?.copyWith(color: cs.onSurfaceVariant)),
                                const SizedBox(height: 12),
                                TrainingSurface(
                                    padding: 4,
                                    child: Column(children: [
                                      for (final item in [
                                        (
                                          t('Теневое повторение', 'Shadowing'),
                                          Icons.record_voice_over_rounded,
                                          const ShadowRepetitionScreen()
                                        ),
                                        (
                                          t('Определение → слово',
                                              'Definition → word'),
                                          Icons.menu_book_outlined,
                                          const DefinitionToWordScreen()
                                        ),
                                        (
                                          t('Семантические кластеры',
                                              'Semantic clusters'),
                                          Icons.bubble_chart_outlined,
                                          const SemanticClustersScreen()
                                        ),
                                        (
                                          t('Чтение в контексте',
                                              'Read in context'),
                                          Icons.auto_stories_outlined,
                                          const TapReaderScreen()
                                        ),
                                        (
                                          t('Слово-невидимка',
                                              'Invisible words'),
                                          Icons.visibility_off_outlined,
                                          const InvisibleWordsScreen()
                                        ),
                                      ])
                                        ListTile(
                                            leading: Icon(item.$2),
                                            title: Text(item.$1),
                                            trailing: const Icon(
                                                Icons.chevron_right_rounded),
                                            onTap: () => Navigator.push(
                                                context,
                                                MaterialPageRoute(
                                                    builder: (_) => item.$3))),
                                    ])),
                                if (training.latest != null) ...[
                                  const SizedBox(height: 28),
                                  Text(t('Последняя тренировка', 'Last lesson'),
                                      style: tt.titleLarge),
                                  const SizedBox(height: 12),
                                  TrainingSurface(
                                      child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                        Text(
                                            trainingModeTitle(
                                                context, training.latest!.mode),
                                            style: tt.titleMedium),
                                        const SizedBox(height: 8),
                                        Text(
                                            '${MaterialLocalizations.of(context).formatShortDate(training.latest!.completedAt)} · ${training.latest!.accuracy}% · +${training.latest!.xp} XP'),
                                        const SizedBox(height: 4),
                                        Text(
                                            t('Точность: без подсказок с первой попытки.',
                                                'Accuracy counts unassisted first attempts.'),
                                            style: tt.bodySmall),
                                      ])),
                                ],
                              ]),
                        ),
                      ),
                    ),
            ));
  }

  Widget _hero(List<WordCard> words) {
    final active = training.active;
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final enabled = !training.busy &&
        !training.syncing &&
        !training.loadFailed &&
        !context.read<VocabularyProvider>().isLoading;
    return TrainingSurface(
        color: cs.primaryContainer,
        padding: 24,
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Icon(
                active != null
                    ? Icons.play_circle_outline_rounded
                    : Icons.auto_awesome_rounded,
                color: cs.onPrimaryContainer),
            const SizedBox(width: 10),
            Expanded(
                child: Text(
                    active != null
                        ? t('Продолжим с того же места',
                            'Pick up where you left off')
                        : t('Ваш следующий шаг', 'Your next step'),
                    style:
                        tt.labelLarge?.copyWith(color: cs.onPrimaryContainer))),
          ]),
          const SizedBox(height: 20),
          Text(
              active != null
                  ? trainingModeTitle(context, active.mode)
                  : t('Тренировка дня', 'Daily practice'),
              style: tt.headlineMedium?.copyWith(color: cs.onPrimaryContainer)),
          const SizedBox(height: 8),
          Text(
              active != null
                  ? t('Пройдено ${active.index} из ${active.steps.length}. Ответы сохранены.',
                      '${active.index} of ${active.steps.length} completed. Your answers are saved.')
                  : t('Короткая сессия: ваши слова, аудирование и грамматика. Ошибки повторятся для закрепления.',
                      'A short mix of your words, listening and grammar. Difficult items return for another try.'),
              style: tt.bodyMedium?.copyWith(color: cs.onPrimaryContainer)),
          const SizedBox(height: 20),
          if (active == null) ...[
            Text(t('Заданий в сессии', 'Items per session'),
                style: tt.labelMedium?.copyWith(color: cs.onPrimaryContainer)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final length in [5, 10, 15])
                ChoiceChip(
                    label: Text('$length'),
                    tooltip: t('$length заданий', '$length items'),
                    selected: training.sessionLength == length,
                    onSelected:
                        enabled ? (_) => training.setLength(length) : null),
            ]),
            const SizedBox(height: 12),
            Text(
                t('Около ${(training.sessionLength / 2).ceil()} мин · без таймера',
                    'About ${(training.sessionLength / 2).ceil()} min · no timer'),
                style: tt.bodySmall?.copyWith(color: cs.onPrimaryContainer)),
            const SizedBox(height: 20),
          ],
          FilledButton.icon(
              onPressed:
                  enabled ? () => _open(TrainingMode.daily, words) : null,
              icon: const Icon(Icons.play_arrow_rounded),
              label: Text(active != null
                  ? t('Продолжить тренировку', 'Continue lesson')
                  : t('Начать тренировку', 'Start practice'))),
          if (active != null)
            TextButton(
                onPressed: enabled ? _discard : null,
                child: Text(t('Начать заново', 'Start over'))),
        ]));
  }

  Widget _stats() => IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final metric in [
          (
            '${training.todayCount}/${TrainingProvider.dailyGoal}',
            t('Заданий сегодня', 'Items today'),
            Icons.track_changes_rounded
          ),
          (
            '${training.streak}',
            t('Дней подряд', 'Day streak'),
            Icons.local_fire_department_outlined
          ),
          (
            '${training.todayXp}',
            t('XP сегодня', 'XP today'),
            Icons.bolt_rounded
          ),
        ])
          Expanded(
            child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: TrainingMetric(
                    value: metric.$1, label: metric.$2, icon: metric.$3)),
          ),
      ]));

  Widget _week() {
    final cs = Theme.of(context).colorScheme;
    final activity = training.weekActivity;
    final now = DateTime.now();
    return TrainingSurface(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(t('Ваш ритм за неделю', 'Your week'),
          style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 16),
      Row(children: [
        for (var i = 0; i < 7; i++)
          Expanded(
              child: Column(children: [
            Semantics(
                label:
                    '${MaterialLocalizations.of(context).formatShortDate(DateTime(now.year, now.month, now.day - 6 + i))}: ${activity[i] ? t('есть тренировка', 'practiced') : t('нет тренировки', 'no practice')}',
                child: CircleAvatar(
                    radius: 16,
                    backgroundColor:
                        activity[i] ? cs.primary : cs.surfaceContainerHighest,
                    child: Icon(
                        activity[i]
                            ? Icons.check_rounded
                            : Icons.remove_rounded,
                        size: 18,
                        color:
                            activity[i] ? cs.onPrimary : cs.onSurfaceVariant))),
            const SizedBox(height: 8),
            Text('${DateTime(now.year, now.month, now.day - 6 + i).day}',
                style: Theme.of(context).textTheme.labelSmall),
          ])),
      ]),
      const SizedBox(height: 16),
      LinearProgressIndicator(
          value: (training.todayCount / TrainingProvider.dailyGoal).clamp(0, 1),
          borderRadius: BorderRadius.circular(8),
          minHeight: 6,
          semanticsLabel: t('Цель дня', 'Daily goal')),
      const SizedBox(height: 8),
      Text(training.todayCount >= TrainingProvider.dailyGoal
          ? t('Цель дня достигнута!', 'Daily goal reached!')
          : t('Завершите тренировку, чтобы пополнить прогресс дня.',
              'Complete a lesson to add to today’s progress.')),
    ]));
  }

  Widget _modeCard(TrainingMode mode, IconData icon, String subtitle,
      String description, bool available, List<WordCard> words) {
    final cs = Theme.of(context).colorScheme;
    return TrainingSurface(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Icon(icon, color: cs.primary, size: 28),
      const SizedBox(height: 16),
      Text(trainingModeTitle(context, mode),
          style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 6),
      Text(subtitle,
          style: Theme.of(context)
              .textTheme
              .labelLarge
              ?.copyWith(color: cs.primary)),
      const SizedBox(height: 8),
      Text(description),
      const SizedBox(height: 16),
      OutlinedButton.icon(
          onPressed: available &&
                  !training.busy &&
                  !training.syncing &&
                  !training.loadFailed
              ? () => _open(mode, words)
              : null,
          icon: const Icon(Icons.arrow_forward_rounded, size: 18),
          label: Text(t('Тренироваться', 'Practice'))),
    ]));
  }

  Future<void> _resetStorage() async {
    final reset = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
              title: Text(t('Сбросить тренировки на устройстве?',
                  'Reset practice on this device?')),
              content: Text(t(
                  'Будут удалены локальная история, ошибки и неотправленные результаты. Словарь в аккаунте сохранится.',
                  'Local history, mistakes and unsent reviews will be removed. Your account vocabulary will remain.')),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: Text(t('Отмена', 'Cancel'))),
                FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: Text(t('Сбросить', 'Reset'))),
              ],
            ));
    if (reset == true) await training.resetLocalData();
  }
}
