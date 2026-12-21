import 'package:cinewords/models/movie.dart';
import 'package:cinewords/models/movie_page.dart';
import 'package:cinewords/l10n/app_strings.dart';
import 'package:cinewords/models/user_progress.dart';
import 'package:cinewords/models/video_item.dart';
import 'package:cinewords/models/word_card.dart';
import 'package:cinewords/providers/auth_provider.dart';
import 'package:cinewords/providers/locale_provider.dart';
import 'package:cinewords/providers/movie_player_preference.dart';
import 'package:cinewords/providers/theme_provider.dart';
import 'package:cinewords/providers/video_provider.dart';
import 'package:cinewords/providers/vocabulary_provider.dart';
import 'package:cinewords/screens/home/home_screen.dart';
import 'package:cinewords/services/kinopoisk_service.dart';
import 'package:cinewords/theme/app_theme.dart';
import 'package:cinewords/widgets/tab_chrome.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Films extends KinopoiskService {
  @override
  Future<List<Movie>> getTrendingMovies({int limit = 30, bool? series}) async =>
      [
        for (var i = 1; i <= 6; i++)
          Movie(
              id: i,
              title: 'Фильм $i',
              overview: '',
              posterUrl: '',
              backdropUrl: '',
              releaseDate: '2024',
              voteAverage: 8.1,
              isSeries: series == true,
              imdbId: 'tt123')
      ];

  @override
  Future<MoviePage> getTrendingMoviesPage({
    int page = 1,
    int limit = 30,
    bool? series,
  }) async =>
      MoviePage(
        movies: await getTrendingMovies(limit: limit, series: series),
        hasMore: false,
      );
}

class _User extends ChangeNotifier implements AuthProvider {
  @override
  String get displayName => 'Александр';
  @override
  Never? get user => null;
  @override
  Map<String, dynamic>? get profile => {'english_level': 'intermediate'};
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Videos extends VideoProvider {
  @override
  Future<void> loadFeatured() async {}
  @override
  Future<void> loadTrending() async {}
  @override
  List<VideoItem> get featuredVideos => const [
        VideoItem(
            id: 'v',
            youtubeId: 'id',
            title: 'Everyday conversations in English',
            channelName: 'English lessons',
            durationSec: 394),
      ];
}

class _Words extends VocabularyProvider {
  @override
  Future<void> loadAll({bool silent = false}) async {}
  @override
  List<WordCard> get wordsOnly => [
        for (final status in ['review', 'learning', 'mastered', 'new'])
          WordCard(
              id: status,
              userId: 'a',
              word: status == 'review' ? 'opportunity' : 'journey',
              translation: status == 'review' ? 'возможность' : 'путешествие',
              contextSentence: 'Take every opportunity to learn.',
              status: status,
              nextReviewAt: DateTime(2020)),
      ];
  @override
  List<WordCard> get allWords => wordsOnly;
}

class _LoadingVideos extends _Videos {
  bool pending = true;
  @override
  bool get isLoading => pending;
  @override
  List<VideoItem> get featuredVideos => const [];
  @override
  List<VideoItem> get trendingVideos => pending ? const [] : _items;
  final _items = [
    for (var i = 0; i < 4; i++)
      VideoItem(id: 'v$i', youtubeId: 'id$i', title: 'Lesson $i'),
  ];

  void ready() {
    pending = false;
    notifyListeners();
  }
}

void main() {
  testWidgets(
      'home stays idle during slow requests and builds videos on demand',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final videos = _LoadingVideos();
    addTearDown(videos.dispose);
    await tester.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>(create: (_) => _User()),
          ChangeNotifierProvider<VideoProvider>.value(value: videos),
          ChangeNotifierProvider<VocabularyProvider>(create: (_) => _Words()),
        ],
        child: MaterialApp(
            theme: AppTheme.monochromeTheme(),
            home: HomeScreen(
                loadProgress: () async =>
                    const UserProgress(todayMinutes: 5)))));
    await tester.pumpAndSettle(const Duration(milliseconds: 100),
        EnginePhase.sendSemanticsUpdate, const Duration(seconds: 2));
    expect(tester.binding.transientCallbackCount, 0);
    expect(tester.binding.hasScheduledFrame, isFalse);
    videos.ready();
    await tester.pumpAndSettle();
    expect(find.text('Lesson 3', skipOffstage: false), findsNothing);
    await tester.scrollUntilVisible(find.text('Lesson 3'), 300,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(find.text('Lesson 3'), findsOneWidget);
    expect(find.byKey(const ValueKey('visible-bottom-tabs')), findsNothing);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 1000));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('visible-bottom-tabs')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('all tabs keep selection across phone and desktop layouts',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final theme = ThemeProvider();
    final films = _Films();
    addTearDown(films.dispose);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>(create: (_) => _User()),
          ChangeNotifierProvider<VideoProvider>(create: (_) => _Videos()),
          ChangeNotifierProvider<VocabularyProvider>(create: (_) => _Words()),
          ChangeNotifierProvider(create: (_) => MoviePlayerPreference()),
          ChangeNotifierProvider(create: (_) => LocaleProvider()),
          ChangeNotifierProvider.value(value: theme),
        ],
        child: MaterialApp(
          locale: const Locale('ru'),
          supportedLocales: const [Locale('ru')],
          localizationsDelegates: const [
            AppStrings.delegate,
            ...GlobalMaterialLocalizations.delegates
          ],
          theme: AppTheme.monochromeTheme(),
          builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(1.25)),
              child: child!),
          home: HomeScreen(
              loadProgress: () async => const UserProgress(
                  todayMinutes: 9, streakDays: 8, totalWordsLearned: 153),
              catalogService: films),
        )));
    await tester.pumpAndSettle();
    expect(theme.isMonochrome, isTrue);
    for (final size in [const Size(320, 640), const Size(1024, 768)]) {
      tester.view.physicalSize = size;
      await tester.pumpAndSettle();
      for (final (index, item) in TabNavigation.items.indexed) {
        await tester.tap(find.descendant(
            of: find.byType(TabNavigation), matching: find.text(item.$1)));
        await tester.pumpAndSettle();
        final nav = tester.widget<TabNavigation>(find.byType(TabNavigation));
        expect(nav.vertical, size.width > 840);
        expect(nav.index, index);
        expect(tester.takeException(), isNull);
        if (index == 2 && size.width < 840) {
          final navPill = find.byKey(const ValueKey('visible-bottom-tabs'));
          final searchButton = find.byTooltip('Поиск');
          final buttonBeforeScroll = tester.getRect(searchButton);
          expect(
              buttonBeforeScroll.bottom, lessThan(tester.getRect(navPill).top));

          await tester.drag(find.byType(GridView).first, const Offset(0, -700));
          await tester.pumpAndSettle();
          expect(navPill, findsNothing);
          final buttonAfterScroll = tester.getRect(searchButton);
          expect(
              buttonAfterScroll.bottom, greaterThan(buttonBeforeScroll.bottom));

          await tester.drag(find.byType(GridView).first, const Offset(0, 700));
          await tester.pumpAndSettle();
          expect(navPill, findsOneWidget);
        }
        if (index == 3) {
          await tester.tap(find.text('Фразы'));
          await tester.pumpAndSettle();
          expect(find.text('Пока нет карточек'), findsWidgets);
          await tester.tap(find.descendant(
              of: find.byType(TabSwitch<String>),
              matching: find.text('Слова')));
          await tester.pumpAndSettle();
        }
      }
    }
  });
}
