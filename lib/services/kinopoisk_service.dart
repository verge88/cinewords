import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../models/movie.dart';
import '../models/series_episode.dart';

/// Сервис каталога фильмов на базе kinopoisk.dev.
///
/// Почему не TMDB: api.themoviedb.org и image.tmdb.org часто блокируются
/// у российских провайдеров (errno 111 / Connection refused). kinopoisk.dev
/// доступен из РФ напрямую, постеры лежат на Kinopoisk CDN, тоже доступны.
///
/// Для работы нужен бесплатный токен. Получить за минуту в Telegram-боте
/// https://t.me/kinopoiskdev_bot (команда /api). Лимит free-тарифа — около
/// 200 запросов в сутки на токен.
class KinopoiskService {
  KinopoiskService({http.Client? client})
      : _client = client ?? http.Client(),
        _ownsClient = client == null;
  static const String _apiKey = String.fromEnvironment(
    'KINOPOISK_API_KEY',
    defaultValue: 'B6H8D1M-2DJ4269-Q6WQKC6-S8CH6ZS',
  );

  static const String _baseUrl = 'https://api.kinopoisk.dev/v1.4';
  static const Duration _timeout = Duration(seconds: 12);

  final http.Client _client;
  final bool _ownsClient;

  Map<String, String> get _headers => {
        'X-API-KEY': _apiKey,
        'accept': 'application/json',
      };

  Future<Map<String, dynamic>> _get(
    String path, {
    Map<String, dynamic>? query,
  }) async {
    final uri = Uri.parse('$_baseUrl$path').replace(queryParameters: query);
    debugPrint('[KP] GET $uri');
    final res = await _client.get(uri, headers: _headers).timeout(_timeout);
    if (res.statusCode == 401 || res.statusCode == 403) {
      throw Exception(
        'Kinopoisk.dev: неверный или отсутствующий API-токен. '
        'Получите бесплатный токен в @kinopoiskdev_bot и пропишите его '
        'в KinopoiskService._apiKey или передайте через '
        '--dart-define=KINOPOISK_API_KEY=...',
      );
    }
    if (res.statusCode != 200) {
      throw Exception('Kinopoisk.dev HTTP ${res.statusCode}: ${res.body}');
    }
    return jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
  }

  /// Популярные фильмы (топ по рейтингу КП за последние годы).
  Future<List<Movie>> getTrendingMovies(
      {int limit = 30, bool series = false}) async {
    final json = await _get('/movie', query: {
      'page': '1',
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
      ],
      'sortField': 'votes.kp',
      'sortType': '-1',
      if (series) 'isSeries': 'true' else 'type': 'movie',
      'rating.kp': '7-10',
    });
    final List docs = json['docs'] ?? [];
    return docs
        .map((e) => Movie.fromKinopoisk(e as Map<String, dynamic>))
        .where((m) => m.isPlayable && m.posterUrl.isNotEmpty)
        .toList();
  }

  /// Поиск по названию.
  Future<List<Movie>> searchMovies(String query,
      {int limit = 30, bool? series}) async {
    if (query.trim().isEmpty) {
      return getTrendingMovies(limit: limit, series: series ?? false);
    }
    final json = await _get('/movie/search', query: {
      'page': '1',
      'limit': '$limit',
      'query': query,
    });
    final List docs = json['docs'] ?? [];
    return docs
        .map((e) => Movie.fromKinopoisk(e as Map<String, dynamic>))
        .where((m) =>
            m.posterUrl.isNotEmpty && (series == null || m.isSeries == series))
        .toList();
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
    if (_ownsClient) _client.close();
  }
}
