import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'provider_base.dart';

class VidApiProvider implements MovieStreamProvider {
  static const _headers = {
    'User-Agent': 'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 '
        '(KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36',
  };
  @override
  String get name => 'VidApi';

  @override
  Future<MovieStream?> fetchStream({
    required int? tmdbId,
    String? imdbId,
    int? season,
    int? episode,
  }) async {
    if ((season == null) != (episode == null)) return null;
    final useTmdb = (tmdbId ?? 0) > 0;
    if (!useTmdb && !RegExp(r'^tt\d+$').hasMatch(imdbId ?? '')) return null;
    final uri = Uri.https('streamdata.vaplayer.ru', '/api.php', {
      if (useTmdb) 'tmdb': '$tmdbId' else 'imdb': imdbId!,
      'type': season == null ? 'movie' : 'tv',
      if (season != null) 'season': '$season',
      if (episode != null) 'episode': '$episode',
    });
    final response = await http.get(uri, headers: {
      ..._headers,
      'Accept': 'application/json',
    }).timeout(const Duration(seconds: 5));
    if (response.statusCode != 200) {
      debugPrint('[MovieStream] VidApi HTTP ${response.statusCode}');
      return null;
    }
    final json = jsonDecode(utf8.decode(response.bodyBytes));
    if (json is! Map ||
        (json.containsKey('status_code') &&
            '${json['status_code']}' != '200')) {
      return null;
    }
    final data = json['data'];
    if (data is! Map || data['stream_urls'] is! List) return null;
    if (season != null &&
        ((data['season'] != null &&
                int.tryParse('${data['season']}') != season) ||
            (data['episode'] != null &&
                int.tryParse('${data['episode']}') != episode))) {
      return null;
    }
    final urls = (data['stream_urls'] as List)
        .whereType<String>()
        .map((url) => url.trim())
        .where(_validUrl);
    if (urls.isEmpty) return null;
    final captions = json['default_subs'];
    return MovieStream(
      url: urls.first,
      providerName: name,
      headers: _headers,
      subtitles: [
        if (captions is List)
          for (final item in captions.whereType<Map>())
            if (item['url'] is String && _validUrl(item['url']))
              StreamSubtitle(
                url: item['url'],
                language: normalizeLanguageCode(
                    '${item['code'] ?? item['lang'] ?? ''}'),
              ),
      ],
    );
  }

  bool _validUrl(String value) {
    final uri = Uri.tryParse(value);
    return uri != null &&
        uri.scheme == 'https' &&
        uri.host.isNotEmpty &&
        uri.userInfo.isEmpty;
  }
}
