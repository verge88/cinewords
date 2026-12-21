import 'dart:async';
import 'dart:convert';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:cinewords/models/movie.dart';
import 'package:cinewords/models/series_episode.dart';
import 'package:cinewords/providers/player_provider.dart';
import 'package:cinewords/services/kinopoisk_service.dart';
import 'package:cinewords/services/movie_embed_source.dart';
import 'package:cinewords/services/provider_proxy_service.dart';
import 'package:cinewords/services/subdl_service.dart';
import 'package:cinewords/services/vidsrc_service.dart';

const series = Movie(
    id: 1,
    title: 'Series',
    overview: '',
    posterUrl: '',
    backdropUrl: '',
    releaseDate: '2020',
    voteAverage: 8,
    imdbId: 'tt12345',
    tmdbId: 123,
    isSeries: true);
const movie = Movie(
    id: 1,
    title: 'Movie',
    overview: '',
    posterUrl: '',
    backdropUrl: '',
    releaseDate: '2020',
    voteAverage: 8,
    imdbId: 'tt12345',
    tmdbId: 123);
String srt(String text) => '1\n00:00:01,000 --> 00:00:03,000\n$text\n';

class _DelayedSubtitles extends SubdlService {
  final requests = <(int?, String), Completer<String?>>{};
  @override
  Future<String?> fetchSubtitle(
      {int? tmdbId,
      String? imdbId,
      required String language,
      int? seasonNumber,
      int? episodeNumber}) {
    expect(seasonNumber, 2);
    return (requests[(episodeNumber, language)] = Completer<String?>()).future;
  }
}

Future<void> tick() => Future<void>.delayed(Duration.zero);

void main() {
  ProviderProxyService createProxy(http.Client client) => ProviderProxyService(
        client: client,
        endpoint: 'https://proxy.example/functions/v1/provider-proxy',
        anonKey: 'public-test-key',
        accessToken: () => 'test-session-token',
      );

  TestWidgetsFlutterBinding.ensureInitialized();

  test('catalogue retains explicit and legacy series types', () {
    for (final data in [
      {'isSeries': true},
      {'type': 'tv-series'},
      {'type': 'animated-series'},
      {
        'seasonsInfo': [
          {'number': 2, 'episodesCount': 3}
        ]
      },
    ]) {
      expect(Movie.fromKinopoisk({'id': 1, ...data}).isSeries, isTrue);
    }
    expect(Movie.fromKinopoisk(const {'id': 1, 'type': 'movie'}).isSeries,
        isFalse);
    expect(
        Movie.fromKinopoisk(const {'id': 1, 'type': 'anime', 'isSeries': false})
            .isSeries,
        isFalse);
  });

  test('every embed source uses TV route and selected season/episode', () {
    for (final source in MovieEmbedSource.values) {
      final uri = source.movieUri(series,
          episode: const EpisodeSelection(season: 2, episode: 7))!;
      if (source == MovieEmbedSource.superEmbed) {
        expect(
            uri.queryParameters, {'video_id': 'tt12345', 's': '2', 'e': '7'});
        expect(
            source.movieUri(movie)!.queryParameters, {'video_id': 'tt12345'});
        continue;
      }
      if (source == MovieEmbedSource.vidLink) {
        expect(uri.path, '/tv/123/2/7');
        expect(source.movieUri(movie)!.path, '/movie/123');
        continue;
      }
      expect(uri.path,
          '${source == MovieEmbedSource.vidSpark ? '' : '/embed'}/tv/tt12345/2/7');
      expect(uri.host, source.host);
      expect(source.movieUri(movie)!.path, '${source.path}tt12345');
      expect(source.movieUri(series)!.path, endsWith('/1/1'));
    }
    expect(
        VidsrcService.movieEmbedUri(series,
                episode: const EpisodeSelection(season: 3, episode: 4))
            .path,
        '/embed/tv/tt12345/3/4');
  });

  test('TMDB fallback and missing IDs use the same rules for series', () {
    const noImdb = Movie(
        id: 2,
        title: '',
        overview: '',
        posterUrl: '',
        backdropUrl: '',
        releaseDate: '',
        voteAverage: 0,
        tmdbId: 55,
        isSeries: true);
    const missing = Movie(
        id: 3,
        title: '',
        overview: '',
        posterUrl: '',
        backdropUrl: '',
        releaseDate: '',
        voteAverage: 0,
        isSeries: true);
    expect(MovieEmbedSource.vidSpark.movieUri(noImdb)!.path, '/tv/55/1/1');
    expect(MovieEmbedSource.vidSrcSh.movieUri(missing), isNull);
  });

  test('episodes have independent subtitle and vocabulary context identities',
      () {
    final first = series.toVideoItem(
        episode: const EpisodeSelection(season: 2, episode: 1));
    final second = series.toVideoItem(
        episode: const EpisodeSelection(season: 2, episode: 2));
    expect(first.id, 'kp_tv_1_s2_e1');
    expect(second.id, isNot(first.id));
    expect(first.id, isNot(movie.toVideoItem().id));
    expect(first.videoUrl, contains('/tv/tt12345/2/1'));
    expect(first.title, contains('S02E01'));
    final copied = first.copyWith(videoUrl: 'https://example.test');
    expect(copied.seasonNumber, 2);
    expect(copied.episodeNumber, 1);
  });

  test(
      'provider event metadata rejects incomplete, fractional and movie episode data',
      () {
    expect(
        EpisodeSelection.fromPlayerInfo(
            {'mediaType': 'tv', 'season': '2', 'episode': 7}),
        const EpisodeSelection(season: 2, episode: 7));
    for (final info in [
      {'mediaType': 'movie', 'season': 2, 'episode': 7},
      {'mediaType': 'tv', 'season': 0, 'episode': 7},
      {'mediaType': 'tv', 'season': 2.5, 'episode': 7},
      {'mediaType': 'tv', 'season': 2},
    ]) {
      expect(EpisodeSelection.fromPlayerInfo(info), isNull);
    }
  });

  test('series discovery requests type metadata and filters search results',
      () async {
    final client = MockClient((request) async {
      final payload = jsonDecode(request.body) as Map<String, dynamic>;
      final parameters = payload['params'] as Map<String, dynamic>;
      if (payload['operation'] == 'movie-search') {
        return http.Response(
            jsonEncode({
              'docs': [
                {
                  'id': 1,
                  'name': 'Series',
                  'type': 'tv-series',
                  'poster': {'url': 'poster'}
                },
                {
                  'id': 2,
                  'name': 'Movie',
                  'type': 'movie',
                  'poster': {'url': 'poster'}
                },
              ]
            }),
            200);
      }
      expect(payload['operation'], 'movie-list');
      expect(parameters['type'], isNull);
      expect(parameters['isSeries'], isNull);
      expect(parameters['selectFields'],
          containsAll(['type', 'isSeries', 'genres']));
      return http.Response(
          jsonEncode({
            'docs': [
              {
                'id': 1,
                'isSeries': true,
                'type': 'tv-series',
                'name': 'Series',
                'externalId': {'imdb': 'tt123'},
                'poster': {'url': 'poster'}
              },
              {
                'id': 2,
                'isSeries': false,
                'type': 'movie',
                'name': 'Movie',
                'externalId': {'imdb': 'tt456'},
                'poster': {'url': 'poster'}
              },
            ]
          }),
          200);
    });
    final service = KinopoiskService(proxy: createProxy(client));
    final trending = await service.getTrendingMovies();
    expect(trending.map((movie) => movie.title), ['Series', 'Movie']);
    expect(trending.first.isSeries, isTrue);
    expect(
        (await service.searchMovies('test')).map((movie) => movie.id), [1, 2]);
    expect((await service.searchMovies('test', series: true)).single.id, 1);
    expect((await service.searchMovies('test', series: false)).single.id, 2);
    client.close();
  });

  test('movie catalog requests subsequent pages until the last page', () async {
    final client = MockClient((request) async {
      final payload = jsonDecode(request.body) as Map<String, dynamic>;
      final parameters = payload['params'] as Map<String, dynamic>;
      final page = int.parse(parameters['page'] as String);
      expect(payload['operation'], 'movie-list');
      return http.Response(
        jsonEncode({
          'pages': 2,
          'docs': [
            {
              'id': page,
              'name': 'Movie $page',
              'poster': {'url': 'poster'},
              'externalId': {'imdb': 'tt${page}2345'}
            }
          ],
        }),
        200,
      );
    });
    final service = KinopoiskService(proxy: createProxy(client));

    final first = await service.getTrendingMoviesPage(page: 1, limit: 1);
    expect(first.movies.single.title, 'Movie 1');
    expect(first.hasMore, isTrue);

    final second = await service.getTrendingMoviesPage(page: 2, limit: 1);
    expect(second.movies.single.title, 'Movie 2');
    expect(second.hasMore, isFalse);
    client.close();
  });

  test(
      'season pagination sorts actual episodes and omits specials and empty seasons',
      () async {
    var calls = 0;
    final client = MockClient((request) async {
      final payload = jsonDecode(request.body) as Map<String, dynamic>;
      final parameters = payload['params'] as Map<String, dynamic>;
      expect(payload['operation'], 'seasons');
      expect(parameters['movieId'], '1');
      calls++;
      return http.Response(
          jsonEncode({
            'pages': 2,
            'docs': calls == 1
                ? [
                    {
                      'number': 2,
                      'episodes': [
                        {'number': 5, 'name': 'Finale'},
                        {'number': 1},
                        {'number': 1}
                      ]
                    },
                    {'number': 0, 'episodesCount': 1},
                  ]
                : [
                    {'number': 1, 'episodesCount': 2},
                    {'number': 3, 'episodesCount': 0}
                  ]
          }),
          200);
    });
    final seasons =
        await KinopoiskService(proxy: createProxy(client)).getSeasons(1);
    expect(calls, 2);
    expect(seasons.map((s) => s.number), [1, 2]);
    expect(seasons.last.episodes.map((e) => e.number), [1, 5]);
    client.close();
  });

  test('SubDL TV lookup selects the requested file from unpacked season packs',
      () async {
    final downloads = <String>[];
    final client = MockClient((request) async {
      if (request.url.path.endsWith('/search')) {
        expect(request.url.queryParameters['type'], 'tv');
        expect(request.url.queryParameters['season_number'], '2');
        expect(request.url.queryParameters['episode_number'], '3');
        return http.Response(
            jsonEncode({
              'status': true,
              'subtitles': [
                {
                  'full_season': true,
                  'unpack_files': [
                    {'name': 'Show.S02E01.srt', 'url': '/wrong'},
                    {'name': 'Show.S02E03.srt', 'url': '/correct'},
                  ]
                },
              ]
            }),
            200);
      }
      downloads.add(request.url.path);
      return http.Response(srt('Episode 3'), 200);
    });
    final result = await SubdlService(client: client, apiKey: 'test')
        .fetchSubtitle(
            tmdbId: 123, language: 'en', seasonNumber: 2, episodeNumber: 3);
    expect(result, srt('Episode 3'));
    expect(downloads, ['/correct']);
    client.close();
  });

  test('season ZIP extracts matching episode instead of the first subtitle',
      () async {
    final archive = Archive()
      ..addFile(ArchiveFile.bytes('Show.S02E01.srt', utf8.encode(srt('wrong'))))
      ..addFile(
          ArchiveFile.bytes('Show.S02E03.srt', utf8.encode(srt('correct'))));
    final client = MockClient((request) async {
      if (request.url.path.endsWith('/search')) {
        return http.Response(
            jsonEncode({
              'subtitles': [
                {'n_id': 'pack', 'full_season': true}
              ]
            }),
            200);
      }
      expect(request.url.queryParameters['format'], 'zip');
      return http.Response.bytes(ZipEncoder().encodeBytes(archive), 200);
    });
    expect(
        await SubdlService(client: client, apiKey: 'test').fetchSubtitle(
            tmdbId: 123, language: 'ru', seasonNumber: 2, episodeNumber: 3),
        srt('correct'));
    client.close();
  });

  test(
      'ambiguous season ZIP does not silently return unrelated episode subtitles',
      () async {
    final archive = Archive()
      ..addFile(ArchiveFile.bytes('subtitle.srt', utf8.encode(srt('unknown'))));
    final client =
        MockClient((request) async => request.url.path.endsWith('/search')
            ? http.Response(
                jsonEncode({
                  'subtitles': [
                    {'n_id': 'pack', 'full_season': true}
                  ]
                }),
                200)
            : http.Response.bytes(ZipEncoder().encodeBytes(archive), 200));
    expect(
        await SubdlService(client: client, apiKey: 'test').fetchSubtitle(
            tmdbId: 123, language: 'en', seasonNumber: 2, episodeNumber: 3),
        isNull);
    client.close();
  });

  test(
      'late English response from previous episode cannot replace current transcript',
      () async {
    final subtitles = _DelayedSubtitles();
    final provider = PlayerProvider(
        subtitleService: subtitles,
        movieSubtitleCache: (_, __) async => [],
        saveMovieSubtitles: (_) async {});
    final first = provider.loadVideo(series.toVideoItem(
        episode: const EpisodeSelection(season: 2, episode: 1)));
    await tick();
    final second = provider.loadVideo(series.toVideoItem(
        episode: const EpisodeSelection(season: 2, episode: 2)));
    await tick();
    subtitles.requests[(2, 'en')]!.complete(srt('Current English'));
    await second;
    await tick();
    subtitles.requests[(2, 'ru')]!.complete(srt('Current Russian'));
    await tick();
    subtitles.requests[(1, 'en')]!.complete(srt('Old English'));
    await first;
    expect(provider.englishSubs.single.text, 'Current English');
    expect(provider.russianSubs.single.text, 'Current Russian');
    expect(provider.englishSubs.single.videoId, 'kp_tv_1_s2_e2');
    provider.dispose();
  });

  test(
      'late Russian response from previous episode cannot replace current translation',
      () async {
    final subtitles = _DelayedSubtitles();
    final provider = PlayerProvider(
        subtitleService: subtitles,
        movieSubtitleCache: (_, __) async => [],
        saveMovieSubtitles: (_) async {});
    final first = provider.loadVideo(series.toVideoItem(
        episode: const EpisodeSelection(season: 2, episode: 1)));
    await tick();
    subtitles.requests[(1, 'en')]!.complete(srt('Old English'));
    await first;
    await tick();
    final second = provider.loadVideo(series.toVideoItem(
        episode: const EpisodeSelection(season: 2, episode: 2)));
    await tick();
    subtitles.requests[(2, 'en')]!.complete(srt('Current English'));
    await second;
    await tick();
    subtitles.requests[(2, 'ru')]!.complete(srt('Current Russian'));
    await tick();
    subtitles.requests[(1, 'ru')]!.complete(srt('Old Russian'));
    await tick();
    expect(provider.russianSubs.single.text, 'Current Russian');
    expect(provider.isLoadingSubs, isFalse);
    provider.dispose();
  });
}
