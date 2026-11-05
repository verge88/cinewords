import 'package:cached_network_image/cached_network_image.dart';
import 'package:cinewords/screens/catalog/vidsrc_player_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import '../../models/movie.dart';
import '../../models/series_episode.dart';
import '../../widgets/series_episode_picker.dart';
import 'movie_player_screen.dart';

class MovieDetailScreen extends StatefulWidget {
  final Movie movie;
  final SeasonsLoader? loadSeasons;

  const MovieDetailScreen({super.key, required this.movie, this.loadSeasons});

  @override
  State<MovieDetailScreen> createState() => _MovieDetailScreenState();
}

class _MovieDetailScreenState extends State<MovieDetailScreen> {
  EpisodeSelection _episode = const EpisodeSelection();
  bool _episodeValid = true;
  Movie get movie => widget.movie;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            expandedHeight: 400,
            pinned: true,
            flexibleSpace: FlexibleSpaceBar(
              background: Hero(
                tag: 'movie-${movie.id}',
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (movie.backdropUrl.isNotEmpty)
                      CachedNetworkImage(
                        imageUrl: movie.backdropUrl,
                        fit: BoxFit.cover,
                        placeholder: (_, __) =>
                            Container(color: Colors.grey[900]),
                        errorWidget: (_, __, ___) =>
                            Container(color: Colors.grey[900]),
                      )
                    else
                      Container(color: Colors.grey[900]),
                    Container(
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.transparent,
                            Colors.black,
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(20.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          movie.title,
                          style: tt.headlineMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: cs.onSurface,
                          ),
                        ).animate().fadeIn().slideX(),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: Colors.amber,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.star,
                                size: 16, color: Colors.black),
                            const SizedBox(width: 4),
                            Text(
                              movie.voteAverage.toStringAsFixed(1),
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                color: Colors.black,
                              ),
                            ),
                          ],
                        ),
                      ).animate().fadeIn().scale(),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '${movie.isSeries ? 'Сериал' : 'Фильм'} · ${movie.releaseDate}',
                    style: tt.bodyMedium?.copyWith(color: Colors.grey),
                  ).animate().fadeIn(delay: 100.ms),
                  const SizedBox(height: 24),
                  Text(
                    'Описание',
                    style: tt.titleLarge?.copyWith(fontWeight: FontWeight.bold),
                  ).animate().fadeIn(delay: 200.ms),
                  const SizedBox(height: 8),
                  Text(
                    movie.overview,
                    style: tt.bodyLarge?.copyWith(height: 1.5),
                  ).animate().fadeIn(delay: 300.ms),
                  const SizedBox(height: 40),
                  if (movie.isSeries) ...[
                    SeriesEpisodePicker(
                        movie: movie,
                        selection: _episode,
                        loadSeasons: widget.loadSeasons,
                        onValidityChanged: (valid) =>
                            setState(() => _episodeValid = valid),
                        onChanged: (episode) =>
                            setState(() => _episode = episode)),
                    const SizedBox(height: 24),
                  ],
                  Column(
                    children: [
                      SizedBox(
                        width: double.infinity,
                        height: 56,
                        child: ElevatedButton.icon(
                          onPressed: movie.isPlayable && _episodeValid
                              ? () {
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => VidsrcPlayerScreen(
                                        movie: movie,
                                        showReplicas: true,
                                        initialEpisode: _episode,
                                      ),
                                    ),
                                  );
                                }
                              : null,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: cs.primary,
                            foregroundColor: cs.onPrimary,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                          icon: const Icon(Icons.ondemand_video),
                          label: Text(
                            movie.isSeries
                                ? 'Смотреть ${_episode.code}'
                                : 'Смотреть фильм',
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        height: 56,
                        child: OutlinedButton.icon(
                          onPressed: movie.isPlayable && _episodeValid
                              ? () {
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => MoviePlayerScreen(
                                          movie: movie, episode: _episode),
                                    ),
                                  );
                                }
                              : null,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: cs.primary,
                            side: BorderSide(color: cs.primary),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                          icon: const Icon(Icons.subtitles_outlined),
                          label: const Text(
                            'Смотреть с репликами',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                      if (!movie.isPlayable) ...[
                        const SizedBox(height: 10),
                        Text(
                          'VidSrc недоступен: у фильма отсутствует IMDb/TMDB ID',
                          style: tt.bodySmall?.copyWith(color: Colors.grey),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ],
                  ).animate().fadeIn(delay: 400.ms).scale(),
                  const SizedBox(height: 40),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
