import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:youtube_explode_dart/youtube_explode_dart.dart';
import '../models/searx_video.dart';
import '../models/video_item.dart';
import 'archive_org_service.dart';
import 'ddgs_service.dart';
import 'youtube_data_service.dart';
import 'web_video_search_service.dart';

enum VideoSource {
  youtube('YouTube'),
  archive('Internet Archive'),
  commons('Wikimedia Commons'),
  nasa('NASA'),
  peertube('PeerTube / SepiaSearch'),
  dailymotion('Dailymotion'),
  web('SearXNG'),
  ddgs('DDGS');

  const VideoSource(this.label);
  final String label;

  bool get available => switch (this) {
        VideoSource.ddgs => const String.fromEnvironment('DDGS_BASE_URL') != '',
        VideoSource.web => WebVideoSearchService.searxBase.isNotEmpty,
        _ => true,
      };
}

/// One session per query, so pagination tokens cannot cross searches.
class OpenVideoService {
  OpenVideoService({VideoSource? source})
      : _active = source == null
            ? {
                for (final s in VideoSource.values)
                  if (s.available) s
              }
            : {source};

  final Set<VideoSource> _active;
  final _client = http.Client();
  late final _webSearch = WebVideoSearchService(_client);
  final _archive = ArchiveOrgService();
  final _ddgs = DdgsService();
  final _yt = kIsWeb ? null : YoutubeExplode();
  final _webYoutube = kIsWeb ? YouTubeDataService() : null;
  String? _webPageToken;
  VideoSearchList? _cursor;
  int _offset = 0;
  static const _size = 12;

  Future<DdgsPage> searchVideos(String query,
      {int page = 1, void Function(List<SearxVideo>)? onFirst}) async {
    final link = WebVideoSearchService.fromLink(query);
    if (link != null) {
      return DdgsPage(
          videos: page == 1 ? [link] : [], page: page, hasMore: false);
    }
    final batches = <List<SearxVideo>>[];
    var succeeded = false;
    Future<void> run(VideoSource source) async {
      try {
        final result = await _fetch(source, query, page)
            .timeout(const Duration(seconds: 7));
        succeeded = true;
        if (!result.hasMore) _active.remove(source);
        if (result.videos.isNotEmpty) {
          batches.add(result.videos);
          if (batches.length == 1) onFirst?.call(result.videos);
        }
      } catch (e) {
        _active.remove(source);
        debugPrint('[Video] ${source.label}: ${e.runtimeType}');
      }
    }

    await Future.wait(_active.toList().map(run));
    if (!succeeded) {
      throw Exception('Источники видео недоступны. Попробуйте ещё раз.');
    }
    final seen = <String>{};
    final videos = <SearxVideo>[];
    for (var i = 0; batches.any((b) => i < b.length); i++) {
      for (final batch in batches) {
        if (i >= batch.length) continue;
        final video = batch[i];
        if (seen.add(video.youtubeId ?? video.url)) videos.add(video);
      }
    }
    return DdgsPage(videos: videos, page: page, hasMore: _active.isNotEmpty);
  }

  Future<Map> _get(Uri uri) async {
    final response = await _client.get(uri, headers: {
      'User-Agent': 'CineWords/1.0 (video search; Flutter)',
    });
    if (response.statusCode != 200) {
      throw http.ClientException('HTTP ${response.statusCode}');
    }
    final body = jsonDecode(utf8.decode(response.bodyBytes)) as Map;
    if (body.containsKey('error')) throw const FormatException();
    return body;
  }

  Future<DdgsPage> _fetch(VideoSource source, String q, int page) async {
    DdgsPage result(List<SearxVideo> videos, bool more) =>
        DdgsPage(videos: videos, page: page, hasMore: more);
    switch (source) {
      case VideoSource.peertube:
        return _webSearch.peerTube(q, page);
      case VideoSource.dailymotion:
        return _webSearch.dailymotion(q, page);
      case VideoSource.web:
        return _webSearch.web(q, page);
      case VideoSource.ddgs:
        return _ddgs.searchVideos(q, page: page);
      case VideoSource.youtube:
        if (kIsWeb) {
          if (page > 1 && _webPageToken == null) return result([], false);
          final response = await _webYoutube!.searchVideos(q,
              maxResults: _size, pageToken: page == 1 ? null : _webPageToken);
          _webPageToken = response.nextPageToken;
          return result([
            for (final video in response.videos)
              SearxVideo(
                title: video.title,
                url: Uri.https(
                        'www.youtube.com', '/watch', {'v': video.youtubeId})
                    .toString(),
                engine: source.label,
                author: video.channelName,
                thumbnailUrl: video.thumbnailUrl,
                length: video.durationSec == null
                    ? null
                    : Duration(seconds: video.durationSec!),
              )
          ], _webPageToken != null);
        }
        final hits =
            page == 1 ? await _yt!.search.search(q) : await _cursor?.nextPage();
        _cursor = hits;
        if (hits == null) return result([], false);
        return result([
          for (final v in hits)
            SearxVideo(
              title: v.title,
              url: v.url,
              engine: source.label,
              author: v.author,
              thumbnailUrl: v.thumbnails.mediumResUrl,
              length: v.duration,
            )
        ], hits.isNotEmpty);
      case VideoSource.archive:
        final hits =
            await _archive.searchMoviesPage(q, page: page, limit: _size);
        return result([
          for (final m in hits.movies)
            if (RegExp(r'^[a-zA-Z0-9_][a-zA-Z0-9_.-]*$')
                .hasMatch(m.archiveId ?? ''))
              SearxVideo(
                  title: m.title,
                  engine: source.label,
                  archiveId: m.archiveId,
                  url: 'https://archive.org/details/${m.archiveId}',
                  iframeSrc:
                      'https://archive.org/embed/${m.archiveId}?autoplay=1',
                  thumbnailUrl: m.posterUrl,
                  content: m.overview)
        ], hits.hasMore);
      case VideoSource.commons:
        final json =
            await _get(Uri.https('commons.wikimedia.org', '/w/api.php', {
          'action': 'query',
          'format': 'json',
          'formatversion': '2',
          'generator': 'search',
          'gsrnamespace': '6',
          'gsrsearch': '$q filetype:video',
          'gsrlimit': '$_size',
          'gsroffset': '$_offset',
          'prop': 'imageinfo',
          'iiprop': 'url|mime',
          'iiurlwidth': '480',
          'origin': '*',
        }));
        final rows = (json['query']?['pages'] as List?) ?? [];
        final next = json['continue']?['gsroffset'];
        if (next is int) _offset = next;
        final videos = <SearxVideo>[];
        for (final row in rows.whereType<Map>()) {
          final info = (row['imageinfo'] as List?)?.firstOrNull;
          if (info is! Map || !'${info['mime']}'.startsWith('video/')) continue;
          final media = Uri.tryParse('${info['url']}');
          if (media == null ||
              media.scheme != 'https' ||
              media.host != 'upload.wikimedia.org') {
            continue;
          }
          videos.add(SearxVideo(
              title: '${row['title']}'.replaceFirst('File:', ''),
              url: info['descriptionurl'] ?? media.toString(),
              directUrl: media.toString(),
              thumbnailUrl: info['thumburl'],
              engine: source.label));
        }
        return result(videos, next is int);
      case VideoSource.nasa:
        final data = await _get(Uri.https('images-api.nasa.gov', '/search', {
          'q': q,
          'media_type': 'video',
          'page': '$page',
          'page_size': '$_size',
        }));
        final collection = data['collection'] as Map;
        final videos = <SearxVideo>[];
        for (final row in (collection['items'] as List).whereType<Map>()) {
          final meta = (row['data'] as List?)?.firstOrNull;
          if (meta is! Map ||
              meta['nasa_id'] is! String ||
              meta['title'] is! String) {
            continue;
          }
          final id = meta['nasa_id'] as String;
          final image = (row['links'] as List?)
              ?.whereType<Map>()
              .where((m) => m['render'] == 'image')
              .firstOrNull;
          videos.add(SearxVideo(
              title: meta['title'],
              nasaId: id,
              engine: source.label,
              url: 'https://images.nasa.gov/details/${Uri.encodeComponent(id)}',
              publishedDate: DateTime.tryParse('${meta['date_created']}'),
              thumbnailUrl: image?['href'],
              content: meta['description']));
        }
        return result(
            videos,
            (collection['links'] as List?)?.any((l) => l['rel'] == 'next') ==
                true);
    }
  }

  Future<VideoItem?> resolve(SearxVideo video) async {
    final item = video.toVideoItem();
    if (video.isYoutube || video.directUrl != null) return item;
    if (video.archiveId != null) {
      final stream = await _archive.resolveStream(video.archiveId!);
      return item.copyWith(
          sourceType: 'direct',
          videoUrl: stream.videoUrl,
          subtitleUrlRu: stream.subtitleUrlRu,
          subtitleUrl: stream.subtitleUrl);
    }
    if (video.nasaId != null) {
      final data = await _get(Uri(
          scheme: 'https',
          host: 'images-api.nasa.gov',
          pathSegments: ['asset', video.nasaId!]));
      final files = (data['collection']['items'] as List)
          .whereType<Map>()
          .map((row) => Uri.tryParse('${row['href']}'))
          .whereType<Uri>()
          .where((u) =>
              u.host.endsWith('.nasa.gov') &&
              u.path.toLowerCase().endsWith('.mp4'))
          .map((u) => u.replace(scheme: 'https').toString())
          .toList();
      if (files.isEmpty) return null;
      final url = files.firstWhere((s) => s.contains('~medium.mp4'),
          orElse: () => files.first);
      return item.copyWith(sourceType: 'direct', videoUrl: url);
    }
    return null;
  }

  void dispose() {
    _client.close();
    _archive.dispose();
    _ddgs.dispose();
    _yt?.close();
    _webYoutube?.dispose();
  }
}
