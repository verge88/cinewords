import 'package:equatable/equatable.dart';

class EpisodeSelection extends Equatable {
  const EpisodeSelection({this.season = 1, this.episode = 1})
      : assert(season > 0),
        assert(episode > 0);
  final int season;
  final int episode;
  bool get isValid => season > 0 && episode > 0;
  String get code =>
      'S${season.toString().padLeft(2, '0')}E${episode.toString().padLeft(2, '0')}';
  String get label => 'Сезон $season · Серия $episode';
  static EpisodeSelection? fromPlayerInfo(Map info) {
    if (info['mediaType'] != 'tv') return null;
    int? number(dynamic value) {
      final parsed = num.tryParse('$value');
      return parsed != null &&
              parsed.isFinite &&
              parsed >= 1 &&
              parsed == parsed.toInt()
          ? parsed.toInt()
          : null;
    }

    final season = number(info['season']);
    final episode = number(info['episode']);
    return season == null || episode == null
        ? null
        : EpisodeSelection(season: season, episode: episode);
  }

  @override
  List<Object> get props => [season, episode];
}

class SeriesEpisode {
  const SeriesEpisode(
      {required this.number, this.name = '', this.previewUrl = ''});
  final int number;
  final String name;
  final String previewUrl;
  static String _preview(dynamic image) {
    if (image is Map) {
      final preview = image['previewUrl'];
      image = preview is String && preview.trim().isNotEmpty
          ? preview
          : image['url'];
    }
    return image is String ? image.trim() : '';
  }

  factory SeriesEpisode.fromJson(Map<String, dynamic> json) => SeriesEpisode(
        number: (json['number'] as num?)?.toInt() ?? 0,
        previewUrl: _preview(json['still'] ?? json['frame'] ?? json['poster']),
        name: (json['name'] as String?)?.trim().isNotEmpty == true
            ? json['name'] as String
            : json['enName'] as String? ?? '',
      );
}

class SeriesSeason {
  const SeriesSeason({required this.number, required this.episodes});
  final int number;
  final List<SeriesEpisode> episodes;

  factory SeriesSeason.fromJson(Map<String, dynamic> json) {
    final episodes = (json['episodes'] as List? ?? [])
        .whereType<Map>()
        .map((e) => SeriesEpisode.fromJson(Map<String, dynamic>.from(e)))
        .where((e) => e.number > 0);
    final unique = {for (final episode in episodes) episode.number: episode};
    // Compact movie metadata may expose counts without episode details.
    if (unique.isEmpty) {
      final count = (json['episodesCount'] as num?)?.toInt() ?? 0;
      for (var i = 1; i <= count; i++) {
        unique[i] = SeriesEpisode(number: i);
      }
    }
    return SeriesSeason(
        number: (json['number'] as num?)?.toInt() ?? 0,
        episodes: unique.values.toList()
          ..sort((a, b) => a.number.compareTo(b.number)));
  }
}
