import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// Finds movie subtitles through SubDL's v2 API and returns SRT/VTT text.
class SubdlService {
  SubdlService({http.Client? client, String? apiKey})
      : _client = client ?? http.Client(),
        _ownsClient = client == null,
        //apiKey = apiKey ?? const String.fromEnvironment('SUBDL_API_KEY');
        apiKey = 'subdl_LufeVTUDMldYMfBnt7I-p6Q3r41Eq5kYYhaaDjg5bYA';

  static const _apiBase = 'https://api.subdl.com';
  final http.Client _client;
  final bool _ownsClient;
  final String apiKey;

  bool get isConfigured => apiKey.trim().isNotEmpty;

  Future<String?> fetchSubtitle({
    int? tmdbId,
    String? imdbId,
    required String language,
  }) async {
    if (!isConfigured) {
      debugPrint('[SubDL] SUBDL_API_KEY is not configured');
      return null;
    }

    final normalizedImdb = _normalizeImdbId(imdbId);
    if (tmdbId == null && normalizedImdb == null) return null;

    if (tmdbId != null) {
      final byTmdb = await _searchAndDownload(
        idParameter: 'tmdb_id',
        id: '$tmdbId',
        language: language,
      );
      if (byTmdb != null) return byTmdb;
    }
    if (normalizedImdb != null) {
      return _searchAndDownload(
        idParameter: 'imdb_id',
        id: normalizedImdb,
        language: language,
      );
    }
    return null;
  }

  Future<String?> _searchAndDownload({
    required String idParameter,
    required String id,
    required String language,
  }) async {
    final uri = Uri.parse('$_apiBase/api/v2/subtitles/search').replace(
      queryParameters: {
        idParameter: id,
        'type': 'movie',
        'languages': language.toLowerCase(),
        'subs_per_page': '10',
        'unpack': '1',
      },
    );

    try {
      final response = await _client.get(uri, headers: _headers).timeout(
            const Duration(seconds: 20),
          );
      if (response.statusCode != 200) {
        debugPrint('[SubDL] Search failed: ${response.statusCode}');
        return null;
      }

      final data = jsonDecode(utf8.decode(response.bodyBytes));
      if (data is! Map || data['status'] == false) return null;
      final subtitles = data['subtitles'];
      if (subtitles is! List) return null;

      final candidates = subtitles.whereType<Map>().toList()
        ..sort((a, b) => _rank(a).compareTo(_rank(b)));
      for (final candidate in candidates.take(5)) {
        final content = await _download(candidate);
        if (content != null) return content;
      }
    } catch (error) {
      debugPrint('[SubDL] Search/download failed: $error');
    }
    return null;
  }

  Map<String, String> get _headers => {
        'Authorization': 'Bearer $apiKey',
        'Accept': '*/*',
      };

  int _rank(Map candidate) {
    final hearingImpaired = candidate['hi'] == true ? 1 : 0;
    final pack = candidate['full_season'] == true ? 1 : 0;
    return hearingImpaired * 2 + pack;
  }

  Future<String?> _download(Map candidate) async {
    // unpack=1 exposes a direct file URL for subtitles inside archives.
    final unpacked = candidate['unpack_files'];
    if (unpacked is List) {
      for (final file in unpacked.whereType<Map>()) {
        final name = file['name']?.toString().toLowerCase() ?? '';
        final format = file['format']?.toString().toLowerCase() ?? '';
        final url = file['url']?.toString();
        if ((!_isSubtitleFile(name) && format != 'srt' && format != 'vtt') ||
            url == null) {
          continue;
        }
        final content = await _downloadUrl(url);
        if (content != null) return content;
      }
    }

    final nId = candidate['n_id']?.toString();
    if (nId != null && nId.isNotEmpty) {
      final path = Uri.encodeComponent(nId);
      final uri = Uri.parse('$_apiBase/api/v2/subtitles/$path/download')
          .replace(queryParameters: {'format': 'file'});
      final direct = await _downloadUrl(uri.toString());
      if (direct != null) return direct;

      final zipUri = uri.replace(queryParameters: {'format': 'zip'});
      final zipped = await _downloadUrl(zipUri.toString());
      if (zipped != null) return zipped;
    }

    final url = candidate['url']?.toString();
    return url == null ? null : _downloadUrl(url);
  }

  Future<String?> _downloadUrl(String url) async {
    final uri = Uri.parse('https://dl.subdl.com').resolve(url);
    if (uri.scheme != 'https' ||
        (uri.host != 'dl.subdl.com' && uri.host != 'api.subdl.com')) {
      return null;
    }
    try {
      final headers = uri.host == 'dl.subdl.com'
          ? {'X-API-Key': apiKey, 'Accept': '*/*'}
          : _headers;
      final response = await _client.get(uri, headers: headers).timeout(
            const Duration(seconds: 20),
          );
      if (response.statusCode != 200) return null;
      final bytes = response.bodyBytes;
      if (bytes.isEmpty) return null;

      if (bytes.length >= 4 &&
          bytes[0] == 0x50 &&
          bytes[1] == 0x4b &&
          bytes[2] == 0x03 &&
          bytes[3] == 0x04) {
        final archive = ZipDecoder().decodeBytes(bytes);
        for (final file in archive.files) {
          if (!file.isFile || !_isSubtitleFile(file.name.toLowerCase())) {
            continue;
          }
          final content = file.readBytes();
          if (content == null) continue;
          final decoded = _decodeText(content);
          if (_hasTimedCues(decoded)) return decoded;
        }
        return null;
      }

      final decoded = _decodeText(bytes);
      return _hasTimedCues(decoded) ? decoded : null;
    } catch (error) {
      debugPrint('[SubDL] Download failed: $error');
      return null;
    }
  }

  static bool _isSubtitleFile(String name) =>
      name.endsWith('.srt') || name.endsWith('.vtt');

  static bool _hasTimedCues(String text) =>
      RegExp(r'(?:(?:\d\d):)?\d\d:\d\d[.,]\d\d\d\s+-->').hasMatch(text);

  static String _decodeText(List<int> bytes) {
    try {
      return utf8.decode(bytes);
    } catch (_) {
      return latin1.decode(bytes);
    }
  }

  static String? _normalizeImdbId(String? value) {
    final trimmed = value?.trim().toLowerCase();
    if (trimmed == null || trimmed.isEmpty) return null;
    final digits = trimmed.startsWith('tt') ? trimmed.substring(2) : trimmed;
    return RegExp(r'^\d+$').hasMatch(digits) ? 'tt$digits' : null;
  }

  void dispose() {
    if (_ownsClient) _client.close();
  }
}
