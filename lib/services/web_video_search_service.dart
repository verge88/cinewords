import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/searx_video.dart';
import 'ddgs_service.dart';

/// Public catalogs and an optional operator-controlled SearXNG index.
class WebVideoSearchService {
  WebVideoSearchService(this._client);

  final http.Client _client;
  static const searxBase = String.fromEnvironment('SEARXNG_BASE_URL');
  static const pageSize = 12;

  static Uri? httpsUri(Object? raw) {
    final uri = Uri.tryParse(raw?.toString().trim() ?? '');
    return uri != null &&
            uri.scheme == 'https' &&
            uri.host.isNotEmpty &&
            uri.userInfo.isEmpty
        ? uri
        : null;
  }

  static SearxVideo? fromLink(String value) {
    final uri = httpsUri(value);
    if (uri == null) return null;
    final path = uri.path.toLowerCase();
    final direct =
        const ['.mp4', '.webm', '.m3u8', '.ogv', '.mov'].any(path.endsWith);
    return SearxVideo(
      title: uri.pathSegments.isEmpty ? uri.host : uri.pathSegments.last,
      url: uri.toString(),
      directUrl: direct ? uri.toString() : null,
      engine: uri.host,
    );
  }

  Future<Map<String, dynamic>> _get(Uri uri) async {
    final response =
        await _client.get(uri, headers: {'Accept': 'application/json'});
    if (response.statusCode != 200) {
      throw http.ClientException('HTTP ${response.statusCode}');
    }
    return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
  }

  Future<DdgsPage> peerTube(String query, int page) async {
    final data =
        await _get(Uri.https('sepiasearch.org', '/api/v1/search/videos', {
      'search': query,
      'start': '${(page - 1) * pageSize}',
      'count': '$pageSize',
      'nsfw': 'false',
    }));
    final rows = (data['data'] as List?) ?? [];
    final videos = <SearxVideo>[];
    for (final row in rows.whereType<Map>()) {
      final url = httpsUri(row['url']);
      final title = row['name'];
      final path = row['embedPath'];
      if (url == null ||
          title is! String ||
          title.isEmpty ||
          path is! String ||
          !RegExp(r'^/videos/embed/[A-Za-z0-9-]+$').hasMatch(path)) continue;
      final account = row['account'];
      videos.add(SearxVideo(
        title: title,
        url: url.toString(),
        iframeSrc: url
            .resolve(path)
            .replace(queryParameters: {'autoplay': '1'}).toString(),
        thumbnailUrl: httpsUri(row['thumbnailUrl'])?.toString(),
        engine: 'PeerTube · ${url.host}',
        author: account is Map ? account['displayName']?.toString() : null,
        length: row['duration'] is int
            ? Duration(seconds: row['duration'] as int)
            : null,
        publishedDate: DateTime.tryParse('${row['publishedAt']}'),
      ));
    }
    final total = data['total'];
    return DdgsPage(
        videos: videos,
        page: page,
        hasMore: rows.length == pageSize &&
            (total is! num || page * pageSize < total));
  }

  Future<DdgsPage> dailymotion(String query, int page) async {
    final data = await _get(Uri.https('api.dailymotion.com', '/videos', {
      'search': query,
      'page': '$page',
      'limit': '$pageSize',
      'fields':
          'id,title,url,thumbnail_480_url,duration,owner.screenname,allow_embed',
    }));
    final videos = <SearxVideo>[];
    for (final row in ((data['list'] as List?) ?? []).whereType<Map>()) {
      final id = row['id'];
      final title = row['title'];
      if (id is! String ||
          !RegExp(r'^[A-Za-z0-9]+$').hasMatch(id) ||
          title is! String ||
          title.isEmpty ||
          row['allow_embed'] == false) continue;
      videos.add(SearxVideo(
        title: title,
        url: 'https://www.dailymotion.com/video/$id',
        iframeSrc: 'https://www.dailymotion.com/embed/video/$id?autoplay=1',
        engine: 'Dailymotion',
        thumbnailUrl: httpsUri(row['thumbnail_480_url'])?.toString(),
        author: row['owner.screenname']?.toString(),
        length: row['duration'] is int
            ? Duration(seconds: row['duration'] as int)
            : null,
      ));
    }
    return DdgsPage(
        videos: videos, page: page, hasMore: data['has_more'] == true);
  }

  Future<DdgsPage> web(String query, int page) async {
    final base = httpsUri(searxBase);
    if (base == null) return DdgsPage.empty;
    final data = await _get(base.resolve('search').replace(queryParameters: {
      'q': query,
      'categories': 'videos',
      'format': 'json',
      'pageno': '$page',
      'safesearch': '1',
    }));
    final videos = <SearxVideo>[];
    for (final row in ((data['results'] as List?) ?? []).whereType<Map>()) {
      final url = httpsUri(row['url']);
      if (url == null || row['title'] is! String) continue;
      final item = SearxVideo.fromJson(Map<String, dynamic>.from(row),
          baseUrl: base.origin);
      videos.add(item);
    }
    return DdgsPage(
        videos: videos, page: page, hasMore: videos.isNotEmpty && page < 10);
  }
}
