import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/subtitle_line.dart';
import '../utils/vtt_parser.dart';

class SourceCaptions {
  SourceCaptions(this.client);
  final http.Client client;

  Future<List<SubtitleLine>> read(Uri uri, String id, String language) async {
    if (uri.scheme != 'https' || uri.host.isEmpty || uri.userInfo.isNotEmpty)
      return [];
    final response = await client.get(uri).timeout(const Duration(seconds: 12));
    if (response.statusCode != 200) return [];
    final bytes = response.bodyBytes;
    String text;
    try {
      text = utf8.decode(bytes);
    } on FormatException {
      text = latin1.decode(bytes);
    }
    return VttParser.parse(text, id, language);
  }

  static Uri? endpoint(Uri embed) {
    final parts = embed.pathSegments;
    if (embed.scheme != 'https' ||
        embed.userInfo.isNotEmpty ||
        parts.length != 3) return null;
    final id = parts.last;
    if (!RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(id)) return null;
    if (embed.host == 'www.dailymotion.com' &&
        parts.first == 'embed' &&
        parts[1] == 'video') {
      return Uri.https('api.dailymotion.com', '/video/$id/subtitles',
          {'fields': 'language,url', 'limit': '100'});
    }
    if (parts.first == 'videos' && parts[1] == 'embed') {
      return embed.resolve('/api/v1/videos/$id/captions');
    }
    return null;
  }

  Future<Map<String, List<SubtitleLine>>> tracks(Uri embed) async {
    final api = endpoint(embed);
    if (api == null) return {};
    final res = await client.get(api).timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) return {};
    final body = jsonDecode(utf8.decode(res.bodyBytes)) as Map;
    final urls = <String, Uri>{};
    final dm = api.host == 'api.dailymotion.com';
    for (final row
        in ((body[dm ? 'list' : 'data'] as List?) ?? []).whereType<Map>()) {
      final language = row['language'];
      final code = (language is Map ? language['id'] : language)
          .toString()
          .toLowerCase()
          .split(RegExp('[-_]'))
          .first;
      if (code != 'en' && code != 'ru') continue;
      final raw = dm ? row['url'] : row['captionPath'] ?? row['fileUrl'];
      if (raw is! String || raw.isEmpty) continue;
      final url = api.resolve(raw);
      if (url.scheme != 'https' ||
          url.userInfo.isNotEmpty ||
          (!dm && url.origin != api.origin)) continue;
      if (!urls.containsKey(code) || row['automaticallyGenerated'] == false)
        urls[code] = url;
    }
    final result = <String, List<SubtitleLine>>{};
    await Future.wait(urls.entries.map((entry) async {
      try {
        final lines =
            await read(entry.value, embed.pathSegments.last, entry.key);
        if (lines.isNotEmpty) result[entry.key] = lines;
      } catch (_) {/* Another language may still be available. */}
    }));
    return result;
  }
}
