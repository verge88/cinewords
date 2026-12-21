import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/movie.dart';
import '../models/movie_page.dart';
import '../models/series_episode.dart';

class CinemetaService {
  static Future<List<Movie>> search(String query,
      {required bool series}) async {
    final type = series ? 'series' : 'movie';
    final extra = query.isEmpty ? '' : '/search=${Uri.encodeComponent(query)}';
    final uri =
        Uri.parse('https://v3-cinemeta.strem.io/catalog/$type/top$extra.json');
    final response = await http.get(uri).timeout(const Duration(seconds: 4));
    if (response.statusCode != 200) {
      throw http.ClientException('Cinemeta HTTP ${response.statusCode}');
    }
    final rows = jsonDecode(utf8.decode(response.bodyBytes))['metas'] as List;
    final movies = <Movie>[];
    for (final row in rows.whereType<Map>()) {
      final imdb = '${row['imdb_id'] ?? row['id']}';
      final title = '${row['name'] ?? ''}'.trim();
      if (!RegExp(r'^tt\d{1,12}$').hasMatch(imdb) ||
          title.isEmpty ||
          (row['type'] != null && row['type'] != type)) {
        continue;
      }
      final year = RegExp(r'\d{4}')
          .firstMatch('${row['releaseInfo'] ?? row['year'] ?? row['released']}')
          ?.group(0);
      movies.add(Movie(
        // Keep IMDb-only entries separate from positive Kinopoisk IDs.
        id: -int.parse(imdb.substring(2)), imdbId: imdb, isSeries: series,
        title: title, releaseDate: year ?? '',
        overview: '${row['description'] ?? ''}',
        posterUrl: '${row['poster'] ?? ''}',
        backdropUrl: '${row['background'] ?? ''}',
        voteAverage: double.tryParse('${row['imdbRating']}') ?? 0,
      ));
    }
    return movies;
  }

  static Future<List<SeriesSeason>> seasons(String imdb) async {
    if (!RegExp(r'^tt\d+$').hasMatch(imdb)) return [];
    final uri = Uri.https('v3-cinemeta.strem.io', '/meta/series/$imdb.json');
    final response = await http.get(uri).timeout(const Duration(seconds: 5));
    if (response.statusCode != 200) return [];
    final videos =
        jsonDecode(utf8.decode(response.bodyBytes))['meta']['videos'] as List;
    final groups = <int, List<Map<String, dynamic>>>{};
    for (final item in videos.whereType<Map>()) {
      final season = int.tryParse('${item['season']}') ?? 0;
      final number = int.tryParse('${item['episode'] ?? item['number']}') ?? 0;
      if (season < 1 || number < 1) continue;
      groups.putIfAbsent(season, () => []).add({
        'number': number,
        'name': item['title']?.toString(),
        'still': item['thumbnail'],
      });
    }
    return [
      for (final season in groups.keys.toList()..sort())
        SeriesSeason.fromJson({'number': season, 'episodes': groups[season]})
    ];
  }

  static Movie match(Movie movie, Iterable<Movie> candidates) {
    if (movie.isPlayable || movie.releaseDate.isEmpty) return movie;
    final titles = {movie.title, movie.info.originalTitle}
        .map((s) => s.trim().toLowerCase())
        .toSet();
    final matches = candidates.where((m) =>
        m.isSeries == movie.isSeries &&
        m.releaseDate == movie.releaseDate &&
        titles.contains(m.title.toLowerCase()));
    return matches.length == 1 ? movie.withPlaybackIds(matches.single) : movie;
  }

  static Future<Movie> resolve(Movie movie) async {
    final title = movie.info.originalTitle.trim();
    return match(
        movie,
        await search(title.isEmpty ? movie.title : title,
            series: movie.isSeries));
  }

  static Future<MoviePage> supplement(
      Future<MoviePage> primary, String query) async {
    Future<List<Movie>> lookup(bool series) async {
      try {
        return await search(query, series: series);
      } catch (_) {
        return [];
      }
    }

    Future<List<Movie>> both() async {
      final lists = await Future.wait([lookup(false), lookup(true)]);
      final seen = <int>{};
      return lists.expand((m) => m).where((m) => seen.add(m.id)).toList();
    }
    final extra = query.isEmpty ? null : both();
    MoviePage page;
    try {
      page = await primary.timeout(const Duration(seconds: 6));
      if (query.isEmpty && page.movies.isNotEmpty) return page;
    } catch (_) {
      final fallback = await (extra ?? both());
      if (fallback.isEmpty) rethrow;
      return MoviePage(movies: fallback, hasMore: false);
    }
    final other = await (extra ?? both());
    final movies = page.movies.map((m) => match(m, other)).toList();
    final seen = movies.map((m) => m.imdbId).toSet();
    movies.addAll(
        other.where((m) => m.posterUrl.isNotEmpty && seen.add(m.imdbId)));
    return MoviePage(movies: movies, hasMore: page.hasMore);
  }
}
