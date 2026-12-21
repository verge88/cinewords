import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'provider_base.dart';

class RivestreamProvider implements MovieStreamProvider {
  static const String _baseUrl = 'https://scrapper.rivestream.org/api';

  /// Ручной приоритет: эти провайдеры стабильнее всего отдают английскую
  /// аудиодорожку, остальные перебираются после.
  static const List<String> _preferred = [
    'asiacloud',
    'primevids',
    'flowcast',
    'guru',
  ];

  /// Аудио-метки, которые не пытаемся показывать в первую очередь
  /// (иначе для языкового приложения это бесполезно).
  static const Set<String> _badLangHints = {
    'hindi',
    'tamil',
    'telugu',
    'malayalam',
    'bengali',
    'panjabi',
    'urdu',
    'vietsub',
    'vietnamese',
  };

  @override
  String get name => 'Rivestream';

  @override
  Future<MovieStream?> fetchStream({
    required int tmdbId,
    String? imdbId,
    int? season,
    int? episode,
  }) async {
    final clock = Stopwatch()..start();
    final providers = await _listProviders();
    final ordered = providers.isEmpty
        ? _preferred
        : <String>[
            ..._preferred.where(providers.contains),
            ...providers.where((p) => !_preferred.contains(p)),
          ];

    // Keep a slow server from consuming the entire startup budget.
    for (var i = 0; i < ordered.length; i += 2) {
      final left = const Duration(seconds: 7) - clock.elapsed;
      if (left <= Duration.zero) break;
      final pair = ordered.skip(i).take(2).toList();
      final winner = Completer<MovieStream?>();
      var pending = pair.length;
      for (final name in pair) {
        _tryProvider(name, tmdbId, season, episode).then((stream) {
          if (stream != null && !winner.isCompleted) winner.complete(stream);
        }).catchError((Object error) {
          debugPrint('[Rive] $name ${error.runtimeType}');
        }).whenComplete(() {
          if (--pending == 0 && !winner.isCompleted) winner.complete(null);
        });
      }
      final stream = await winner.future.timeout(left, onTimeout: () => null);
      if (stream != null) return stream;
    }
    return null;
  }

  Future<List<String>> _listProviders() async {
    try {
      final res = await http.get(Uri.parse('$_baseUrl/providers'), headers: {
        'Accept': 'application/json'
      }).timeout(const Duration(seconds: 3));
      if (res.statusCode != 200) {
        debugPrint('[Rive] /providers HTTP ${res.statusCode}');
        return [];
      }
      final json = jsonDecode(res.body);
      final list = json is Map ? json['data'] : json;
      if (list is List) {
        return list
            .map((item) => item is Map ? item['name'] : item)
            .whereType<String>()
            .where((s) => s.isNotEmpty)
            .toSet()
            .toList();
      }
    } catch (e) {
      debugPrint('[Rive] /providers ${e.runtimeType}');
    }
    return [];
  }

  Future<MovieStream?> _tryProvider(
      String provider, int tmdbId, int? season, int? episode) async {
    final url = Uri.parse('$_baseUrl/provider').replace(queryParameters: {
      'provider': provider,
      'id': '$tmdbId',
      if (season != null) 'season': '$season',
      if (episode != null) 'episode': '$episode',
    }).toString();
    final res = await http.get(Uri.parse(url), headers: {
      'User-Agent': 'Mozilla/5.0',
      'Accept': 'application/json',
    }).timeout(const Duration(seconds: 4));
    if (res.statusCode != 200) {
      debugPrint('[Rive] $provider HTTP ${res.statusCode}');
      return null;
    }

    final decoded = jsonDecode(utf8.decode(res.bodyBytes));
    if (decoded is! Map) return null;
    final data = decoded['data'] ?? decoded;
    if (data is! Map || data['sources'] is! List) return null;
    final sources = (data['sources'] as List)
        .whereType<Map<String, dynamic>>()
        .where((s) =>
            s['url'] is String && Uri.tryParse(s['url'])?.hasAuthority == true)
        .toList();
    if (sources.isEmpty) return null;

    final picked = _pickBestSource(sources);
    if (picked == null) return null;

    final rawUrl = picked['url'] as String? ?? '';
    if (rawUrl.isEmpty) return null;

    // Иногда URL — обёртка `?url=...&headers=...` от прокси Rivestream.
    final parsed = Uri.parse(rawUrl);
    final cleanUrl = parsed.queryParameters['url'] ?? rawUrl;
    final mediaUri = Uri.tryParse(cleanUrl);
    if (mediaUri == null ||
        !mediaUri.hasAuthority ||
        !const {'http', 'https'}.contains(mediaUri.scheme)) {
      return null;
    }
    final outHeaders = <String, String>{
      'User-Agent':
          'Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 '
              '(KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36',
    };
    void addHeaders(dynamic values) {
      if (values is! Map) return;
      for (final entry in values.entries) {
        final value = entry.value;
        if (value is! String ||
            value.isEmpty ||
            value.contains(RegExp(r'[\r\n]'))) {
          continue;
        }
        for (final key in const ['Referer', 'Origin', 'User-Agent']) {
          if (entry.key.toString().toLowerCase() == key.toLowerCase()) {
            outHeaders[key] = value;
          }
        }
      }
    }

    addHeaders(data['headers']);
    addHeaders(picked['headers']);
    final headersParam = parsed.queryParameters['headers'];
    if (headersParam != null) {
      try {
        addHeaders(jsonDecode(headersParam));
      } on FormatException {
        debugPrint('[Rive] Invalid optional media headers');
      }
    }

    final qualities = await _fetchQualities(cleanUrl, outHeaders)
        .timeout(const Duration(milliseconds: 1200), onTimeout: () => []);

    final captions =
        data['captions'] is List ? data['captions'] as List : const [];
    final subs = <StreamSubtitle>[];
    for (final c in captions.whereType<Map>()) {
      final u = '${c['file'] ?? c['url'] ?? ''}'.trim();
      final label = '${c['label'] ?? c['lang'] ?? ''}'.trim();
      if (u.isNotEmpty && label.isNotEmpty) {
        subs.add(StreamSubtitle(
          url: u,
          language: normalizeLanguageCode(label),
          label: label,
        ));
      }
    }

    return MovieStream(
      url: cleanUrl,
      headers: outHeaders,
      qualities:
          qualities.isEmpty ? [StreamSource('auto', cleanUrl)] : qualities,
      subtitles: subs,
      audioLanguage: picked['quality']?.toString(),
      providerName: 'Rivestream/$provider',
    );
  }

  /// Выбираем источник: сначала English/Original, потом любые HLS,
  /// исключая откровенно неподходящие аудио (хинди, вьетсаб и т.п.).
  Map<String, dynamic>? _pickBestSource(List sources) {
    Map<String, dynamic>? englishMatch;
    Map<String, dynamic>? hlsMatch;
    for (final raw in sources) {
      final s = raw as Map<String, dynamic>;
      final qual = (s['quality']?.toString() ?? '').toLowerCase().trim();
      final url = (s['url'] as String? ?? '').trim();
      if (url.isEmpty) continue;
      if (_badLangHints.any(qual.contains)) continue;
      if (qual.contains('english') || qual.contains('original')) {
        englishMatch ??= s;
      } else if (qual.contains('hls') || url.contains('.m3u8')) {
        hlsMatch ??= s;
      }
    }
    if (englishMatch != null) return englishMatch;
    if (hlsMatch != null) return hlsMatch;
    // последний шанс — первый непустой
    for (final raw in sources) {
      final s = raw as Map<String, dynamic>;
      if ((s['url'] as String? ?? '').isNotEmpty) return s;
    }
    return null;
  }

  Future<List<StreamSource>> _fetchQualities(
    String url,
    Map<String, String> headers,
  ) async {
    if (!url.contains('.m3u8')) {
      return [StreamSource('auto', url)];
    }
    try {
      final res = await http
          .get(Uri.parse(url), headers: headers)
          .timeout(const Duration(seconds: 6));
      if (res.statusCode != 200) return [StreamSource('auto', url)];
      final body = res.body;
      if (body.contains('.ts') && !body.contains('#EXT-X-STREAM-INF')) {
        return [StreamSource('auto', url)];
      }
      final list = parseMasterPlaylist(body, url);
      if (list.isNotEmpty) {
        list.add(StreamSource('auto', url));
      }
      return list.isEmpty ? [StreamSource('auto', url)] : list;
    } catch (_) {
      return [StreamSource('auto', url)];
    }
  }
}
