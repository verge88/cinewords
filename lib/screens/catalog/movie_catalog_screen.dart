import 'dart:async';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:shimmer/shimmer.dart';
import '../../models/movie.dart';
import '../../services/kinopoisk_service.dart';
import '../../services/archive_org_service.dart';
import 'movie_detail_screen.dart';
import 'searxng_video_tab.dart';

/// Источники каталога.
///
/// [kinopoisk] и [archive] отдают список [Movie] и рисуются общей
/// сеткой постеров. [searxng] — метапоиск видео через SearXNG Search API
/// (https://docs.searxng.org/dev/search_api.html); у него своя выдача,
/// своя поисковая строка и своя пагинация, поэтому вкладка выносится
/// в отдельный виджет [SearxngVideoTab].
enum CatalogSource { kinopoisk, archive, searxng }

enum CatalogMediaType { movies, series }

class MovieCatalogScreen extends StatefulWidget {
  const MovieCatalogScreen({super.key, this.catalogService});
  final KinopoiskService? catalogService;

  @override
  State<MovieCatalogScreen> createState() => _MovieCatalogScreenState();
}

class _MovieCatalogScreenState extends State<MovieCatalogScreen> {
  late final KinopoiskService _kinopoisk;
  final ArchiveOrgService _archive = ArchiveOrgService();
  final TextEditingController _searchController = TextEditingController();
  CatalogSource _source = CatalogSource.kinopoisk;
  CatalogMediaType _mediaType = CatalogMediaType.movies;
  int _requestGeneration = 0;
  List<Movie> _movies = [];
  bool _isLoading = true;
  String? _error;

  // Debounce поискового ввода фильмов.
  Timer? _searchDebounce;
  String _lastSearchQuery = '';
  static const _searchDebounceDuration = Duration(milliseconds: 400);

  /// true — активна вкладка SearXNG: сетка постеров и поисковая строка
  /// каталога не используются.
  bool get _isSearxng => _source == CatalogSource.searxng;

  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      if (_lastSearchQuery.isNotEmpty) {
        _lastSearchQuery = '';
        _loadTrending();
      }
      return;
    }
    _searchDebounce = Timer(_searchDebounceDuration, () {
      if (!mounted) return;
      if (trimmed == _lastSearchQuery) return;
      _lastSearchQuery = trimmed;
      _searchMovies(trimmed);
    });
  }

  Future<List<Movie>> _trending() => _source == CatalogSource.kinopoisk
      ? _kinopoisk.getTrendingMovies(
          series: _mediaType == CatalogMediaType.series)
      : _archive.getTrendingMovies();

  Future<List<Movie>> _search(String q) => _source == CatalogSource.kinopoisk
      ? _kinopoisk.searchMovies(q,
          series: _mediaType == CatalogMediaType.series)
      : _archive.searchMovies(q);

  @override
  void initState() {
    super.initState();
    _kinopoisk = widget.catalogService ?? KinopoiskService();
    _loadTrending();
  }

  Future<void> _loadTrending() async {
    // На вкладке SearXNG каталог фильмов не грузим — данные там свои.
    if (_isSearxng) return;
    final generation = ++_requestGeneration;

    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final movies = await _trending();
      if (mounted && generation == _requestGeneration) {
        setState(() {
          _movies = movies;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted && generation == _requestGeneration) {
        setState(() {
          _error = e.toString();
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _searchMovies(String query) async {
    if (query.isEmpty) {
      _loadTrending();
      return;
    }
    final generation = ++_requestGeneration;
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final movies = await _search(query);
      if (mounted && generation == _requestGeneration) {
        setState(() {
          _movies = movies;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted && generation == _requestGeneration) {
        setState(() {
          _error = e.toString();
          _isLoading = false;
        });
      }
    }
  }

  void _onSourceChanged(Set<CatalogSource> selection) {
    final next = selection.first;
    if (next == _source) return;

    _searchDebounce?.cancel();

    _requestGeneration++;

    setState(() {
      _source = next;
      _searchController.clear();
      _lastSearchQuery = '';
    });

    if (next == CatalogSource.searxng) {
      // Сбрасываем состояние загрузки каталога, чтобы при возврате
      // на Kinopoisk/Archive не мелькала старая ошибка.
      setState(() {
        _isLoading = false;
        _error = null;
      });
      return;
    }

    _loadTrending();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Фильмы и сериалы'),
        bottom: PreferredSize(
          // Без поисковой строки каталога панель ниже.
          preferredSize: Size.fromHeight(_isSearxng
              ? 56
              : _source == CatalogSource.kinopoisk
                  ? 176
                  : 120),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            child: Column(
              children: [
                SegmentedButton<CatalogSource>(
                  segments: const [
                    ButtonSegment(
                      value: CatalogSource.kinopoisk,
                      label: Text('Kinopoisk'),
                      icon: Icon(Icons.movie_filter_outlined),
                    ),
                    ButtonSegment(
                      value: CatalogSource.archive,
                      label: Text('Archive.org'),
                      icon: Icon(Icons.public),
                    ),
                    ButtonSegment(
                      value: CatalogSource.searxng,
                      label: Text('Видео'),
                      icon: Icon(Icons.video_library_outlined),
                    ),
                  ],
                  selected: {_source},
                  onSelectionChanged: _onSourceChanged,
                ),
                if (_source == CatalogSource.kinopoisk) ...[
                  const SizedBox(height: 8),
                  SegmentedButton<CatalogMediaType>(
                    segments: const [
                      ButtonSegment(
                          value: CatalogMediaType.movies,
                          icon: Icon(Icons.movie_outlined),
                          label: Text('Фильмы')),
                      ButtonSegment(
                          value: CatalogMediaType.series,
                          icon: Icon(Icons.tv_rounded),
                          label: Text('Сериалы')),
                    ],
                    selected: {_mediaType},
                    onSelectionChanged: (selection) {
                      if (selection.first == _mediaType) return;
                      _searchDebounce?.cancel();
                      setState(() => _mediaType = selection.first);
                      final query = _searchController.text.trim();
                      if (query.isEmpty) {
                        _loadTrending();
                      } else {
                        _searchMovies(query);
                      }
                    },
                  ),
                ],
                if (!_isSearxng) ...[
                  const SizedBox(height: 8),
                  SearchBar(
                    controller: _searchController,
                    hintText: _source == CatalogSource.kinopoisk &&
                            _mediaType == CatalogMediaType.series
                        ? 'Найти сериал…'
                        : 'Найти фильм…',
                    onChanged: _onSearchChanged,
                    onSubmitted: (q) {
                      _searchDebounce?.cancel();
                      final trimmed = q.trim();
                      if (trimmed.isEmpty || trimmed == _lastSearchQuery) {
                        return;
                      }
                      _lastSearchQuery = trimmed;
                      _searchMovies(trimmed);
                    },
                    leading: const Icon(Icons.search),
                    trailing: [
                      if (_searchController.text.isNotEmpty)
                        IconButton(
                          icon: const Icon(Icons.clear),
                          onPressed: () {
                            _searchDebounce?.cancel();
                            _searchController.clear();
                            _lastSearchQuery = '';
                            _loadTrending();
                          },
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      body: _isSearxng
          ? const SearxngVideoTab()
          : _isLoading
              ? _buildShimmerGrid()
              : _error != null
                  ? _buildError()
                  : _movies.isEmpty
                      ? _buildEmpty()
                      : GridView.builder(
                          padding: const EdgeInsets.all(16),
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 2,
                            childAspectRatio: 0.7,
                            mainAxisSpacing: 16,
                            crossAxisSpacing: 16,
                          ),
                          itemCount: _movies.length,
                          itemBuilder: (context, index) {
                            final movie = _movies[index];
                            return _MovieCard(movie: movie);
                          },
                        ),
    );
  }

  Widget _buildShimmerGrid() {
    return GridView.builder(
      padding: const EdgeInsets.all(16),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        childAspectRatio: 0.7,
        mainAxisSpacing: 16,
        crossAxisSpacing: 16,
      ),
      itemCount: 6,
      itemBuilder: (context, index) => Shimmer.fromColors(
        baseColor: Colors.grey[300]!,
        highlightColor: Colors.grey[100]!,
        child: Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),
    );
  }

  Widget _buildError() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.error_outline, size: 48, color: Colors.grey),
          const SizedBox(height: 16),
          Text(_error ?? 'Unknown error'),
          const SizedBox(height: 16),
          ElevatedButton(
            onPressed: _loadTrending,
            child: const Text('Retry'),
          ),
        ],
      ),
    );
  }

  Widget _buildEmpty() {
    return Center(
      child: Text(_source == CatalogSource.kinopoisk &&
              _mediaType == CatalogMediaType.series
          ? 'Сериалы не найдены'
          : 'Фильмы не найдены'),
    );
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    if (widget.catalogService == null) _kinopoisk.dispose();
    _archive.dispose();
    _searchController.dispose();
    super.dispose();
  }
}

class _MovieCard extends StatelessWidget {
  final Movie movie;

  const _MovieCard({required this.movie});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => MovieDetailScreen(movie: movie),
          ),
        );
      },
      child: Hero(
        tag: 'movie-${movie.id}',
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Постер — кэшируется на диске, без повторных загрузок.
              if (movie.posterUrl.isNotEmpty)
                CachedNetworkImage(
                  imageUrl: movie.posterUrl,
                  fit: BoxFit.cover,
                  fadeInDuration: const Duration(milliseconds: 200),
                  placeholder: (_, __) => Container(color: Colors.grey[900]),
                  errorWidget: (_, __, ___) =>
                      Container(color: Colors.grey[900]),
                )
              else
                Container(color: Colors.grey[900]),

              // Градиент для читаемости заголовка.
              if (movie.isSeries)
                const Positioned(
                    top: 8,
                    left: 8,
                    child: Chip(
                        label: Text('Сериал'),
                        visualDensity: VisualDensity.compact)),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.transparent,
                      Colors.black.withValues(alpha: 0.8),
                    ],
                  ),
                ),
              ),

              Padding(
                padding: const EdgeInsets.all(12),
                child: Align(
                  alignment: Alignment.bottomLeft,
                  child: Text(
                    movie.title,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ).animate().fadeIn().scale();
  }
}
