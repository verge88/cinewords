import 'dart:async';

import '../../widgets/catalog_thumbnail.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../models/searx_video.dart';
import '../../services/open_video_service.dart';
import '../../models/video_item.dart';
import '../player/player_screen.dart';
import 'searx_web_player_screen.dart';

/// Поиск видео по открытым каталогам и выбранному источнику.
class SearxngVideoTab extends StatefulWidget {
  const SearxngVideoTab({super.key});

  @override
  State<SearxngVideoTab> createState() => _SearxngVideoTabState();
}

class _SearxngVideoTabState extends State<SearxngVideoTab> {
  static const String _defaultQuery = 'trailer';

  static const List<(String, String)> _topics = [
    (_defaultQuery, 'Трейлеры'),
    ('space', 'Космос'),
    ('nature', 'Природа'),
    ('animation', 'Анимация'),
    ('full movie english subtitles', 'Полные фильмы'),
    ('ted talk', 'TED'),
    ('learn english lesson', 'Уроки английского'),
    ('movie scene english', 'Сцены из фильмов'),
    ('documentary english', 'Документальное'),
    ('interview english', 'Интервью'),
  ];

  OpenVideoService? _session;
  VideoSource? _source;
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  Timer? _debounce;
  static const Duration _debounceDelay = Duration(milliseconds: 450);

  final List<SearxVideo> _videos = [];
  String _query = _defaultQuery;
  int _page = 1;
  bool _hasMore = false;
  bool _isLoading = false;
  bool _isLoadingMore = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) => _search(_query));
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _searchController.dispose();
    _session?.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_hasMore || _isLoading || _isLoadingMore) return;
    final position = _scrollController.position;
    if (position.pixels >= position.maxScrollExtent - 500) _loadMore();
  }

  Future<void> _search(String query) async {
    if (!mounted) return;
    _session?.dispose();
    final service = OpenVideoService(source: _source);
    _session = service;
    setState(() {
      _isLoadingMore = false;
      _hasMore = false;
      _videos.clear();
      _query = query;
      _page = 1;
      _isLoading = true;
      _error = null;
    });

    try {
      final page = await service.searchVideos(query, onFirst: (items) {
        if (!mounted || service != _session) return;
        setState(() {
          _videos.addAll(items);
          _isLoading = false;
        });
      });
      if (!mounted || service != _session) return;
      setState(() {
        _videos
          ..clear()
          ..addAll(page.videos);
        _hasMore = page.hasMore;
        _isLoading = false;
      });
    } catch (error) {
      if (!mounted || service != _session) return;
      setState(() {
        _isLoading = false;
        _error = error.toString().replaceAll('Exception: ', '');
      });
    }
  }

  Future<void> _loadMore() async {
    final service = _session;
    if (service == null || _isLoadingMore || !_hasMore) return;
    setState(() => _isLoadingMore = true);

    try {
      final next = await service.searchVideos(_query, page: _page + 1);
      if (!mounted || service != _session) return;

      final seen = _videos.map((v) => v.youtubeId ?? v.url).toSet();

      setState(() {
        _videos
            .addAll(next.videos.where((v) => seen.add(v.youtubeId ?? v.url)));
        _page = next.page;
        _hasMore = next.hasMore;
        _isLoadingMore = false;
      });
    } catch (error) {
      if (!mounted || service != _session) return;
      // Ошибку доподгрузки не показываем на весь экран — просто
      // прекращаем пагинацию.
      debugPrint('[SearXNG] loadMore: $error');
      setState(() {
        _isLoadingMore = false;
        _hasMore = false;
      });
    }
  }

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    final trimmed = value.trim();

    _debounce = Timer(_debounceDelay, () {
      if (!mounted) return;
      final target = trimmed.isEmpty ? _defaultQuery : trimmed;
      if (target == _query) return;
      _search(target);
    });
  }

  void _open(SearxVideo video) {
    _debounce?.cancel();
    final stream = _session!.resolve(video).timeout(const Duration(seconds: 9));
    Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => FutureBuilder<VideoItem?>(
            future: stream,
            builder: (_, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return Scaffold(
                    appBar: AppBar(title: Text(video.title)),
                    body: const Center(child: CircularProgressIndicator()));
              }
              return snapshot.hasData
                  ? PlayerScreen(video: snapshot.data!)
                  : SearxWebPlayerScreen(video: video);
            },
          ),
        ));
  }

  Future<void> _searchInternet() async {
    final text = _searchController.text.trim();
    final query = text.isEmpty ? _query : text;
    final uri = Uri.https('yandex.ru', '/video/search', {'text': query});
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication) &&
        mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Не удалось открыть поиск в интернете')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 8),
          child: SearchBar(
            controller: _searchController,
            hintText: 'Название ролика или ссылка HTTPS',
            leading: PopupMenuButton<String>(
              tooltip: _source?.label ?? 'Источник видео',
              icon: Icon(
                  _source == null ? Icons.travel_explore : Icons.filter_alt),
              initialValue: _source?.name ?? 'all',
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'all', child: Text('Все источники')),
                for (final source
                    in VideoSource.values.where((source) => source.available))
                  PopupMenuItem(value: source.name, child: Text(source.label)),
              ],
              onSelected: (name) {
                _source =
                    name == 'all' ? null : VideoSource.values.byName(name);
                if (_debounce?.isActive == true) {
                  _debounce!.cancel();
                  final typed = _searchController.text.trim();
                  _search(typed.isEmpty ? _defaultQuery : typed);
                } else {
                  _search(_query);
                }
              },
            ),
            onChanged: _onSearchChanged,
            onSubmitted: (value) {
              _debounce?.cancel();
              final trimmed = value.trim();
              _search(trimmed.isEmpty ? _defaultQuery : trimmed);
            },
            trailing: [
              IconButton(
                tooltip: 'Поиск Яндекс Видео в интернете',
                icon: const Icon(Icons.language),
                onPressed: _searchInternet,
              ),
              if (_searchController.text.isNotEmpty)
                IconButton(
                  icon: const Icon(Icons.clear),
                  onPressed: () {
                    _debounce?.cancel();
                    _searchController.clear();
                    _search(_defaultQuery);
                  },
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                  onPressed: _searchInternet,
                  icon: const Icon(Icons.travel_explore, size: 18),
                  label:
                      const Text('Искать по всему интернету (Яндекс Видео)'))),
        ),
        SizedBox(
          height: 54,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            itemCount: _topics.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final (query, label) = _topics[index];
              return ChoiceChip(
                showCheckmark: false,
                label: Text(label),
                selected: _query == query,
                onSelected: (_) {
                  _debounce?.cancel();
                  _searchController.text = query;
                  _search(query);
                },
              );
            },
          ),
        ),
        Expanded(child: _buildBody()),
      ],
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.cloud_off_rounded,
                  size: 48,
                  color: Theme.of(context).colorScheme.onSurfaceVariant),
              const SizedBox(height: 12),
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: () => _search(_query),
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Повторить'),
              ),
            ],
          ),
        ),
      );
    }

    if (_videos.isEmpty) {
      return const Center(child: Text('Ничего не найдено'));
    }

    return RefreshIndicator(
      onRefresh: () => _search(_query),
      child: ListView.builder(
        controller: _scrollController,
        padding: const EdgeInsets.only(bottom: 24),
        itemCount: _videos.length + (_hasMore ? 1 : 0),
        itemBuilder: (context, index) {
          if (index >= _videos.length) {
            if (!_isLoadingMore) {
              return TextButton(
                  onPressed: _loadMore, child: const Text('Показать ещё'));
            }
            return const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(child: CircularProgressIndicator()),
            );
          }

          final video = _videos[index];
          return _SearxVideoTile(
            video: video,
            onTap: () => _open(video),
          );
        },
      ),
    );
  }
}

class _SearxVideoTile extends StatelessWidget {
  final SearxVideo video;
  final VoidCallback onTap;

  const _SearxVideoTile({required this.video, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;

    final cs = Theme.of(context).colorScheme;
    final width = (MediaQuery.sizeOf(context).width * .4).clamp(108.0, 186.0);
    final meta = [
      if (video.author != null && video.author!.isNotEmpty) video.author!,
      if (video.engine != null && video.engine!.isNotEmpty) video.engine!,
      if (video.engine != Uri.tryParse(video.url)?.host &&
          Uri.tryParse(video.url)?.host.isNotEmpty == true)
        Uri.parse(video.url).host,
      if (video.publishedDate != null)
        '${video.publishedDate!.day.toString().padLeft(2, '0')}.'
            '${video.publishedDate!.month.toString().padLeft(2, '0')}.'
            '${video.publishedDate!.year}',
    ].join(' · ');

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Stack(
                children: [
                  SizedBox(
                    width: width,
                    height: width * 9 / 16,
                    child: video.thumbnailUrl != null
                        ? CatalogThumbnail(
                            url: video.thumbnailUrl!,
                            placeholder:
                                Container(color: cs.surfaceContainerHigh),
                            error: Container(
                              color: cs.surfaceContainerHigh,
                              child: Icon(Icons.movie_outlined,
                                  color: cs.onSurfaceVariant),
                            ),
                          )
                        : Container(
                            color: cs.surfaceContainerHigh,
                            child: Icon(Icons.movie_outlined,
                                color: cs.onSurfaceVariant),
                          ),
                  ),
                  if (video.formattedLength.isNotEmpty)
                    Positioned(
                      right: 6,
                      bottom: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.75),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          video.formattedLength,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    video.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  if (meta.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      meta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                    ),
                  ],
                  if (video.isYoutube) ...[
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        const Icon(Icons.subtitles_outlined, size: 14),
                        const SizedBox(width: 4),
                        Text('Доступны реплики', style: tt.labelSmall),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
