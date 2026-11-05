import '../models/movie.dart';
import '../models/series_episode.dart';
import 'vidsrc_service.dart';

/// Public iframe integrations. Availability depends on the provider's catalogue.
enum MovieEmbedSource {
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

  bool get supportsPlaybackEvents => supportsCommands || this == vidSrcSh;

  Uri? movieUri(Movie movie, {EpisodeSelection? episode}) {
    final id = VidsrcService.movieId(movie);
    if (id == null) return null;
    final selected = episode ?? const EpisodeSelection();
    if (movie.isSeries && !selected.isValid) return null;
    final resourcePath = movie.isSeries
        ? '${this == vidSpark ? '/tv/' : '/embed/tv/'}$id/${selected.season}/${selected.episode}'
        : '$path$id';
    return Uri.https(
        host,
        resourcePath,
        this == vidSpark
            ? {'theme': '7C3AED'}
            : this == vidSrcSh
                ? {'ds_lang': 'en,ru'}
                : null);
  }
}
