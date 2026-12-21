import 'package:flutter/foundation.dart';
import 'movie_providers/provider_base.dart';
import 'movie_providers/rivestream_provider.dart';
import 'movie_providers/vdrk_subtitles.dart';
import 'movie_providers/vidapi_provider.dart';

class MovieStreamService {
  static final List<MovieStreamProvider> _providers = [
    RivestreamProvider(),
    VidApiProvider(),
  ];

  static Future<MovieStream?> fetchStream({
    required int tmdbId,
    String? imdbId,
    int? season,
    int? episode,
  }) async {
    await for (final stream in candidates(
        tmdbId: tmdbId, imdbId: imdbId, season: season, episode: episode)) {
      return stream;
    }
    return null;
  }

  // Request the next API only if the previous one missed or failed to play.
  static Stream<MovieStream> candidates({
    required int? tmdbId,
    String? imdbId,
    int? season,
    int? episode,
  }) async* {
    if (tmdbId == null || tmdbId <= 0) {
      try {
        final result = await VidApiProvider().fetchStream(
            tmdbId: null,
            imdbId: imdbId?.trim(),
            season: season,
            episode: episode);
        if (result != null) yield result;
      } catch (e) {
        debugPrint('[MovieStream] VidApi IMDb ${e.runtimeType}');
      }
      return;
    }
    for (final p in _providers) {
      final timer = Stopwatch()..start();
      try {
        final stream = await p
            .fetchStream(
                tmdbId: tmdbId,
                imdbId: imdbId,
                season: season,
                episode: episode)
            .timeout(const Duration(seconds: 8));
        debugPrint(
            '[MovieStream] ${p.name} ${stream == null ? 'miss' : 'OK'} (${timer.elapsedMilliseconds}ms)');
        if (stream != null) {
          yield season == null ? _filmSubtitles(stream, tmdbId) : stream;
        }
      } catch (e) {
        debugPrint(
            '[MovieStream] ${p.name} ${e.runtimeType} (${timer.elapsedMilliseconds}ms)');
      }
    }
  }

  static MovieStream _filmSubtitles(MovieStream stream, int tmdbId) {
    final hasEn = stream.subtitleFor('en') != null;
    final hasRu = stream.subtitleFor('ru') != null;
    if (!hasEn || !hasRu) {
      final vdrk = VdrkSubtitles.buildSubtitles(tmdbId);
      final merged = <StreamSubtitle>[
        ...stream.subtitles,
        for (final s in vdrk)
          if (stream.subtitleFor(s.language) == null) s,
      ];
      stream = MovieStream(
        url: stream.url,
        headers: stream.headers,
        qualities: stream.qualities,
        subtitles: merged,
        audioLanguage: stream.audioLanguage,
        providerName: stream.providerName,
      );
      debugPrint(
          '[MovieStream] augmented subs with VDRK (en=${!hasEn}, ru=${!hasRu})');
    }
    return stream;
  }
}
