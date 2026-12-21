import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../models/movie.dart';
import '../models/movie_page.dart';
import '../models/series_episode.dart';
import 'provider_proxy_service.dart';

/// Сервис каталога фильмов на базе kinopoisk.dev.
///
/// Почему не TMDB: api.themoviedb.org и image.tmdb.org часто блокируются
/// у российских провайдеров (errno 111 / Connection refused). kinopoisk.dev
/// доступен из РФ напрямую, постеры лежат на Kinopoisk CDN, тоже доступны.
///
/// API token is held by the Supabase provider proxy, not by the client app.
class KinopoiskService {
  KinopoiskService({http.Client? client, ProviderProxyService? proxy})
      : _proxy = proxy ?? ProviderProxyService(client: client),
        _ownsProxy = proxy == null;

  static const Duration _timeout = Duration(seconds: 12);

  final ProviderProxyService _proxy;
  final bool _ownsProxy;

  Future<Map<String, dynamic>> _get(
    String path, {
    Map<String, dynamic>? query,
    bool timeout = true,
  }) async {
    final (operation, id) = switch (path) {
      '/movie' => ('movie-list', null),
      '/movie/search' => ('movie-search', null),
      '/season' => ('seasons', null),
      _ when RegExp(r'^/movie/\d+$').hasMatch(path) => (
          'movie-details',
          path.substring('/movie/'.length)
        ),
      _ =>
        throw ArgumentError.value(path, 'path', 'Unsupported Kinopoisk path'),
    };
    debugPrint('[KP] $operation');
    final request = _proxy.request(
      provider: 'kinopoisk',
      operation: operation,
      id: id,
      parameters: query == null ? const {} : Map<String, Object?>.from(query),
    );
    final res = timeout ? await request.timeout(_timeout) : await request;
    if (res.statusCode == 401) {
      throw Exception('Войдите в аккаунт, чтобы открыть каталог фильмов.');
    }
    if (res.statusCode == 403) {
      throw Exception(
        'Kinopoisk.dev отклонил запрос. Проверьте серверный API-токен.',
      );
    }
    if (res.statusCode != 200) {
      throw Exception('Kinopoisk.dev HTTP ${res.statusCode}: ${res.body}');
    }
    return jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
  }

  /// Популярные фильмы и сериалы (или один тип, если [series] указан).
  Future<List<Movie>> getTrendingMovies({
    int limit = 30,
    bool? series,
  }) async =>
      (await getTrendingMoviesPage(limit: limit, series: series)).movies;

  Future<MoviePage> getTrendingMoviesPage({
    int page = 1,
    int limit = 30,
    bool? series,
  }) async {
    final json = await _get('/movie', timeout: false, query: {
      'page': '$page',
      'limit': '$limit',
      // Kinopoisk expects one selectFields parameter per field. Sending the
      // fields as a single space-separated value makes /movie return HTTP 400.
      'selectFields': [
        'id',
        'name',
        'alternativeName',
        'description',
        'year',
        'rating',
        'poster',
        'backdrop',
        'externalId',
        'type',
        'isSeries',
        'seasonsInfo',
        'genres',
      ],
      'sortField': 'votes.kp',
      'sortType': '-1',
      if (series == true) 'isSeries': 'true',
      if (series == false) 'type': 'movie',
      'rating.kp': '7-10',
    });
    final List docs = json['docs'] ?? [];
    final movies = docs
        .map((e) => Movie.fromKinopoisk(e as Map<String, dynamic>))
        .where((m) => m.isPlayable && m.posterUrl.isNotEmpty)
        .toList();
    final pages = (json['pages'] as num?)?.toInt();
    return MoviePage(
      movies: movies,
      hasMore: pages == null ? docs.length >= limit : page < pages,
    );
  }

  /// Поиск по названию.
  Future<List<Movie>> searchMovies(String query,
      {int limit = 30, bool? series}) async {
    return (await searchMoviesPage(query, limit: limit, series: series)).movies;
  }

  Future<MoviePage> searchMoviesPage(
    String query, {
    int page = 1,
    int limit = 30,
    bool? series,
  }) async {
    if (query.trim().isEmpty) {
      return getTrendingMoviesPage(page: page, limit: limit, series: series);
    }
    final json = await _get('/movie/search', timeout: false, query: {
      'page': '$page',
      'limit': '$limit',
      'query': query,
    });
    final List docs = json['docs'] ?? [];
    final movies = docs
        .map((e) => Movie.fromKinopoisk(e as Map<String, dynamic>))
        .where((m) =>
            m.posterUrl.isNotEmpty && (series == null || m.isSeries == series))
        .toList();
    final pages = (json['pages'] as num?)?.toInt();
    return MoviePage(
      movies: movies,
      hasMore: pages == null ? docs.length >= limit : page < pages,
    );
  }

  /// Подробности по фильму (если понадобятся).
  Future<Movie> getMovieDetails(int id) async {
    final json = await _get('/movie/$id');
    return Movie.fromKinopoisk(json);
  }

  Future<List<SeriesSeason>> getSeasons(int movieId) async {
    final seasons = <int, SeriesSeason>{};
    var page = 1;
    while (true) {
      final json = await _get('/season', query: {
        'movieId': '$movieId',
        'page': '$page',
        'limit': '100',
        'sortField': 'number',
        'sortType': '1',
      });
      final docs = json['docs'] as List? ?? [];
      for (final doc in docs.whereType<Map>()) {
        final season = SeriesSeason.fromJson(Map<String, dynamic>.from(doc));
        // Providers use regular seasons numbered from one; specials are omitted.
        if (season.number > 0 && season.episodes.isNotEmpty) {
          seasons[season.number] = season;
        }
      }
      if (page >= ((json['pages'] as num?)?.toInt() ?? 1) || docs.isEmpty) {
        break;
      }
      page++;
    }
    return seasons.values.toList()
      ..sort((a, b) => a.number.compareTo(b.number));
  }

  void dispose() {
    if (_ownsProxy) _proxy.dispose();
  }
}
