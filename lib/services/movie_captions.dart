import 'dart:convert';

import '../models/subtitle_line.dart';
import '../models/video_item.dart';
import 'movie_providers/vdrk_subtitles.dart';
import 'source_captions.dart';

/// One lookup per playback. The two languages share the subtitle index.
class MovieCaptions {
  MovieCaptions(this.video, this.source);

  final VideoItem video;
  final SourceCaptions source;
  late final _index = _openSubtitles();

  Future<Map<String, Set<Uri>>> _openSubtitles() async {
    final imdb = video.imdbId?.trim().toLowerCase() ?? '';
    if (!RegExp(r'^tt\d{7,10}$').hasMatch(imdb)) return {};
    final season = video.seasonNumber, episode = video.episodeNumber;
    final path =
        video.isEpisode ? 'series/$imdb:$season:$episode' : 'movie/$imdb';
    final uri = Uri.https('opensubtitles-v3.strem.io', '/subtitles/$path.json');
    final tracks = <String, Set<Uri>>{};
    final forced = <String, Set<Uri>>{};
    try {
      final result =
          await source.client.get(uri).timeout(const Duration(seconds: 10));
      if (result.statusCode != 200 || result.bodyBytes.length > 2000000) {
        return {};
      }
      final data = jsonDecode(utf8.decode(result.bodyBytes));
      if (data is! Map || data['subtitles'] is! List) return {};
      for (final row in (data['subtitles'] as List).whereType<Map>()) {
        // Some releases in the index are season packs or forced-only tracks.
        if (video.isEpisode &&
            ((row['season'] != null && '${row['season']}' != '$season') ||
                (row['episode'] != null &&
                    '${row['episode']}' != '$episode'))) {
          continue;
        }
        final lang = const {'eng': 'en', 'rus': 'ru'}[row['lang']];
        if (lang == null || row['url'] is! String) continue;
        final url = Uri.tryParse(row['url'] as String);
        if (url == null ||
            url.scheme != 'https' ||
            url.userInfo.isNotEmpty ||
            url.port != 443 ||
            !RegExp(r'^subs\d*\.strem\.io$').hasMatch(url.host) ||
            !url.path.startsWith('/en/download/')) {
          continue;
        }
        final name = row['subtitleFileName']?.toString().toLowerCase() ?? '';
        final group = name.contains('forced') ? forced : tracks;
        (group[lang] ??= <Uri>{}).add(url);
      }
    } catch (_) {
      // The independent TMDB lookup can still succeed.
    }
    for (final entry in forced.entries) {
      (tracks[entry.key] ??= <Uri>{}).addAll(entry.value);
    }
    return tracks;
  }

  Future<List<SubtitleLine>> load(
      String language, bool Function() active) async {
    if ((video.seasonNumber == null) != (video.episodeNumber == null) ||
        (video.seasonNumber ?? 1) <= 0 ||
        (video.episodeNumber ?? 1) <= 0) {
      return [];
    }
    final candidates = (await _index)[language]?.take(3).toList() ?? <Uri>[];
    final tmdb = int.tryParse(video.youtubeId);
    if (!video.isEpisode && tmdb != null && tmdb > 0) {
      final direct = language == 'en' ? video.subtitleUrl : video.subtitleUrlRu;
      for (final track in VdrkSubtitles.buildSubtitles(tmdb)) {
        if (track.language == language && track.url != direct) {
          candidates.add(Uri.parse(track.url));
        }
      }
    }
    var best = <SubtitleLine>[];
    for (final url in candidates) {
      if (!active()) break;
      try {
        final lines = await source.read(url, video.id, language);
        if (lines.isEmpty) continue;
        // Forced subtitles can be unlabelled. If a long file has fewer than
        // four cues per minute, look for a fuller track but keep this one.
        final minutes = lines.last.endMs / Duration.millisecondsPerMinute;
        if (lines.length > best.length) best = lines;
        if (minutes < 10 || lines.length >= minutes * 4) break;
      } catch (_) {
        // A broken release should not prevent trying the next file.
      }
    }
    return best;
  }
}
