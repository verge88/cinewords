import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cinewords/models/movie.dart';
import 'package:cinewords/models/movie_page.dart';
import 'package:cinewords/models/series_episode.dart';
import 'package:cinewords/screens/catalog/movie_catalog_screen.dart';
import 'package:cinewords/screens/catalog/movie_detail_screen.dart';
import 'package:cinewords/services/kinopoisk_service.dart';
import 'package:cinewords/widgets/series_episode_picker.dart';

const series = Movie(
    id: 1,
    title: 'Test series',
    overview: 'Description',
    posterUrl: '',
    backdropUrl: '',
    releaseDate: '2020',
    voteAverage: 8,
    imdbId: 'tt12345',
    isSeries: true);
const seasons = [
  SeriesSeason(
      number: 1,
      episodes: [SeriesEpisode(number: 1), SeriesEpisode(number: 2)]),
  SeriesSeason(number: 2, episodes: [
    SeriesEpisode(number: 1),
    SeriesEpisode(number: 5, name: 'Finale')
  ]),
];

class _CatalogFixture extends KinopoiskService {
  @override
  Future<MoviePage> getTrendingMoviesPage({
    int page = 1,
    int limit = 30,
    bool? series,
  }) async =>
      MoviePage(
        movies: page == 1
            ? [
                const Movie(
                  id: 1,
                  title: 'Current movie',
                  overview: '',
                  posterUrl: '',
                  backdropUrl: '',
                  releaseDate: '2024',
                  voteAverage: 8,
                  info: MovieInfo(genres: ['Драма']),
                ),
                const Movie(
                  id: 2,
                  title: 'Current series',
                  overview: '',
                  posterUrl: '',
                  backdropUrl: '',
                  releaseDate: '2024',
                  voteAverage: 8,
                  isSeries: true,
                  info: MovieInfo(genres: ['Комедия']),
                ),
                for (var id = 3; id <= 30; id++)
                  Movie(
                    id: id,
                    title: 'Movie $id',
                    overview: '',
                    posterUrl: '',
                    backdropUrl: '',
                    releaseDate: '2024',
                    voteAverage: 8,
                    info: const MovieInfo(genres: ['Ужасы']),
                  ),
              ]
            : [
                const Movie(
                  id: 31,
                  title: 'Next page movie',
                  overview: '',
                  posterUrl: '',
                  backdropUrl: '',
                  releaseDate: '2024',
                  voteAverage: 8,
                ),
              ],
        hasMore: page == 1,
      );
}

Widget picker(
    {SeasonsLoader? load,
    ValueChanged<EpisodeSelection>? onChanged,
    ValueChanged<bool>? onValidityChanged}) {
  var selection = const EpisodeSelection();
  return MaterialApp(
      home: Scaffold(
          body: SingleChildScrollView(
    padding: const EdgeInsets.all(20),
    child: StatefulBuilder(
        builder: (context, setState) => SeriesEpisodePicker(
              movie: series,
              selection: selection,
              loadSeasons: load ?? (_) async => seasons,
              onValidityChanged: onValidityChanged,
              onChanged: (value) {
                setState(() => selection = value);
                onChanged?.call(value);
              },
            )),
  )));
}

void main() {
  testWidgets('episode thumbnails, credits and collapsing watch button',
      (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final details = Movie.fromKinopoisk(const {
      'id': 1,
      'persons': [
        {'name': 'Алексей', 'enProfession': 'actor', 'description': 'Макс'},
        {'name': 'Анна', 'enProfession': 'director'},
      ],
      'productionCompanies': [
        {'name': 'Студия 1'}
      ]
    });
    expect(
        SeriesEpisode.fromJson({
          'number': 2,
          'still': {'url': 'frame'}
        }).previewUrl,
        'frame');
    await tester.pumpWidget(MaterialApp(
        home: MovieDetailScreen(
            movie: series,
            loadDetails: (_) async => details,
            loadSeasons: (_) async => seasons)));
    await tester.pumpAndSettle();
    final button = find.byKey(const ValueKey('watch'));
    expect(tester.getSize(button).width, 288);
    expect(find.text('Алексей'), findsOneWidget);
    expect(find.text('Режиссёр'), findsOneWidget);
    expect(find.text('Студия 1'), findsOneWidget);
    await tester.drag(
        find.byKey(const ValueKey('previews-1')), const Offset(-110, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Серия 2'));
    await tester.pumpAndSettle();
    expect(find.text('Смотреть S01E02'), findsOneWidget);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -510));
    await tester.pumpAndSettle();
    expect(tester.getSize(button), const Size.square(58));
    expect(tester.getBottomRight(button), const Offset(304, 624));
    expect(find.text('Смотреть S01E02'), findsNothing);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 1250));
    await tester.pumpAndSettle();
    expect(find.text('Смотреть S01E02'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
      'season change resets episode and honours non-contiguous episode numbers',
      (tester) async {
    EpisodeSelection? selected;
    await tester.pumpWidget(picker(onChanged: (value) => selected = value));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('season-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Сезон 2').last);
    await tester.pumpAndSettle();
    expect(selected, const EpisodeSelection(season: 2, episode: 1));
    await tester.tap(find.byKey(const ValueKey('episode-2-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('5. Finale').last);
    await tester.pumpAndSettle();
    expect(selected, const EpisodeSelection(season: 2, episode: 5));
    expect(find.text('Выбрано: Сезон 2 · Серия 5'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('metadata failure permits manual selection and rejects zero',
      (tester) async {
    EpisodeSelection? selected;
    bool? valid;
    await tester.pumpWidget(picker(
        load: (_) async => throw StateError('offline'),
        onChanged: (value) => selected = value,
        onValidityChanged: (value) => valid = value));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '2');
    await tester.pump();
    await tester.enterText(find.byType(TextField).last, '7');
    await tester.pump();
    expect(selected, const EpisodeSelection(season: 2, episode: 7));
    expect(valid, isTrue);
    await tester.enterText(find.byType(TextField).last, '0');
    await tester.pump();
    expect(valid, isFalse);
    expect(find.text('Введите положительные номера сезона и серии'),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'series detail uses episode choice in watch button and blocks invalid input',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: MovieDetailScreen(
            movie: series,
            loadDetails: (_) async => series,
            loadSeasons: (_) async => [])));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Смотреть S01E01'), 250,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '2');
    await tester.pump();
    await tester.enterText(find.byType(TextField).last, '7');
    await tester.pump();
    expect(find.text('Смотреть S02E07'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, '0');
    await tester.pump();
    expect(
        tester
            .widget<ElevatedButton>(find.ancestor(
                of: find.text('Смотреть S02E07'),
                matching: find
                    .byWidgetPredicate((widget) => widget is ElevatedButton)))
            .onPressed,
        isNull);
    expect(find.text('Плеер источника'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('film detail has no episode selector', (tester) async {
    const film = Movie(
        id: 2,
        title: 'Film',
        overview: '',
        posterUrl: '',
        backdropUrl: '',
        releaseDate: '',
        voteAverage: 8,
        imdbId: 'tt123');
    await tester.pumpWidget(MaterialApp(
        home: MovieDetailScreen(movie: film, loadDetails: (_) async => film)));
    await tester.pumpAndSettle();
    expect(find.byType(SeriesEpisodePicker), findsNothing);
    expect(find.text('Смотреть'), findsOneWidget);
  });

  testWidgets('catalog includes movies and series and filters by genre',
      (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
        home: MovieCatalogScreen(catalogService: _CatalogFixture())));
    await tester.pumpAndSettle();
    expect(find.text('Current movie'), findsOneWidget);
    expect(find.text('Current series'), findsOneWidget);

    expect(find.byType(SearchBar), findsNothing);
    await tester.tap(find.byTooltip('Поиск'));
    await tester.pumpAndSettle();
    expect(find.byType(SearchBar), findsOneWidget);

    await tester.tap(find.text('Все жанры'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Драма').last);
    await tester.pumpAndSettle();
    expect(find.text('Current movie'), findsOneWidget);
    expect(find.text('Current series'), findsNothing);

    await tester.tap(find.byTooltip('Закрыть поиск'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Драма'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Все жанры'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Movie 30'),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    expect(find.text('Next page movie'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
