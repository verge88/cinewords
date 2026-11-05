import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:cinewords/models/movie.dart';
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
        home: MovieDetailScreen(movie: series, loadSeasons: (_) async => [])));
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
    expect(
        tester
            .widget<OutlinedButton>(find.ancestor(
                of: find.text('Смотреть с репликами'),
                matching: find
                    .byWidgetPredicate((widget) => widget is OutlinedButton)))
            .onPressed,
        isNull);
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
    await tester
        .pumpWidget(const MaterialApp(home: MovieDetailScreen(movie: film)));
    await tester.pumpAndSettle();
    expect(find.byType(SeriesEpisodePicker), findsNothing);
    expect(find.text('Смотреть фильм'), findsOneWidget);
  });

  testWidgets(
      'late movie catalogue response cannot replace selected series tab',
      (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final oldResponse = Completer<http.Response>();
    final client = MockClient((request) async {
      if (request.url.queryParameters['isSeries'] == 'true') {
        return http.Response(
            jsonEncode({
              'docs': [
                {
                  'id': 1,
                  'name': 'Current series',
                  'isSeries': true,
                  'poster': {'url': 'https://example.test/poster.jpg'},
                  'externalId': {'imdb': 'tt123'}
                },
              ]
            }),
            200);
      }
      return oldResponse.future;
    });
    await tester.pumpWidget(MaterialApp(
        home: MovieCatalogScreen(
            catalogService: KinopoiskService(client: client))));
    await tester.pump();
    await tester.tap(find.text('Сериалы'));
    await tester.pumpAndSettle();
    expect(find.text('Current series'), findsOneWidget);
    oldResponse.complete(http.Response(jsonEncode({'docs': []}), 200));
    await tester.pumpAndSettle();
    expect(find.text('Current series'), findsOneWidget);
    expect(tester.takeException(), isNull);
    client.close();
  });
}
