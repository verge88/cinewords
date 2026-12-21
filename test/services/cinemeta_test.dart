import 'dart:convert';
import 'package:cinewords/models/movie.dart';
import 'package:cinewords/models/movie_page.dart';
import 'package:cinewords/services/cinemeta_service.dart';
import 'package:cinewords/services/movie_stream_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('matches only the original title, type and year, keeping the local ID',
      () async {
    final title = Movie.fromKinopoisk(const {
      'id': 42,
      'name': 'Тест',
      'alternativeName': 'Sample',
      'year': 2010
    });
    final result = await http.runWithClient(
        () => CinemetaService.supplement(
            Future.value(MoviePage(movies: [title], hasMore: true)), 'Sample'),
        () => MockClient((r) async {
              final tv = r.url.path.contains('/series/');
              return http.Response(
                  jsonEncode({
                    'metas': [
                      if (!tv)
                        {
                          'id': 'tt11',
                          'name': 'Sample',
                          'releaseInfo': '1990',
                          'poster': 'p'
                        },
                      {
                        'id': tv ? 'tt22' : 'tt33',
                        'name': 'Sample',
                        'releaseInfo': '2010',
                        'poster': 'p'
                      },
                    ]
                  }),
                  200);
            }));
    expect(result.movies.map((m) => m.imdbId), ['tt33', 'tt11', 'tt22']);
    expect(result.movies.first.id, 42);
    expect(result.movies.last.isSeries, true);
    expect(result.hasMore, true);
    expect(
        CinemetaService.match(title, [result.movies.first, result.movies.first])
            .isPlayable,
        false);
  });

  test('fallback search and episode list survive a catalogue outage', () async {
    await http.runWithClient(() async {
      final page = await CinemetaService.supplement(
          Future<MoviePage>.error(Exception('offline')), 'Show');
      expect(page.movies.single.isPlayable, true);
      final seasons = await CinemetaService.seasons(page.movies.single.imdbId!);
      expect(seasons.single.number, 2);
      expect(seasons.single.episodes.map((e) => e.number), [1, 5]);
    },
        () => MockClient((r) async {
              if (r.url.path.contains('/movie/')) return http.Response('', 503);
              if (r.url.path.startsWith('/meta/')) {
                return http.Response(
                    '{"meta":{"videos":[{"season":2,"episode":5},{"season":2,"number":1}]}}',
                    200);
              }
              return http.Response(
                  '{"metas":[{"id":"tt99","name":"Show","poster":"p"}]}', 200);
            }));
  });

  test('IMDb-only episode goes directly to the native stream API', () async {
    Uri? request;
    final stream = await http.runWithClient(
        () => MovieStreamService.candidates(
                tmdbId: null, imdbId: 'tt99', season: 2, episode: 5)
            .single,
        () => MockClient((r) async {
              request = r.url;
              return http.Response(
                  '{"data":{"stream_urls":["https://media.test/episode.mp4"]}}',
                  200);
            }));
    expect(request?.queryParameters,
        {'imdb': 'tt99', 'type': 'tv', 'season': '2', 'episode': '5'});
    expect(stream.url, 'https://media.test/episode.mp4');
  });
}
