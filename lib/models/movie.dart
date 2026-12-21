import 'package:equatable/equatable.dart';

import 'video_item.dart';
import 'series_episode.dart';

class Movie extends Equatable {
  final MovieInfo info;
  final int id;
  final String title;
  final String overview;
  final String posterUrl;
  final String backdropUrl;
  final String releaseDate;
  final double voteAverage;
  final bool isSeries;
  final List<SeriesSeason> seasons;

  /// IMDb ID в формате tt1234567.
  ///
  /// Используется VidSpark и SubDL.
  final String? imdbId;

  /// TMDB ID.
  ///
  /// Используется как резервный идентификатор VidSpark
  /// и основной идентификатор для загрузки субтитров.
  final int? tmdbId;

  /// Идентификатор фильма на archive.org.
  ///
  /// Если указан, фильм воспроизводится через media_kit
  /// по прямому URL, без VidSpark.
  final String? archiveId;

  const Movie({
    this.info = const MovieInfo(),
    required this.id,
    required this.title,
    required this.overview,
    required this.posterUrl,
    required this.backdropUrl,
    required this.releaseDate,
    required this.voteAverage,
    this.isSeries = false,
    this.seasons = const [],
    this.imdbId,
    this.tmdbId,
    this.archiveId,
  });

  /// Парсинг ответа kinopoisk.dev v1.4.
  factory Movie.fromKinopoisk(Map<String, dynamic> json) {
    final rating = json['rating'] as Map<String, dynamic>?;
    final poster = json['poster'] as Map<String, dynamic>?;
    final backdrop = json['backdrop'] as Map<String, dynamic>?;
    final externalId = json['externalId'] as Map<String, dynamic>?;
    final seasons = (json['seasonsInfo'] as List? ?? [])
        .whereType<Map>()
        .map((s) => SeriesSeason.fromJson(Map<String, dynamic>.from(s)))
        .where((s) => s.number > 0)
        .toList()
      ..sort((a, b) => a.number.compareTo(b.number));

    double bestRating() {
      final kinopoisk = (rating?['kp'] as num?)?.toDouble() ?? 0;

      final imdb = (rating?['imdb'] as num?)?.toDouble() ?? 0;

      return kinopoisk > 0 ? kinopoisk : imdb;
    }

    return Movie(
      info: MovieInfo.fromJson(json),
      id: json['id'] as int,
      title: (json['name'] as String?)?.isNotEmpty == true
          ? json['name'] as String
          : (json['alternativeName'] as String? ?? ''),
      overview: json['description'] as String? ??
          json['shortDescription'] as String? ??
          '',
      posterUrl:
          poster?['url'] as String? ?? poster?['previewUrl'] as String? ?? '',
      backdropUrl:
          backdrop?['url'] as String? ?? poster?['url'] as String? ?? '',
      releaseDate: json['year']?.toString() ?? '',
      voteAverage: bestRating(),
      isSeries: json['isSeries'] == true ||
          const ['tv-series', 'animated-series'].contains(json['type']) ||
          seasons.isNotEmpty,
      seasons: seasons,
      imdbId: externalId?['imdb']?.toString().trim(),
      tmdbId: int.tryParse('${externalId?['tmdb']}'),
    );
  }

  /// VidSpark поддерживает как IMDb, так и TMDB ID.
  ///
  /// IMDb используется в первую очередь.
  String get _vidSparkId {
    final imdb = imdbId?.trim();

    if (imdb != null && RegExp(r'^tt\d+$').hasMatch(imdb)) {
      return imdb;
    }

    return (tmdbId ?? 0) > 0 ? tmdbId.toString() : '';
  }

  Movie withPlaybackIds(Movie other) => Movie(
      id: id,
      title: title,
      overview: overview,
      posterUrl: posterUrl,
      backdropUrl: backdropUrl,
      releaseDate: releaseDate,
      voteAverage: voteAverage,
      isSeries: isSeries,
      seasons: seasons,
      info: info,
      archiveId: archiveId,
      imdbId: RegExp(r'^tt\d+$').hasMatch(imdbId ?? '') ? imdbId : other.imdbId,
      tmdbId: (tmdbId ?? 0) > 0 ? tmdbId : other.tmdbId);

  bool get isPlayable {
    if (archiveId != null && archiveId!.trim().isNotEmpty) {
      return true;
    }

    return _vidSparkId.isNotEmpty;
  }

  VideoItem toVideoItem({EpisodeSelection? episode}) {
    final vidSparkId = _vidSparkId;
    final selected = isSeries ? episode ?? const EpisodeSelection() : null;
    if (selected != null && !selected.isValid) {
      throw ArgumentError.value(
          episode, 'episode', 'Season and episode must be positive');
    }

    return VideoItem(
      id: selected == null
          ? 'kp_movie_$id'
          : 'kp_tv_${id}_s${selected.season}_e${selected.episode}',

      // PlayerProvider использует это поле как TMDB ID
      // при загрузке субтитров фильма.
      youtubeId: tmdbId?.toString() ?? '',

      imdbId: imdbId,
      title: selected == null ? title : '$title · ${selected.code}',
      seasonNumber: selected?.season,
      episodeNumber: selected?.episode,

      // Оставляем vidapi для совместимости с PlayerProvider:
      // при таком sourceType загружаются субтитры фильма.
      sourceType: 'vidapi',

      videoUrl: vidSparkId.isEmpty
          ? null
          : Uri.https(
              'vidspark.to',
              selected == null
                  ? '/movie/$vidSparkId'
                  : '/tv/$vidSparkId/${selected.season}/${selected.episode}',
              const {
                'theme': '7C3AED',
              },
            ).toString(),

      description: overview,
      thumbnailUrl: posterUrl,
      durationSec: 0,
    );
  }

  @override
  List<Object?> get props => [
        id,
        title,
        imdbId,
        tmdbId,
        archiveId,
        isSeries,
        seasons,
      ];
}

String _value(dynamic value) => value is String ? value.trim() : '';

class MovieCredit {
  final String name, role, image;
  const MovieCredit(this.name, this.role, this.image);
}

class MovieInfo {
  final List<MovieCredit> cast, crew, studios;
  final List<String> genres, countries, networks;
  final String originalTitle, runtime, age;
  const MovieInfo(
      {this.cast = const [],
      this.crew = const [],
      this.studios = const [],
      this.genres = const [],
      this.countries = const [],
      this.networks = const [],
      this.originalTitle = '',
      this.runtime = '',
      this.age = ''});

  factory MovieInfo.fromJson(Map<String, dynamic> json) {
    Iterable<Map> entries(dynamic v) =>
        v is List ? v.whereType<Map>() : const [];
    String name(Map p) =>
        _value(p['name']).isNotEmpty ? _value(p['name']) : _value(p['enName']);
    List<String> names(dynamic v) =>
        entries(v).map(name).where((n) => n.isNotEmpty).toSet().toList();
    const jobs = {
      'director': 'Режиссёр',
      'writer': 'Сценарист',
      'operator': 'Оператор',
      'composer': 'Композитор',
      'producer': 'Продюсер',
      'designer': 'Художник',
      'editor': 'Монтаж',
      'voice_actor': 'Озвучка'
    };
    final cast = <MovieCredit>[],
        crew = <MovieCredit>[],
        studios = <MovieCredit>[];
    final seen = <String>{};
    for (final p in entries(json['persons'])) {
      final job = _value(p['enProfession']).toLowerCase();
      final profession = _value(p['profession']);
      final actor = job == 'actor' ||
          profession.toLowerCase().startsWith('актер') ||
          profession.toLowerCase().startsWith('актёр');
      final role = actor ? _value(p['description']) : jobs[job] ?? profession;
      if (name(p).isEmpty || !seen.add('${p['id'] ?? name(p)}:$job:$role')) {
        continue;
      }
      (actor ? cast : crew).add(MovieCredit(name(p), role, _value(p['photo'])));
    }
    int order(MovieCredit c) => c.role.startsWith('Режисс')
        ? 0
        : c.role.startsWith('Сценар')
            ? 1
            : 2;
    crew.sort((a, b) => order(a).compareTo(order(b)));
    for (final s in entries(json['productionCompanies'])) {
      final logo = s['logo'];
      final url = _value(s['url']);
      if (name(s).isNotEmpty) {
        studios.add(MovieCredit(name(s), '',
            url.isNotEmpty ? url : _value(logo is Map ? logo['url'] : logo)));
      }
    }
    final networks = json['networks'];
    final minutes = json['seriesLength'] ?? json['movieLength'];
    final age = json['ageRating'];
    return MovieInfo(
        cast: cast,
        crew: crew,
        studios: studios,
        genres: names(json['genres']),
        countries: names(json['countries']),
        networks: names(networks is Map ? networks['items'] : networks),
        originalTitle: _value(json['alternativeName']),
        runtime: minutes is num && minutes > 0 ? '${minutes.toInt()} мин' : '',
        age: age is num ? '${age.toInt()}+' : '');
  }
}
