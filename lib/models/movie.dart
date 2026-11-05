import 'package:equatable/equatable.dart';

import 'video_item.dart';
import 'series_episode.dart';

class Movie extends Equatable {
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
      imdbId: externalId?['imdb'] as String?,
      tmdbId: (externalId?['tmdb'] as num?)?.toInt(),
    );
  }

  /// VidSpark поддерживает как IMDb, так и TMDB ID.
  ///
  /// IMDb используется в первую очередь.
  String get _vidSparkId {
    final imdb = imdbId?.trim();

    if (imdb != null && imdb.isNotEmpty) {
      return imdb;
    }

    return tmdbId?.toString() ?? '';
  }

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
