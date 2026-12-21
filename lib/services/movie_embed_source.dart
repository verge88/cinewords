import '../models/movie.dart';
import '../models/series_episode.dart';
import 'vidsrc_service.dart';

/// Public iframe integrations. Availability depends on the provider's catalogue.
enum MovieEmbedSource {
  superEmbed('SuperEmbed', 'multiembed.mov', '/directstream.php'),
  vidLink('VidLink', 'vidlink.pro', '/movie/'),
  binge('BingeAPI', 'bingeapi.st', '/embed/movie/'),
  vidSpark('VidSpark', 'vidspark.to', '/movie/', supportsCommands: true),
  vidSrc('VidSrc', 'vidsrc.to', '/embed/movie/'),
  vidSrcLink('VidSrc Link', 'vidsrc.link', '/embed/movie/'),
  vidSrcSh('VidSrc SH', 'vidsrc.sh', '/embed/movie/');

  const MovieEmbedSource(this.label, this.host, this.path,
      {this.supportsCommands = false});

  final String label;
  final String host;
  final String path;
  final bool supportsCommands;

  bool get supportsPlaybackEvents =>
      supportsCommands || this == vidSrcSh || this == binge || this == vidLink;

  Uri? movieUri(Movie movie, {EpisodeSelection? episode}) {
    final id = VidsrcService.movieId(movie);
    if (id == null) return null;
    final selected = episode ?? const EpisodeSelection();
    if (movie.isSeries && !selected.isValid) return null;
    if (this == superEmbed) {
      return Uri.https(host, path, {
        'video_id': id,
        if (!id.startsWith('tt')) 'tmdb': '1',
        if (movie.isSeries) 's': '${selected.season}',
        if (movie.isSeries) 'e': '${selected.episode}',
      });
    }
    if (this == vidLink) {
      final tmdb = movie.tmdbId;
      if (tmdb == null || tmdb <= 0) return null;
      return Uri.https(
          host,
          movie.isSeries
              ? '/tv/$tmdb/${selected.season}/${selected.episode}'
              : '/movie/$tmdb',
          {'nextbutton': 'false'});
    }
    final resourcePath = movie.isSeries
        ? '${this == vidSpark ? '/tv/' : '/embed/tv/'}$id/${selected.season}/${selected.episode}'
        : '$path$id';
    return Uri.https(
        host,
        resourcePath,
        this == binge
            ? {'episodes': '0', 'next': '0', 'autonext': '0'}
            : this == vidSpark
                ? {'theme': '7C3AED'}
                : this == vidSrcSh
                    ? {'ds_lang': 'en,ru'}
                    : null);
  }
}
