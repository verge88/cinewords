import 'package:cached_network_image/cached_network_image.dart';
import 'package:provider/provider.dart';
import 'package:flutter/material.dart';
import '../../models/movie.dart';
import '../../providers/movie_player_preference.dart';
import '../../models/series_episode.dart';
import '../../widgets/series_episode_picker.dart';
import 'movie_player_screen.dart';
import '../../services/kinopoisk_service.dart';
import '../../services/cinemeta_service.dart';

class MovieDetailScreen extends StatefulWidget {
  final Movie movie;
  final SeasonsLoader? loadSeasons;

  final Future<Movie> Function(int)? loadDetails;
  const MovieDetailScreen(
      {super.key, required this.movie, this.loadSeasons, this.loadDetails});

  @override
  State<MovieDetailScreen> createState() => _MovieDetailScreenState();
}

class _MovieDetailScreenState extends State<MovieDetailScreen> {
  EpisodeSelection _episode = const EpisodeSelection();
  bool _episodeValid = true;
  Movie get movie => widget.movie;
  final _service = KinopoiskService();
  final _scroll = ScrollController();
  final _compact = ValueNotifier(false);
  Movie? _details;
  bool _failed = false;
  bool _loading = false;
  Future<void>? _detailsRequest;
  bool _waitingToPlay = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.offset > 48) _compact.value = true;
      if (_scroll.offset < 16) _compact.value = false;
    });
    if (movie.archiveId == null && movie.id > 0) _detailsRequest = _fetch();
  }

  Future<void> _fetch() async {
    _loading = true;
    _failed = false;
    try {
      final result =
          await (widget.loadDetails ?? _service.getMovieDetails)(movie.id);
      if (result.id == movie.id) _details = result;
    } catch (_) {
      _failed = true;
    }
    if (!mounted) return;
    if (!_playbackMovie.isPlayable) {
      try {
        final item = _details?.isSeries == movie.isSeries ? _details! : movie;
        final resolved = await CinemetaService.resolve(item);
        if (resolved.isPlayable) _details = resolved;
      } catch (_) {
        _failed = true;
      }
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  void dispose() {
    _scroll.dispose();
    _compact.dispose();
    _service.dispose();
    super.dispose();
  }

  Movie get _playbackMovie {
    final details = _details;
    return details != null &&
            details.isSeries == movie.isSeries &&
            movie.archiveId == null
        ? movie.withPlaybackIds(details)
        : movie;
  }

  @override
  Widget build(BuildContext context) {
    final source = context.watch<MoviePlayerPreference?>()?.useSource ?? false;
    Future<void> play(bool useSource) async {
      if (_loading &&
          (!movie.isPlayable || (!useSource && (movie.tmdbId ?? 0) <= 0))) {
        setState(() => _waitingToPlay = true);
        await _detailsRequest;
        if (!context.mounted) return;
        setState(() => _waitingToPlay = false);
        if (ModalRoute.of(context)?.isCurrent != true || !_episodeValid) return;
      }
      final playbackMovie = _playbackMovie;
      if (!playbackMovie.isPlayable) return;
      Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => MoviePlayerScreen(
                movie: playbackMovie, episode: _episode, useSource: useSource),
          ));
    }

    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    final info = _details?.info ?? movie.info;
    final overview = (_details?.overview.trim().isNotEmpty ?? false)
        ? _details!.overview
        : movie.overview;
    final backdrop = [_details?.backdropUrl, movie.backdropUrl, movie.posterUrl]
        .whereType<String>()
        .where((s) => s.isNotEmpty)
        .firstOrNull;
    final label = movie.isSeries ? 'Смотреть ${_episode.code}' : 'Смотреть';
    return Scaffold(
      floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,
      floatingActionButton: SafeArea(
          top: false,
          bottom: false,
          child: ValueListenableBuilder<bool>(
              valueListenable: _compact,
              builder: (context, compact, _) => AnimatedContainer(
                  duration: const Duration(milliseconds: 240),
                  curve: Curves.easeOutCubic,
                  width: compact
                      ? 58
                      : MediaQuery.sizeOf(context).width -
                          32 -
                          MediaQuery.paddingOf(context).horizontal,
                  height: 58,
                  child: Semantics(
                      label: compact ? label : null,
                      child: ElevatedButton(
                          key: const ValueKey('watch'),
                          onPressed: (_playbackMovie.isPlayable || _loading) &&
                                  _episodeValid &&
                                  !_waitingToPlay
                              ? () => play(source)
                              : null,
                          style: ElevatedButton.styleFrom(
                              backgroundColor: cs.primary,
                              foregroundColor: cs.onPrimary,
                              padding: EdgeInsets.zero,
                              minimumSize: Size.zero,
                              shape: const StadiumBorder(),
                              elevation: 6),
                          child: LayoutBuilder(
                              builder: (_, box) => Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        if (_waitingToPlay)
                                          const SizedBox.square(
                                              dimension: 24,
                                              child: CircularProgressIndicator(
                                                  strokeWidth: 2))
                                        else
                                          const Icon(Icons.play_arrow_rounded,
                                              size: 30),
                                        if (!compact && box.maxWidth > 180) ...[
                                          const SizedBox(width: 6),
                                          Flexible(
                                              child: Text(label,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                      fontSize: 17,
                                                      fontWeight:
                                                          FontWeight.w700)))
                                        ]
                                      ]))))))),
      body: CustomScrollView(
        controller: _scroll,
        slivers: [
          SliverAppBar(
            expandedHeight: backdrop == null
                ? 90
                : (MediaQuery.sizeOf(context).width * .68).clamp(210.0, 390.0),
            pinned: true,
            leading: Padding(
                padding: const EdgeInsets.all(6),
                child: Material(
                    color: cs.surface.withValues(alpha: .88),
                    shape: const CircleBorder(),
                    child: const BackButton())),
            flexibleSpace: FlexibleSpaceBar(
              background: Hero(
                tag: 'movie-${movie.id}',
                child: Stack(fit: StackFit.expand, children: [
                  ColoredBox(color: cs.surfaceContainerHigh),
                  if (backdrop != null)
                    CachedNetworkImage(
                        imageUrl: backdrop,
                        memCacheWidth: 1200,
                        fit: BoxFit.cover,
                        errorWidget: (_, __, ___) => Icon(Icons.movie_outlined,
                            size: 46, color: cs.outline)),
                  DecoratedBox(
                      decoration: BoxDecoration(
                          gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              stops: const [
                        0,
                        .45,
                        1
                      ],
                              colors: [
                        cs.surface.withValues(alpha: .32),
                        cs.surface.withValues(alpha: 0),
                        cs.surface
                      ]))),
                ]),
              ),
            ),
          ),
          SliverToBoxAdapter(
              child: Center(
                  child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                  20, 6, 20, 112 + MediaQuery.paddingOf(context).bottom),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (movie.voteAverage > 0)
                          Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 5),
                              decoration: BoxDecoration(
                                  color: cs.primary,
                                  borderRadius: BorderRadius.circular(12)),
                              child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.star_rounded,
                                        size: 16, color: cs.onPrimary),
                                    const SizedBox(width: 4),
                                    Text(movie.voteAverage.toStringAsFixed(1),
                                        style: tt.labelLarge
                                            ?.copyWith(color: cs.onPrimary))
                                  ])),
                        Text(movie.isSeries ? 'Сериал' : 'Фильм',
                            style: tt.titleSmall),
                        if (movie.releaseDate.isNotEmpty)
                          Text(movie.releaseDate,
                              style: tt.bodyMedium
                                  ?.copyWith(color: cs.onSurfaceVariant)),
                      ]),
                  const SizedBox(height: 12),
                  Text(movie.title,
                      style: tt.headlineLarge?.copyWith(
                          fontWeight: FontWeight.w800, letterSpacing: -.8)),
                  if (info.originalTitle.isNotEmpty &&
                      info.originalTitle != movie.title)
                    Text(info.originalTitle,
                        style: tt.titleMedium
                            ?.copyWith(color: cs.onSurfaceVariant)),
                  if (info.genres.isNotEmpty ||
                      info.runtime.isNotEmpty ||
                      info.age.isNotEmpty)
                    Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Wrap(spacing: 6, runSpacing: 6, children: [
                          for (final text in [
                            if (info.age.isNotEmpty) info.age,
                            if (info.runtime.isNotEmpty)
                              movie.isSeries
                                  ? '${info.runtime} / серия'
                                  : info.runtime,
                            ...info.genres
                          ])
                            DecoratedBox(
                                decoration: ShapeDecoration(
                                    shape: const StadiumBorder(),
                                    color: cs.surfaceContainerHighest),
                                child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 12, vertical: 6),
                                    child: Text(text, style: tt.labelMedium)))
                        ])),
                  const SizedBox(height: 24),
                  if (movie.isSeries) ...[
                    SeriesEpisodePicker(
                        movie: movie,
                        showPreviews: true,
                        selection: _episode,
                        loadSeasons: widget.loadSeasons,
                        onValidityChanged: (valid) =>
                            setState(() => _episodeValid = valid),
                        onChanged: (episode) =>
                            setState(() => _episode = episode)),
                    const SizedBox(height: 24),
                  ],
                  if (!_loading && !_playbackMovie.isPlayable)
                    const Text('Просмотр пока недоступен'),
                  if (overview.trim().isNotEmpty) ...[
                    Text('Описание', style: tt.titleLarge),
                    const SizedBox(height: 10),
                    Text(overview,
                        style: tt.bodyLarge?.copyWith(
                            height: 1.55, color: cs.onSurfaceVariant)),
                  ],
                  if (_loading)
                    const Padding(
                        padding: EdgeInsets.only(top: 24),
                        child: LinearProgressIndicator(minHeight: 2)),
                  if (_failed)
                    TextButton.icon(
                        icon: const Icon(Icons.refresh),
                        label: const Text('Загрузить подробности ещё раз'),
                        onPressed: () {
                          setState(() {
                            _detailsRequest = _fetch();
                          });
                        }),
                  if (info.cast.isNotEmpty) _Credits('В ролях', info.cast),
                  if (info.crew.isNotEmpty)
                    _Credits('Съёмочная группа', info.crew),
                  if (info.studios.isNotEmpty)
                    _Credits('Студии', info.studios, studio: true),
                  for (final row in [
                    ('Страна', info.countries),
                    ('Телеканалы и платформы', info.networks)
                  ])
                    if (row.$2.isNotEmpty)
                      Padding(
                          padding: const EdgeInsets.only(top: 22),
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(row.$1,
                                    style: tt.labelLarge
                                        ?.copyWith(color: cs.onSurfaceVariant)),
                                const SizedBox(height: 4),
                                Text(row.$2.join(' · '), style: tt.titleMedium)
                              ])),
                ],
              ),
            ),
          ))),
        ],
      ),
    );
  }
}

class _Credits extends StatelessWidget {
  const _Credits(this.title, this.people, {this.studio = false});
  final String title;
  final List<MovieCredit> people;
  final bool studio;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Padding(
        padding: const EdgeInsets.only(top: 28),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: theme.textTheme.titleLarge),
          const SizedBox(height: 14),
          SizedBox(
              height: 100 + MediaQuery.textScalerOf(context).scale(74),
              child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: people.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 12),
                  itemBuilder: (context, index) {
                    final person = people[index];
                    final fallback = ColoredBox(
                        color: cs.surfaceContainerHighest,
                        child: Icon(
                            studio
                                ? Icons.business_outlined
                                : Icons.person_outline_rounded,
                            size: 34,
                            color: cs.onSurfaceVariant));
                    return SizedBox(
                        width: studio ? 144 : 102,
                        child: Column(children: [
                          ClipRRect(
                              borderRadius:
                                  BorderRadius.circular(studio ? 18 : 48),
                              child: SizedBox(
                                  width: studio ? 144 : 88,
                                  height: 88,
                                  child: person.image.isEmpty
                                      ? fallback
                                      : ColoredBox(
                                          color: studio
                                              ? Colors.white
                                              : cs.surfaceContainerHigh,
                                          child: Padding(
                                              padding: EdgeInsets.all(
                                                  studio ? 12 : 0),
                                              child: CachedNetworkImage(
                                                  imageUrl: person.image,
                                                  memCacheWidth: 300,
                                                  fit: studio
                                                      ? BoxFit.contain
                                                      : BoxFit.cover,
                                                  alignment:
                                                      const Alignment(0, -.45),
                                                  errorWidget: (_, __, ___) =>
                                                      fallback))))),
                          const SizedBox(height: 8),
                          Text(person.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: theme.textTheme.labelLarge
                                  ?.copyWith(height: 1.25)),
                          if (person.role.isNotEmpty)
                            Text(person.role,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: theme.textTheme.bodySmall?.copyWith(
                                    height: 1.3, color: cs.onSurfaceVariant))
                        ]));
                  }))
        ]));
  }
}
