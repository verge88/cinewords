import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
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
    final vocab = context.watch<VocabularyProvider>();

    final currentList =
        _selectedType == 'word' ? vocab.wordsOnly : vocab.phrasesOnly;

    return Scaffold(
      body: NestedScrollView(
        headerSliverBuilder: (context, innerBoxIsScrolled) => [
          SliverAppBar.medium(
            title: Text('Vocabulary', style: tt.headlineMedium),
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
              if (vocab.allWords.isNotEmpty)
                FilledButton.icon(
                  onPressed: () {
                    Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => ExercisesHubScreen(
                              initialMode: vocab.allWords.any((w) =>
                                      w.isDueForReview &&
                                      (w.translation?.trim().isNotEmpty ??
                                          false))
                                  ? TrainingMode.review
                                  : TrainingMode.daily),
                        ));
                  },
                  icon: const Icon(Icons.school_rounded, size: 18),
                  label:
                      Text(trainingText(context, 'Тренироваться', 'Practice')),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                  ),
                ),
              const SizedBox(width: 12),
            ],
          ),

          // Stats bar
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _StatBadge(
                        'New',
                        currentList.where((w) => w.status == 'new').length,
                        cs.tertiary),
                    const SizedBox(width: 8),
                    _StatBadge(
                        'Learning',
                        currentList.where((w) => w.status == 'learning').length,
                        cs.primary),
                    const SizedBox(width: 8),
                    _StatBadge(
                        'Review',
                        currentList.where((w) => w.status == 'review').length,
                        cs.secondary),
                    const SizedBox(width: 8),
                    _StatBadge(
                        'Mastered',
                        currentList.where((w) => w.status == 'mastered').length,
                        Colors.green),
                  ],
                ),
              ),
            ).animate().fadeIn(),
          ),

          // Type toggle
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
              child: SegmentedButton<String>(
                segments: const [
                  ButtonSegment(
                      value: 'word',
                      label: Text('Words'),
                      icon: Icon(Icons.abc_rounded)),
                  ButtonSegment(
                      value: 'phrase',
                      label: Text('Phrases'),
                      icon: Icon(Icons.format_quote_rounded)),
                ],
                selected: {_selectedType},
                onSelectionChanged: (set) {
                  setState(() => _selectedType = set.first);
                },
              ),
            ),
          ),

          SliverPersistentHeader(
            pinned: true,
            delegate: _TabBarDelegate(
              TabBar(
                controller: _tabController,
                tabs: const [
                  Tab(text: 'All'),
                  Tab(text: 'New'),
                  Tab(text: 'Learning'),
                  Tab(text: 'Mastered'),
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
            _buildWordList(currentList, vocab),
            _buildWordList(
                currentList.where((w) => w.status == 'new').toList(), vocab),
            _buildWordList(
                currentList
                    .where(
                        (w) => w.status == 'learning' || w.status == 'review')
                    .toList(),
                vocab),
            _buildWordList(
                currentList.where((w) => w.status == 'mastered').toList(),
                vocab),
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
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.book_outlined,
                size: 56,
                color: Theme.of(context).colorScheme.onSurfaceVariant),
            const SizedBox(height: 16),
            Text('No words yet',
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Text('Tap words in video subtitles to add them!',
                style: Theme.of(context).textTheme.bodyMedium),
          ],
        ),
      );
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
            child: const Icon(Icons.delete_outline, color: Colors.white),
          ),
          onDismissed: (_) => vocab.deleteWord(word.id),
          child: VocabularyCard(
            wordCard: word,
            onSpeak: () => TtsService.speak(word.word),
          ).animate(delay: (index * 50).ms).fadeIn().slideX(begin: 0.03),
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

class _StatBadge extends StatelessWidget {
  final String label;
  final int count;
  final Color color;

  const _StatBadge(this.label, this.count, this.color);

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 85,
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          Text(
            '$count',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w700,
                ),
          ),
          Text(
            label,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: color.withValues(alpha: 0.8),
                ),
          ),
        ],
      ),
    );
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
  bool shouldRebuild(covariant _TabBarDelegate oldDelegate) => false;
}
