import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:provider/provider.dart';

import '../../models/user_progress.dart';
import '../../models/video_item.dart';
import '../../providers/auth_provider.dart';
import '../../providers/video_provider.dart';
import '../../providers/vocabulary_provider.dart';
import '../../services/supabase_service.dart';
import '../../widgets/progress_ring.dart';
import '../../widgets/video_card.dart';
import '../catalog/catalog_screen.dart';
import '../catalog/favorites_screen.dart';
import '../catalog/movie_catalog_screen.dart';
import '../dictionary/full_dictionary_screen.dart';
import '../exercises/exercises_hub_screen.dart';
import '../player/player_screen.dart';
import '../profile/profile_screen.dart';
import '../vocabulary/vocabulary_screen.dart';

const double _gutter = 20;
const double _sectionGap = 28;
const double _railItemWidth = 280;

/// Высота горизонтальной карточки учитывает 16:9-превью и системный масштаб
/// текста, поэтому заголовки не начинают обрезаться при accessibility scale.
double _railHeight(BuildContext context) {
  const thumbnail = _railItemWidth * 9 / 16;
  return thumbnail + 30 + MediaQuery.textScalerOf(context).scale(72);
}

enum HomeTab { home, videos, movies, words, profile }

class HomeScope extends InheritedWidget {
  const HomeScope({
    super.key,
    required this.openTab,
    required this.reload,
    required super.child,
  });

  final ValueChanged<HomeTab> openTab;
  final Future<void> Function() reload;

  static HomeScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<HomeScope>();

  static HomeScope of(BuildContext context) {
    final scope = maybeOf(context);
    assert(scope != null, 'HomeScope не найден выше в дереве');
    return scope!;
  }

  @override
  bool updateShouldNotify(HomeScope oldWidget) => false;
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final ValueNotifier<UserProgress?> _progress = ValueNotifier(null);
  HomeTab _tab = HomeTab.home;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadHomeData());
  }

  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
  }

  Future<void> _loadHomeData() async {
    if (!mounted) return;

    final videos = context.read<VideoProvider>();
    final vocabulary = context.read<VocabularyProvider>();

    await Future.wait<void>([
      videos.loadFeatured(),
      videos.loadTrending(),
      vocabulary.loadAll(),
      _loadProgress(),
    ]);
  }

  Future<void> _loadProgress() async {
    final progress = await SupabaseService.getUserProgress();
    if (mounted) _progress.value = progress;
  }

  void _openTab(HomeTab tab) {
    if (tab == _tab) return;
    setState(() => _tab = tab);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    final overlayStyle = (isDark
            ? SystemUiOverlayStyle.light
            : SystemUiOverlayStyle.dark)
        .copyWith(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: cs.surfaceContainer,
      statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
      systemNavigationBarIconBrightness:
          isDark ? Brightness.light : Brightness.dark,
    );

    return HomeScope(
      openTab: _openTab,
      reload: _loadHomeData,
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: overlayStyle,
        child: Scaffold(
          backgroundColor: cs.surface,
          body: _LazyIndexedStack(
            index: _tab.index,
            builders: [
              (_) => _HomeFeed(progress: _progress),
              (_) => const CatalogScreen(),
              (_) => const MovieCatalogScreen(),
              (_) => const VocabularyScreen(),
              (_) => const ProfileScreen(),
            ],
          ),
          bottomNavigationBar: NavigationBar(
            selectedIndex: _tab.index,
            onDestinationSelected: (index) => _openTab(HomeTab.values[index]),
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.home_outlined),
                selectedIcon: Icon(Icons.home_rounded),
                label: 'Главная',
              ),
              NavigationDestination(
                icon: Icon(Icons.explore_outlined),
                selectedIcon: Icon(Icons.explore_rounded),
                label: 'Видео',
              ),
              NavigationDestination(
                icon: Icon(Icons.movie_outlined),
                selectedIcon: Icon(Icons.movie_rounded),
                label: 'Фильмы',
              ),
              NavigationDestination(
                icon: Icon(Icons.school_outlined),
                selectedIcon: Icon(Icons.school_rounded),
                label: 'Слова',
              ),
              NavigationDestination(
                icon: Icon(Icons.person_outline_rounded),
                selectedIcon: Icon(Icons.person_rounded),
                label: 'Профиль',
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LazyIndexedStack extends StatefulWidget {
  const _LazyIndexedStack({
    required this.index,
    required this.builders,
  });

  final int index;
  final List<WidgetBuilder> builders;

  @override
  State<_LazyIndexedStack> createState() => _LazyIndexedStackState();
}

class _LazyIndexedStackState extends State<_LazyIndexedStack> {
  late final List<bool> _activated =
      List<bool>.filled(widget.builders.length, false);

  @override
  void initState() {
    super.initState();
    _activated[widget.index] = true;
  }

  @override
  void didUpdateWidget(_LazyIndexedStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    _activated[widget.index] = true;
  }

  @override
  Widget build(BuildContext context) {
    return IndexedStack(
      index: widget.index,
      children: [
        for (var i = 0; i < widget.builders.length; i++)
          if (_activated[i])
            widget.builders[i](context)
          else
            const SizedBox.shrink(),
      ],
    );
  }
}

class _HomeFeed extends StatelessWidget {
  const _HomeFeed({required this.progress});

  final ValueListenable<UserProgress?> progress;

  @override
  Widget build(BuildContext context) {
    final scope = HomeScope.of(context);

    return SafeArea(
      bottom: false,
      child: RefreshIndicator(
        onRefresh: scope.reload,
        child: CustomScrollView(
          physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
          slivers: [
            SliverToBoxAdapter(
              child: const _TopBar().entrance(0),
            ),
            SliverToBoxAdapter(
              child: _LearningDashboard(progress: progress).entrance(1),
            ),
            SliverToBoxAdapter(
              child: const _QuickActions().entrance(2),
            ),
            SliverToBoxAdapter(
              child: _ReviewPrompt(progress: progress).entrance(3),
            ),
            SliverToBoxAdapter(
              child: const _ContinueSection().entrance(4),
            ),
            SliverToBoxAdapter(
              child: const _FeaturedSection().entrance(5),
            ),
            SliverToBoxAdapter(
              child: const _TrendingSection().entrance(6),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  _gutter,
                  4,
                  _gutter,
                  32,
                ),
                child: _AddVideoBanner(
                  onTap: () => _showAddVideoSheet(context),
                ).entrance(7),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

extension _Entrance on Widget {
  Widget entrance(int order) => animate(
        delay: Duration(milliseconds: 45 * order),
      )
          .fadeIn(duration: 260.ms, curve: Curves.easeOut)
          .slideY(begin: 0.025, end: 0, curve: Curves.easeOutCubic);
}

// ─────────────────────────────────────────────────────────────────────────────
// Верхняя панель
// ─────────────────────────────────────────────────────────────────────────────

class _TopBar extends StatelessWidget {
  const _TopBar();

  String get _greeting {
    final hour = DateTime.now().hour;
    if (hour < 5) return 'Доброй ночи';
    if (hour < 12) return 'Доброе утро';
    if (hour < 18) return 'Добрый день';
    return 'Добрый вечер';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final userName = context.select<AuthProvider, String>((auth) => auth.displayName);
    final scope = HomeScope.of(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(_gutter, 10, _gutter, 18),
      child: Row(
        children: [
          InkWell(
            onTap: () => scope.openTab(HomeTab.profile),
            borderRadius: BorderRadius.circular(18),
            child: Ink(
              width: 50,
              height: 50,
              decoration: BoxDecoration(
                color: cs.primaryContainer,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Center(
                child: Text(
                  _initials(userName),
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: cs.onPrimaryContainer,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _greeting,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  userName.trim().isEmpty ? 'Гость' : userName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.3,
                  ),
                ),
              ],
            ),
          ),
          _ToolbarButton(
            tooltip: 'Словарь',
            icon: Icons.search_rounded,
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const FullDictionaryScreen()),
            ),
          ),
          const SizedBox(width: 8),
          _ToolbarButton(
            tooltip: 'Добавить видео',
            icon: Icons.add_rounded,
            emphasized: true,
            onPressed: () => _showAddVideoSheet(context),
          ),
        ],
      ),
    );
  }
}

class _ToolbarButton extends StatelessWidget {
  const _ToolbarButton({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
    this.emphasized = false,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(icon),
      color: emphasized ? cs.onPrimaryContainer : cs.onSurface,
      style: IconButton.styleFrom(
        backgroundColor:
            emphasized ? cs.primaryContainer : cs.surfaceContainerHigh,
        minimumSize: const Size(46, 46),
      ),
    );
  }
}

String _initials(String name) {
  final parts = name
      .trim()
      .split(RegExp(r'\s+'))
      .where((part) => part.isNotEmpty)
      .toList(growable: false);

  if (parts.isEmpty) return 'CW';
  if (parts.length == 1) return parts.first[0].toUpperCase();
  return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
}

// ─────────────────────────────────────────────────────────────────────────────
// Dashboard
// ─────────────────────────────────────────────────────────────────────────────

class _LearningDashboard extends StatelessWidget {
  const _LearningDashboard({required this.progress});

  final ValueListenable<UserProgress?> progress;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<UserProgress?>(
      valueListenable: progress,
      builder: (context, value, _) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(_gutter, 0, _gutter, _sectionGap),
          child: _DashboardCard(
            progress: value ?? const UserProgress(),
            isLoading: value == null,
          ),
        );
      },
    );
  }
}

class _DashboardCard extends StatelessWidget {
  const _DashboardCard({
    required this.progress,
    required this.isLoading,
  });

  final UserProgress progress;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    final start = Color.alphaBlend(
      cs.primary.withValues(alpha: 0.08),
      cs.surfaceContainerLow,
    );
    final end = Color.alphaBlend(
      cs.tertiary.withValues(alpha: 0.08),
      cs.surfaceContainer,
    );

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [start, end],
        ),
        borderRadius: BorderRadius.circular(30),
        border: Border.all(
          color: cs.outlineVariant.withValues(alpha: 0.55),
        ),
      ),
      padding: const EdgeInsets.all(20),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 540;

          final progressBlock = _DailyProgressBlock(
            progress: progress,
            isLoading: isLoading,
          );

          final metrics = _MetricGrid(
            progress: progress,
            isLoading: isLoading,
          );

          if (wide) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(flex: 5, child: progressBlock),
                const SizedBox(width: 16),
                Expanded(flex: 6, child: metrics),
              ],
            );
          }

          return Column(
            children: [
              progressBlock,
              const SizedBox(height: 18),
              metrics,
            ],
          );
        },
      ),
    );
  }
}

class _DailyProgressBlock extends StatelessWidget {
  const _DailyProgressBlock({
    required this.progress,
    required this.isLoading,
  });

  final UserProgress progress;
  final bool isLoading;

  String get _hint {
    if (isLoading) return 'Собираем прогресс…';
    if (progress.dailyProgressPercent >= 1) return 'Цель дня выполнена';
    if (progress.todayMinutes == 0) return 'Начните с короткого видео';

    final left = (progress.dailyGoalMinutes - progress.todayMinutes)
        .clamp(0, 999)
        .toInt();
    return 'Осталось $left ${_plural(left, 'минута', 'минуты', 'минут')}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        children: [
          ProgressRing(
            progress: progress.dailyProgressPercent,
            size: 90,
            strokeWidth: 8,
            color: cs.primary,
            backgroundColor: cs.primary.withValues(alpha: 0.14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  isLoading ? '—' : '${progress.todayMinutes}',
                  style: theme.textTheme.headlineSmall?.copyWith(
                    color: cs.onSurface,
                    fontWeight: FontWeight.w800,
                    height: 1,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  'мин',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 18),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  'Сегодня',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: cs.primary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${progress.todayMinutes} / ${progress.dailyGoalMinutes} минут',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  _hint,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                    height: 1.25,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MetricGrid extends StatelessWidget {
  const _MetricGrid({
    required this.progress,
    required this.isLoading,
  });

  final UserProgress progress;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Row(
      children: [
        Expanded(
          child: _MetricCard(
            icon: Icons.local_fire_department_rounded,
            value: isLoading ? '—' : '${progress.streakDays}',
            label: 'серия дней',
            accent: cs.tertiary,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _MetricCard(
            icon: Icons.school_rounded,
            value: isLoading ? '—' : '${progress.totalWordsLearned}',
            label: 'слов изучено',
            accent: cs.secondary,
          ),
        ),
      ],
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.icon,
    required this.value,
    required this.label,
    required this.accent,
  });

  final IconData icon;
  final String value;
  final String label;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Container(
      constraints: const BoxConstraints(minHeight: 132),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest.withValues(alpha: 0.42),
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(13),
            ),
            child: Icon(icon, color: accent, size: 21),
          ),
          const SizedBox(height: 13),
          Text(
            value,
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w800,
              height: 1,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              color: cs.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Быстрые действия
// ─────────────────────────────────────────────────────────────────────────────

class _QuickActions extends StatelessWidget {
  const _QuickActions();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final scope = HomeScope.of(context);
    final inProgress = context.select<VocabularyProvider, int>(
      (vocabulary) => vocabulary.newCount + vocabulary.learningCount,
    );

    final actions = <_QuickActionData>[
      _QuickActionData(
        icon: Icons.fitness_center_rounded,
        title: 'Упражнения',
        subtitle: 'Тренажёры слов',
        background: cs.primaryContainer,
        foreground: cs.onPrimaryContainer,
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const ExercisesHubScreen()),
        ),
      ),
      _QuickActionData(
        icon: Icons.menu_book_rounded,
        title: 'Словарь',
        subtitle: 'Поиск и перевод',
        background: cs.secondaryContainer,
        foreground: cs.onSecondaryContainer,
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const FullDictionaryScreen()),
        ),
      ),
      _QuickActionData(
        icon: Icons.school_rounded,
        title: 'Мои слова',
        subtitle: inProgress > 0 ? '$inProgress в изучении' : 'Начать повторение',
        background: cs.tertiaryContainer,
        foreground: cs.onTertiaryContainer,
        onTap: () => scope.openTab(HomeTab.words),
      ),
      _QuickActionData(
        icon: Icons.movie_filter_rounded,
        title: 'Фильмы',
        subtitle: 'Учиться по сценам',
        background: cs.surfaceContainerHighest,
        foreground: cs.onSurface,
        onTap: () => scope.openTab(HomeTab.movies),
      ),
    ];

    return Padding(
      padding: const EdgeInsets.fromLTRB(_gutter, 0, _gutter, _sectionGap),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _SectionTitle(
            title: 'Быстрый старт',
            subtitle: 'Продолжите обучение в один тап',
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth >= 760 ? 4 : 2;
              const gap = 12.0;
              final width =
                  (constraints.maxWidth - gap * (columns - 1)) / columns;

              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (final action in actions)
                    SizedBox(
                      width: width,
                      child: _QuickActionCard(data: action),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _QuickActionData {
  const _QuickActionData({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.background,
    required this.foreground,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Color background;
  final Color foreground;
  final VoidCallback onTap;
}

class _QuickActionCard extends StatelessWidget {
  const _QuickActionCard({required this.data});

  final _QuickActionData data;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Material(
      color: data.background,
      borderRadius: BorderRadius.circular(22),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: data.onTap,
        child: Padding(
          padding: const EdgeInsets.all(15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: data.foreground.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(data.icon, color: data.foreground, size: 21),
                  ),
                  const Spacer(),
                  Icon(
                    Icons.arrow_outward_rounded,
                    size: 18,
                    color: data.foreground.withValues(alpha: 0.62),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Text(
                data.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall?.copyWith(
                  color: data.foreground,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                data.subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: data.foreground.withValues(alpha: 0.72),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Повторение слов
// ─────────────────────────────────────────────────────────────────────────────

class _ReviewPrompt extends StatelessWidget {
  const _ReviewPrompt({required this.progress});

  final ValueListenable<UserProgress?> progress;

  @override
  Widget build(BuildContext context) {
    final queueLength = context.select<VocabularyProvider, int>(
      (vocabulary) => vocabulary.reviewQueue.length,
    );

    return ValueListenableBuilder<UserProgress?>(
      valueListenable: progress,
      builder: (context, value, _) {
        final fromProgress = value?.wordsToReview ?? 0;
        final words = fromProgress > 0 ? fromProgress : queueLength;
        if (words == 0) return const SizedBox.shrink();

        return Padding(
          padding: const EdgeInsets.fromLTRB(_gutter, 0, _gutter, _sectionGap),
          child: _ReviewCard(wordsToReview: words),
        );
      },
    );
  }
}

class _ReviewCard extends StatelessWidget {
  const _ReviewCard({required this.wordsToReview});

  final int wordsToReview;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Material(
      color: cs.primaryContainer,
      borderRadius: BorderRadius.circular(26),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          context.read<VocabularyProvider>().preparePractice();
          HomeScope.of(context).openTab(HomeTab.words);
        },
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                cs.primaryContainer,
                Color.alphaBlend(
                  cs.tertiary.withValues(alpha: 0.12),
                  cs.primaryContainer,
                ),
              ],
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 54,
                height: 54,
                decoration: BoxDecoration(
                  color: cs.onPrimaryContainer.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Icon(
                  Icons.replay_rounded,
                  color: cs.onPrimaryContainer,
                  size: 28,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Повторение на сегодня',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: cs.onPrimaryContainer.withValues(alpha: 0.74),
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '$wordsToReview ${_plural(wordsToReview, 'слово', 'слова', 'слов')}',
                      style: theme.textTheme.titleLarge?.copyWith(
                        color: cs.onPrimaryContainer,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Короткая сессия закрепит материал',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onPrimaryContainer.withValues(alpha: 0.72),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Icon(
                Icons.arrow_forward_rounded,
                color: cs.onPrimaryContainer,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Полки видео
// ─────────────────────────────────────────────────────────────────────────────

class _ContinueSection extends StatelessWidget {
  const _ContinueSection();

  @override
  Widget build(BuildContext context) {
    return Consumer<VideoProvider>(
      builder: (context, videos, _) {
        final favorites = videos.favoriteVideos;
        if (favorites.isEmpty) return const SizedBox.shrink();

        return _VideoSection(
          title: 'Продолжить',
          subtitle: 'Ваши сохранённые видео',
          actionLabel: 'Все',
          onAction: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const FavoritesScreen()),
          ),
          child: _VideoRail(videos: favorites),
        );
      },
    );
  }
}

class _FeaturedSection extends StatelessWidget {
  const _FeaturedSection();

  @override
  Widget build(BuildContext context) {
    final featured = context.select<VideoProvider, List<VideoItem>>(
      (provider) => provider.featuredVideos,
    );
    final isLoading = context.select<VideoProvider, bool>(
      (provider) => provider.isLoading,
    );
    final scope = HomeScope.of(context);

    return _VideoSection(
      title: 'Для вас',
      subtitle: 'Подборка для следующего занятия',
      actionLabel: featured.isEmpty ? null : 'Все',
      onAction: featured.isEmpty ? null : () => scope.openTab(HomeTab.videos),
      child: featured.isEmpty
          ? isLoading
              ? const _RailSkeleton()
              : Padding(
                  padding: const EdgeInsets.symmetric(horizontal: _gutter),
                  child: _EmptyLibraryCard(
                    onAdd: () => _showAddVideoSheet(context),
                  ),
                )
          : _VideoRail(videos: featured),
    );
  }
}

class _TrendingSection extends StatelessWidget {
  const _TrendingSection();

  @override
  Widget build(BuildContext context) {
    final trending = context.select<VideoProvider, List<VideoItem>>(
      (provider) => provider.trendingVideos,
    );
    final isLoading = context.select<VideoProvider, bool>(
      (provider) => provider.isLoading,
    );
    final scope = HomeScope.of(context);

    if (trending.isEmpty && !isLoading) return const SizedBox.shrink();

    return _VideoSection(
      title: 'Популярное сейчас',
      subtitle: 'Видео для практики живой речи',
      actionLabel: trending.isEmpty ? null : 'Все',
      onAction: trending.isEmpty ? null : () => scope.openTab(HomeTab.videos),
      child: trending.isEmpty
          ? const _ListSkeleton()
          : Padding(
              padding: const EdgeInsets.symmetric(horizontal: _gutter),
              child: Column(
                children: [
                  for (final video in trending.take(4)) ...[
                    VideoCard(
                      video: video,
                      onTap: () => _openPlayer(context, video),
                    ),
                    const SizedBox(height: 12),
                  ],
                ],
              ),
            ),
    );
  }
}

class _VideoSection extends StatelessWidget {
  const _VideoSection({
    required this.title,
    required this.subtitle,
    required this.child,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String subtitle;
  final Widget child;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: _sectionGap),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: _gutter),
            child: _SectionTitle(
              title: title,
              subtitle: subtitle,
              actionLabel: actionLabel,
              onAction: onAction,
            ),
          ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({
    required this.title,
    required this.subtitle,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final hasAction = actionLabel != null && onAction != null;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.25,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                subtitle,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        if (hasAction)
          TextButton(
            onPressed: onAction,
            child: Text(actionLabel!),
          ),
      ],
    );
  }
}

class _VideoRail extends StatelessWidget {
  const _VideoRail({required this.videos});

  final List<VideoItem> videos;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: _railHeight(context),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        padding: const EdgeInsets.symmetric(horizontal: _gutter),
        itemCount: videos.length,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (context, index) {
          final video = videos[index];
          return SizedBox(
            width: _railItemWidth,
            child: VideoCard(
              video: video,
              onTap: () => _openPlayer(context, video),
            ),
          );
        },
      ),
    );
  }
}

void _openPlayer(BuildContext context, VideoItem video) {
  Navigator.of(context).push(
    MaterialPageRoute(builder: (_) => PlayerScreen(video: video)),
  );
}

// ─────────────────────────────────────────────────────────────────────────────
// Empty / loading
// ─────────────────────────────────────────────────────────────────────────────

class _EmptyLibraryCard extends StatelessWidget {
  const _EmptyLibraryCard({required this.onAdd});

  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: cs.outlineVariant.withValues(alpha: 0.45),
        ),
      ),
      child: Column(
        children: [
          Container(
            width: 58,
            height: 58,
            decoration: BoxDecoration(
              color: cs.primaryContainer,
              borderRadius: BorderRadius.circular(19),
            ),
            child: Icon(
              Icons.video_library_outlined,
              size: 27,
              color: cs.onPrimaryContainer,
            ),
          ),
          const SizedBox(height: 14),
          Text(
            'Здесь появятся рекомендации',
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            'Добавьте первое видео — CineWords соберёт подборку и словарь.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: cs.onSurfaceVariant,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.tonalIcon(
            onPressed: onAdd,
            icon: const Icon(Icons.add_rounded, size: 20),
            label: const Text('Добавить видео'),
          ),
        ],
      ),
    );
  }
}

class _RailSkeleton extends StatelessWidget {
  const _RailSkeleton();

  @override
  Widget build(BuildContext context) {
    final height = _railHeight(context);

    return SizedBox(
      height: height,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: _gutter),
        physics: const NeverScrollableScrollPhysics(),
        itemCount: 3,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (_, __) => _SkeletonBox(
          width: _railItemWidth,
          height: height,
        ),
      ),
    );
  }
}

class _ListSkeleton extends StatelessWidget {
  const _ListSkeleton();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(horizontal: _gutter),
      child: Column(
        children: [
          _SkeletonBox(height: 238),
          SizedBox(height: 12),
          _SkeletonBox(height: 238),
        ],
      ),
    );
  }
}

class _SkeletonBox extends StatelessWidget {
  const _SkeletonBox({this.width, required this.height});

  final double? width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Container(
      width: width ?? double.infinity,
      height: height,
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: cs.outlineVariant.withValues(alpha: 0.45),
        ),
      ),
    )
        .animate(onPlay: (controller) => controller.repeat(reverse: true))
        .fadeIn(duration: 700.ms, begin: 0.42);
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// CTA добавления видео
// ─────────────────────────────────────────────────────────────────────────────

class _AddVideoBanner extends StatelessWidget {
  const _AddVideoBanner({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Material(
      color: cs.surfaceContainerLow,
      borderRadius: BorderRadius.circular(24),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: cs.primary.withValues(alpha: 0.42),
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: cs.primaryContainer,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Icon(
                  Icons.add_rounded,
                  color: cs.onPrimaryContainer,
                  size: 26,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Добавить своё видео',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'YouTube, .mp4, .m3u8 или IMDb ID',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                color: cs.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Импорт видео
// ─────────────────────────────────────────────────────────────────────────────

enum _VideoSource { youtube, direct, vidApi }

final RegExp _imdbId = RegExp(r'^tt\d{6,}$');

_VideoSource _detectSource(String raw) {
  final value = raw.trim().toLowerCase();

  if (value.contains('vidapi.xyz') || _imdbId.hasMatch(value)) {
    return _VideoSource.vidApi;
  }

  if (value.contains('youtube.com') || value.contains('youtu.be')) {
    return _VideoSource.youtube;
  }

  if (value.endsWith('.mp4') ||
      value.endsWith('.m3u8') ||
      value.startsWith('http')) {
    return _VideoSource.direct;
  }

  return _VideoSource.youtube;
}

Future<void> _showAddVideoSheet(BuildContext context) async {
  final video = await showModalBottomSheet<VideoItem>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => const _AddVideoSheet(),
  );

  if (video == null || !context.mounted) return;
  _openPlayer(context, video);
}

class _AddVideoSheet extends StatefulWidget {
  const _AddVideoSheet();

  @override
  State<_AddVideoSheet> createState() => _AddVideoSheetState();
}

class _AddVideoSheetState extends State<_AddVideoSheet> {
  final TextEditingController _controller = TextEditingController();
  bool _isBusy = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final raw = _controller.text.trim();

    if (raw.isEmpty) {
      setState(() => _error = 'Вставьте ссылку или IMDb ID');
      return;
    }

    setState(() {
      _isBusy = true;
      _error = null;
    });

    final videos = context.read<VideoProvider>();
    VideoItem? video;

    try {
      video = switch (_detectSource(raw)) {
        _VideoSource.vidApi => await videos.importVidApiVideo(raw),
        _VideoSource.direct => await videos.importCustomVideo(raw),
        _VideoSource.youtube => await videos.importYouTubeVideo(raw),
      };
    } catch (_) {
      video = null;
    }

    if (!mounted) return;

    if (video == null) {
      setState(() {
        _isBusy = false;
        _error = 'Не удалось загрузить видео. Проверьте адрес.';
      });
      return;
    }

    Navigator.of(context).pop(video);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        24,
        4,
        24,
        MediaQuery.viewInsetsOf(context).bottom + 24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            width: 54,
            height: 54,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: cs.primaryContainer,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Icon(
              Icons.video_call_outlined,
              color: cs.onPrimaryContainer,
              size: 28,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Добавить видео',
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Вставьте YouTube-ссылку, прямой .mp4 / .m3u8, VidAPI или IMDb ID.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: cs.onSurfaceVariant,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 18),
          TextField(
            controller: _controller,
            autofocus: true,
            enabled: !_isBusy,
            autocorrect: false,
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              labelText: 'Ссылка или IMDb ID',
              hintText: 'https://…  или  tt1234567',
              errorText: _error,
              prefixIcon: const Icon(Icons.link_rounded),
            ),
          ),
          const SizedBox(height: 18),
          FilledButton.icon(
            onPressed: _isBusy ? null : _submit,
            icon: _isBusy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.play_arrow_rounded),
            label: Text(_isBusy ? 'Импортируем…' : 'Импортировать и смотреть'),
          ),
        ],
      ),
    );
  }
}

String _plural(int n, String one, String few, String many) {
  final mod10 = n % 10;
  final mod100 = n % 100;

  if (mod10 == 1 && mod100 != 11) return one;
  if (mod10 >= 2 && mod10 <= 4 && (mod100 < 12 || mod100 > 14)) {
    return few;
  }
  return many;
}
