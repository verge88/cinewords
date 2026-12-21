import 'package:flutter/material.dart';
import '../../widgets/tab_chrome.dart';
import 'package:provider/provider.dart';
import '../../providers/vocabulary_provider.dart';
import '../../models/word_card.dart';
import '../../models/training_session.dart';
import '../exercises/training_widgets.dart';
import '../../services/tts_service.dart';
import '../../widgets/vocabulary_card.dart';
import '../exercises/exercises_hub_screen.dart';
import '../dictionary/full_dictionary_screen.dart';

class VocabularyScreen extends StatefulWidget {
  const VocabularyScreen({super.key});

  @override
  State<VocabularyScreen> createState() => _VocabularyScreenState();
}

class _VocabularyScreenState extends State<VocabularyScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  String _selectedType = 'word';

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    String t(String ru, String en) => trainingText(context, ru, en);
    final vocab = context.watch<VocabularyProvider>();

    final groups =
        _selectedType == 'word' ? vocab.wordGroups : vocab.phraseGroups;

    return Scaffold(
      body: NestedScrollView(
        headerSliverBuilder: (context, innerBoxIsScrolled) => [
          SliverAppBar(
            toolbarHeight: 72,
            titleSpacing: 20,
            flexibleSpace: const FrostedHeader(),
            title: TabHeading(t('Мои слова', 'Vocabulary')),
            actions: [
              IconButton(
                tooltip: 'Словарь',
                icon: const Icon(Icons.menu_book_rounded),
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => const FullDictionaryScreen()),
                ),
              ),
              IconButton(
                tooltip: 'Упражнения',
                icon: const Icon(Icons.fitness_center_rounded),
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const ExercisesHubScreen()),
                ),
              ),
              const SizedBox(width: 12),
            ],
          ),
          SliverToBoxAdapter(
              child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TabSwitch<String>(
                            options: {
                              'word': t('Слова', 'Words'),
                              'phrase': t('Фразы', 'Phrases')
                            },
                            selected: _selectedType,
                            onChanged: (value) =>
                                setState(() => _selectedType = value)),
                        const SizedBox(height: 14),
                        Card(
                            child: Padding(
                                padding: const EdgeInsets.all(16),
                                child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      Row(children: [
                                        Expanded(
                                            child: Text(
                                                t('Изучено', 'Mastered'),
                                                style: tt.titleMedium)),
                                        Text(
                                            '${groups.mastered.length} / ${groups.all.length}',
                                            style: tt.titleMedium),
                                      ]),
                                      const SizedBox(height: 12),
                                      LinearProgressIndicator(
                                          value: groups.all.isEmpty
                                              ? 0
                                              : groups.mastered.length /
                                                  groups.all.length,
                                          color: cs.onSurface,
                                          backgroundColor:
                                              cs.surfaceContainerHighest,
                                          minHeight: 7,
                                          borderRadius:
                                              BorderRadius.circular(8)),
                                      const SizedBox(height: 12),
                                      Wrap(
                                          spacing: 16,
                                          runSpacing: 6,
                                          children: [
                                            for (final stat in [
                                              (
                                                t('Новые', 'New'),
                                                groups.fresh.length
                                              ),
                                              (
                                                t('Учу', 'Learning'),
                                                groups.learningCount
                                              ),
                                              (
                                                t('Повтор', 'Review'),
                                                groups.reviewCount
                                              )
                                            ])
                                              Text('${stat.$1}  ${stat.$2}',
                                                  style: tt.labelMedium?.copyWith(
                                                      color:
                                                          cs.onSurfaceVariant)),
                                          ]),
                                      if (vocab.allWords.isNotEmpty) ...[
                                        const SizedBox(height: 14),
                                        FilledButton.icon(
                                          onPressed: () {
                                            Navigator.push(
                                                context,
                                                MaterialPageRoute(
                                                  builder: (_) => ExercisesHubScreen(
                                                      initialMode: vocab
                                                              .allWords
                                                              .any((w) =>
                                                                  w.isDueForReview &&
                                                                  (w.translation
                                                                          ?.trim()
                                                                          .isNotEmpty ??
                                                                      false))
                                                          ? TrainingMode.review
                                                          : TrainingMode.daily),
                                                ));
                                          },
                                          icon: const Icon(Icons.school_rounded,
                                              size: 18),
                                          label: Text(
                                              t('Тренироваться', 'Practice'),
                                              style: tt.titleSmall?.copyWith(
                                                  color: cs.onPrimary)),
                                          style: FilledButton.styleFrom(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 16),
                                          ),
                                        ),
                                      ],
                                    ]))),
                      ]))),
          SliverPersistentHeader(
            pinned: true,
            delegate: _TabBarDelegate(
              TabBar(
                controller: _tabController,
                tabs: [
                  Tab(text: t('Все', 'All')),
                  Tab(text: t('Новые', 'New')),
                  Tab(text: t('В работе', 'Learning')),
                  Tab(text: t('Изучено', 'Mastered')),
                ],
                isScrollable: true,
                tabAlignment: TabAlignment.start,
              ),
              cs.surface,
            ),
          ),
        ],
        body: TabBarView(
          controller: _tabController,
          children: [
            _buildWordList(groups.all, vocab),
            _buildWordList(groups.fresh, vocab),
            _buildWordList(groups.learning, vocab),
            _buildWordList(groups.mastered, vocab),
          ],
        ),
      ),
    );
  }

  Widget _buildWordList(List<WordCard> words, VocabularyProvider vocab) {
    if (vocab.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (words.isEmpty) {
      return ListView(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 32),
          children: [
            Icon(Icons.bookmarks_outlined,
                size: 38,
                color: Theme.of(context).colorScheme.onSurfaceVariant),
            const SizedBox(height: 14),
            Text(trainingText(context, 'Пока нет карточек', 'No cards yet'),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 6),
            Text(
                trainingText(
                    context,
                    'Нажмите на слово в субтитрах, чтобы сохранить его здесь.',
                    'Tap a word in the subtitles to save it here.'),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ]);
    }

    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: words.length,
      itemBuilder: (context, index) {
        final word = words[index];
        return Dismissible(
          key: Key(word.id),
          direction: DismissDirection.endToStart,
          background: Container(
            alignment: Alignment.centerRight,
            padding: const EdgeInsets.only(right: 24),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.error,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Icon(Icons.delete_outline,
                color: Theme.of(context).colorScheme.onError),
          ),
          onDismissed: (_) => vocab.deleteWord(word.id),
          child: VocabularyCard(
            wordCard: word,
            onSpeak: () => TtsService.speak(word.word),
          ),
        );
      },
    );
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }
}

class _TabBarDelegate extends SliverPersistentHeaderDelegate {
  final TabBar tabBar;
  final Color bgColor;

  _TabBarDelegate(this.tabBar, this.bgColor);

  @override
  Widget build(context, shrinkOffset, overlapsContent) =>
      Container(color: bgColor, child: tabBar);

  @override
  double get maxExtent => tabBar.preferredSize.height;

  @override
  double get minExtent => tabBar.preferredSize.height;

  @override
  bool shouldRebuild(covariant _TabBarDelegate oldDelegate) =>
      oldDelegate.tabBar != tabBar || oldDelegate.bgColor != bgColor;
}
