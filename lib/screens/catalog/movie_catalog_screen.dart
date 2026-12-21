import 'dart:async';
import '../../widgets/catalog_thumbnail.dart';
import 'package:flutter/material.dart';
import '../../models/movie.dart';
import '../../models/movie_page.dart';
import '../../widgets/tab_chrome.dart';
import '../../services/kinopoisk_service.dart';
import '../../services/cinemeta_service.dart';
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
  final FocusNode _searchFocus = FocusNode();
  final ScrollController _scrollController = ScrollController();
  CatalogSource _source = CatalogSource.kinopoisk;
  String? _selectedGenre;
  bool _isSearchOpen = false;
  int _requestGeneration = 0;
  List<Movie> _movies = [];
  bool _isLoading = true;
  bool _isLoadingMore = false;
  bool _hasMore = true;
  int _page = 1;
  String? _error;
  String? _loadMoreError;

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

  Future<MoviePage> _fetchPage(int page, String query) {
    if (_source == CatalogSource.kinopoisk) {
      final primary = query.isEmpty
          ? _kinopoisk.getTrendingMoviesPage(page: page)
          : _kinopoisk.searchMoviesPage(query, page: page);
      return page == 1 ? CinemetaService.supplement(primary, query) : primary;
    }
    return query.isEmpty
        ? _archive.getTrendingMoviesPage(page: page)
        : _archive.searchMoviesPage(query, page: page);
  }

  @override
  void initState() {
    super.initState();
    _kinopoisk = widget.catalogService ?? KinopoiskService();
    _scrollController.addListener(_onScroll);
    _loadTrending();
  }

  Future<void> _loadTrending() async {
    // На вкладке SearXNG каталог фильмов не грузим — данные там свои.
    if (_isSearxng) return;
    final generation = ++_requestGeneration;

    setState(() {
      _isLoading = true;
      _isLoadingMore = false;
      _hasMore = true;
      _page = 1;
      _loadMoreError = null;
      _error = null;
    });
    try {
      final result = await _fetchPage(1, '');
      if (mounted && generation == _requestGeneration) {
        setState(() {
          _movies = result.movies;
          _hasMore = result.hasMore;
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
      _isLoadingMore = false;
      _hasMore = true;
      _page = 1;
      _loadMoreError = null;
      _error = null;
    });
    try {
      final result = await _fetchPage(1, query);
      if (mounted && generation == _requestGeneration) {
        setState(() {
          _movies = result.movies;
          _hasMore = result.hasMore;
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

  void _onScroll() {
    if (!_scrollController.hasClients || _isLoading || _isLoadingMore) return;
    if (_scrollController.position.extentAfter < 600) {
      unawaited(_loadMore());
    }
  }

  Future<void> _loadMore() async {
    if (_isLoading || _isLoadingMore || !_hasMore || _isSearxng) return;
    final generation = _requestGeneration;
    final nextPage = _page + 1;
    final query = _lastSearchQuery;
    setState(() {
      _isLoadingMore = true;
      _loadMoreError = null;
    });
    try {
      final result = await _fetchPage(nextPage, query);
      if (!mounted || generation != _requestGeneration) return;
      final seenIds = _movies.map((movie) => movie.id).toSet();
      final external = _movies
          .where((m) => m.id < 0)
          .map((m) => m.imdbId)
          .whereType<String>()
          .toSet();
      setState(() {
        _movies = [
          ..._movies,
          ...result.movies.where((movie) =>
              seenIds.add(movie.id) && !external.contains(movie.imdbId)),
        ];
        _page = nextPage;
        _hasMore = result.hasMore;
        _isLoadingMore = false;
      });
    } catch (e) {
      if (mounted && generation == _requestGeneration) {
        setState(() {
          _loadMoreError = e.toString();
          _isLoadingMore = false;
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
      _selectedGenre = null;
      _isSearchOpen = false;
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

  Future<void> _showGenreFilter() async {
    final selected = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final genre in _genres)
              ListTile(
                title: Text(genre.isEmpty ? 'Все жанры' : genre),
                trailing: (_selectedGenre ?? '') == genre
                    ? const Icon(Icons.check_rounded)
                    : null,
                onTap: () => Navigator.pop(context, genre),
              ),
          ],
        ),
      ),
    );
    if (selected != null && mounted) {
      setState(() => _selectedGenre = selected.isEmpty ? null : selected);
    }
  }

  void _toggleSearch() {
    if (_isSearchOpen) {
      _searchDebounce?.cancel();
      _searchFocus.unfocus();
      _searchController.clear();
      _lastSearchQuery = '';
      setState(() => _isSearchOpen = false);
      _loadTrending();
      return;
    }
    setState(() => _isSearchOpen = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _searchFocus.requestFocus();
    });
  }

  @override
  Widget build(BuildContext context) {
    final bottomNavigationVisible = BottomNavigationScope.visibleOf(context);
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
    final fabBottomPadding = bottomNavigationVisible
        ? TabNavigation.mobileBarContentHeight +
            (bottomInset < 8 ? 8 : bottomInset)
        : 0.0;
    final movies = _selectedGenre == null || _source != CatalogSource.kinopoisk
        ? _movies
        : _movies
            .where((movie) => movie.info.genres.any((genre) =>
                genre.toLowerCase() == _selectedGenre!.toLowerCase()))
            .toList();
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 72,
        titleSpacing: 20,
        flexibleSpace: const FrostedHeader(),
        title: TabHeading(_isSearxng ? 'Поиск видео' : 'Кинотека'),
        actions: [
          PopupMenuButton<CatalogSource>(
              tooltip: 'Источник каталога',
              initialValue: _source,
              onSelected: (source) => _onSourceChanged({source}),
              itemBuilder: (_) => [
                    for (final entry in _sources.entries)
                      CheckedPopupMenuItem(
                          value: entry.key,
                          checked: entry.key == _source,
                          child: Text(entry.value))
                  ],
              child: Chip(
                  label: Text(_sources[_source]!,
                      style: Theme.of(context).textTheme.labelMedium),
                  avatar: const Icon(Icons.expand_more_rounded, size: 18))),
          const SizedBox(width: 16),
        ],
        bottom: _isSearxng ||
                (_source != CatalogSource.kinopoisk && !_isSearchOpen)
            ? null
            : PreferredSize(
                preferredSize: Size.fromHeight(
                    _source == CatalogSource.kinopoisk
                        ? (_isSearchOpen ? 118 : 58)
                        : (_isSearchOpen ? 64 : 0)),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_source == CatalogSource.kinopoisk)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: ActionChip(
                            avatar:
                                const Icon(Icons.filter_list_rounded, size: 18),
                            label: Text(_selectedGenre ?? 'Все жанры'),
                            onPressed: _showGenreFilter,
                          ),
                        ),
                      if (_isSearchOpen) ...[
                        if (_source == CatalogSource.kinopoisk)
                          const SizedBox(height: 2),
                        SearchBar(
                          constraints: const BoxConstraints(
                              minHeight: 50, maxHeight: 50),
                          elevation: const WidgetStatePropertyAll(0),
                          controller: _searchController,
                          focusNode: _searchFocus,
                          hintText: 'Найти фильм или сериал…',
                          onChanged: _onSearchChanged,
                          onSubmitted: (q) {
                            _searchDebounce?.cancel();
                            final trimmed = q.trim();
                            if (trimmed.isEmpty ||
                                trimmed == _lastSearchQuery) {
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
      floatingActionButton: _isSearxng
          ? null
          : AnimatedPadding(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              padding: EdgeInsets.only(bottom: fabBottomPadding),
              child: FloatingActionButton(
                onPressed: _toggleSearch,
                tooltip: _isSearchOpen ? 'Закрыть поиск' : 'Поиск',
                child: Icon(
                    _isSearchOpen ? Icons.close_rounded : Icons.search_rounded),
              ),
            ),
      body: _isSearxng
          ? const SearxngVideoTab()
          : _isLoading
              ? _buildLoadingGrid()
              : _error != null
                  ? _buildError()
                  : movies.isEmpty
                      ? _buildEmpty()
                      : GridView.builder(
                          controller: _scrollController,
                          padding: const EdgeInsets.all(16),
                          gridDelegate: _grid,
                          itemCount: movies.length +
                              (_isLoadingMore || _loadMoreError != null
                                  ? 1
                                  : 0),
                          itemBuilder: (context, index) {
                            if (index >= movies.length) {
                              return _buildLoadMoreFooter();
                            }
                            final movie = movies[index];
                            return _MovieCard(movie: movie);
                          },
                        ),
    );
  }

  static const _sources = {
    CatalogSource.kinopoisk: 'Kinopoisk',
    CatalogSource.archive: 'Archive.org',
    CatalogSource.searxng: 'Видео'
  };
  static const _genres = [
    '',
    'Боевик',
    'Драма',
    'Комедия',
    'Триллер',
    'Фантастика',
    'Приключения',
    'Мелодрама',
    'Криминал',
    'Детектив',
    'Ужасы',
    'Фэнтези',
    'Мультфильм',
    'Документальный',
    'Семейный',
  ];
  static const _grid = SliverGridDelegateWithMaxCrossAxisExtent(
      maxCrossAxisExtent: 235,
      childAspectRatio: .66,
      mainAxisSpacing: 16,
      crossAxisSpacing: 12);

  Widget _buildLoadingGrid() {
    return GridView.builder(
      padding: const EdgeInsets.all(16),
      gridDelegate: _grid,
      itemCount: 6,
      itemBuilder: (context, index) => DecoratedBox(
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(16),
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
            child: const Text('Повторить'),
          ),
        ],
      ),
    );
  }

  Widget _buildEmpty() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(_selectedGenre == null
              ? 'Ничего не найдено'
              : 'В жанре «$_selectedGenre» ничего не найдено'),
          if (_hasMore)
            TextButton(
              onPressed: () => unawaited(_loadMore()),
              child: const Text('Загрузить ещё'),
            ),
        ],
      ),
    );
  }

  Widget _buildLoadMoreFooter() {
    final error = _loadMoreError;
    if (error != null) {
      return Center(
        child: IconButton(
          tooltip: 'Не удалось загрузить. Повторить',
          onPressed: () => unawaited(_loadMore()),
          icon: const Icon(Icons.refresh_rounded),
        ),
      );
    }
    return const Center(child: CircularProgressIndicator());
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    if (widget.catalogService == null) _kinopoisk.dispose();
    _archive.dispose();
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }
}

class _MovieCard extends StatelessWidget {
  final Movie movie;

  const _MovieCard({required this.movie});

  @override
  Widget build(BuildContext context) {
    final placeholder = ColoredBox(
        color: Theme.of(context).colorScheme.surfaceContainerHigh,
        child: Icon(movie.isSeries ? Icons.tv_rounded : Icons.movie_outlined,
            size: 38, color: Theme.of(context).colorScheme.outline));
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
                CatalogThumbnail(
                  url: movie.posterUrl,
                  poster: true,
                  placeholder: placeholder,
                )
              else
                placeholder,

              const DecoratedBox(
                  decoration: BoxDecoration(
                      gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Colors.transparent, Color(0xF2000000)],
                          stops: [.35, 1]))),
              if (movie.voteAverage > 0)
                Positioned(
                    top: 10,
                    left: 10,
                    child: DecoratedBox(
                        decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: .77),
                            borderRadius: BorderRadius.circular(10)),
                        child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 5),
                            child: Row(children: [
                              const Icon(Icons.star_rounded,
                                  size: 14, color: Colors.white),
                              const SizedBox(width: 4),
                              Text(movie.voteAverage.toStringAsFixed(1),
                                  style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700)),
                            ])))),
              Positioned(
                  left: 12,
                  right: 12,
                  bottom: 13,
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(movie.title,
                            style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                                fontSize: 15,
                                height: 1.15),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis),
                        const SizedBox(height: 5),
                        Text(
                            [
                              if (movie.releaseDate.isNotEmpty)
                                movie.releaseDate.split('-').first,
                              movie.isSeries ? 'Сериал' : 'Фильм'
                            ].join('  ·  '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                color: Colors.white70, fontSize: 12)),
                      ])),
            ],
          ),
        ),
      ),
    );
  }
}
