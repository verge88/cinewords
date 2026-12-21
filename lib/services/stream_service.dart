import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/io_client.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

/// Результат получения потока.
///
/// [url] — URL потока, который нужно открыть в плеере.
/// [qualities] — качества, которые можно вручную переключать.
/// [qualityUrls] — уже полученные URL для каждого ручного качества.
/// [isHls] — является ли основной поток HLS.
class StreamResolution {
  final String url;
  final String? audioUrl;
  final List<String> qualities;
  final bool isHls;
  final Map<String, String> qualityUrls;

  const StreamResolution({
    required this.url,
    this.audioUrl,
    required this.qualities,
    required this.isHls,
    this.qualityUrls = const {},
  });
}

/// Prevent the library's internal retry loop from issuing more HTTP requests
/// after a limit response. Only the current resolution owns this client.
class PlaybackHttpClient extends YoutubeHttpClient {
  PlaybackHttpClient(super.client, this.onLimited);
  final void Function(Duration delay) onLimited;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final response = await super.send(request);
    final uri = response.request?.url ?? request.url;
    if (response.statusCode == 429 ||
        (uri.host.endsWith('.google.com') && uri.path.startsWith('/sorry/'))) {
      final retry = response.headers['retry-after'];
      var delay = const Duration(minutes: 15);
      if (retry != null) {
        try {
          final seconds = int.tryParse(retry);
          final requested = seconds == null
              ? HttpDate.parse(retry).difference(DateTime.now())
              : Duration(seconds: seconds);
          if (requested > delay) delay = requested;
        } catch (_) {}
      }
      onLimited(delay);
      unawaited(response.stream.listen(null).cancel());
      close();
      throw const YouTubeLimited();
    }
    return response;
  }
}

class YouTubeLimited implements Exception {
  const YouTubeLimited();
  @override
  String toString() => 'YouTube временно ограничил загрузку видео.';
}

class StreamService {
  StreamService._() : _transport = null;
  @visibleForTesting
  StreamService.testing(http.Client Function() create) : _transport = create;
  final http.Client Function()? _transport;

  static final StreamService _instance = StreamService._();

  /// The cache and cooldown are shared across player screens.
  factory StreamService() => _instance;

  final _pending = <String, Future<StreamResolution>>{};
  DateTime? _blockedUntil;
  bool get limited => _blockedUntil?.isAfter(DateTime.now()) ?? false;

  void invalidate(String videoId) {
    bool matches(String key) => key == videoId || key.startsWith('${videoId}_');
    _cache.removeWhere((key, _) => matches(key));
    _cacheExpiry.removeWhere((key, _) => matches(key));
  }

  void _limit(Duration duration) {
    final until = DateTime.now().add(duration);
    if (_blockedUntil == null || until.isAfter(_blockedUntil!))
      _blockedUntil = until;
  }

  final Map<String, StreamResolution> _cache = {};
  final Map<String, DateTime> _cacheExpiry = {};

  static const int _cacheDurationMinutes = 30;
  static const Duration _perClientTimeout = Duration(seconds: 7);
  static const String _proxyPrefKey = 'youtube_proxy_url';

  static Future<void> setProxy(String? proxyUrl) async {
    final prefs = await SharedPreferences.getInstance();

    if (proxyUrl == null || proxyUrl.trim().isEmpty) {
      await prefs.remove(_proxyPrefKey);
    } else {
      await prefs.setString(_proxyPrefKey, proxyUrl.trim());
    }
  }

  static Future<String?> getProxy() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_proxyPrefKey);
  }

  Future<void> recreateClient() async {
    _cache.clear();
    _cacheExpiry.clear();
  }

  /// Получает URL воспроизведения.
  ///
  /// Предпочитает HLS или поток со звуком. Для раздельных дорожек
  /// возвращает ссылку на звук в [StreamResolution.audioUrl].
  Future<StreamResolution> resolve(
    String videoId, {
    String? quality,
  }) async {
    if (kIsWeb && _transport == null) {
      throw UnsupportedError(
          'В браузере видео YouTube открывается во встроенном плеере.');
    }
    final requestedQuality =
        quality == null || quality == 'Auto' ? null : quality;

    final key =
        requestedQuality == null ? videoId : '${videoId}_$requestedQuality';

    final cached = _getValidCache(key);

    if (cached != null) {
      debugPrint('StreamService: cache hit for $key');
      return cached;
    }

    // При первом resolve сохраняются URL всех доступных качеств.
    // Поэтому при переключении качества повторный запрос к YouTube
    // в большинстве случаев не требуется.
    if (requestedQuality != null) {
      final baseResolution = _getValidCache(videoId);
      final cachedQualityUrl = baseResolution?.qualityUrls[requestedQuality];

      if (baseResolution != null && cachedQualityUrl != null) {
        debugPrint(
          'StreamService: cached quality URL '
          '$requestedQuality for $videoId',
        );

        return _store(
          key,
          StreamResolution(
            url: cachedQualityUrl,
            audioUrl: baseResolution.audioUrl,
            qualities: baseResolution.qualities,
            isHls: false,
            qualityUrls: baseResolution.qualityUrls,
          ),
        );
      }
    }

    if (limited) throw const YouTubeLimited();
    final pending = _pending[key];
    if (pending != null) return pending;
    final task = _resolveOnce(videoId, requestedQuality, key);
    _pending[key] = task;
    try {
      return await task;
    } finally {
      _pending.remove(key);
    }
  }

  Future<StreamResolution> _resolveOnce(
      String videoId, String? quality, String key) async {
    final proxy = await getProxy();
    if (limited) throw const YouTubeLimited();
    final client = YoutubeExplode(PlaybackHttpClient(
        _transport?.call() ?? _createTransport(proxy), _limit));
    try {
      final result = await _tryClient(
          client, videoId, [YoutubeApiClient.android], quality);
      if (result != null) return _store(key, result);
      throw Exception('Нет доступного потока для этого качества.');
    } on RequestLimitExceededException {
      _limit(const Duration(minutes: 15));
      throw const YouTubeLimited();
    } catch (_) {
      if (limited) throw const YouTubeLimited();
      rethrow;
    } finally {
      client.close();
    }
  }

  http.Client _createTransport(String? proxy) {
    final httpClient = HttpClient();
    if (proxy != null && proxy.isNotEmpty) {
      httpClient.findProxy = (_) => 'PROXY $proxy';
    }
    return IOClient(httpClient);
  }

  Future<String> getPlayableUrl(
    String videoId, {
    String? quality,
  }) async {
    final resolution = await resolve(
      videoId,
      quality: quality,
    );

    return resolution.url;
  }

  Future<List<String>> getAvailableQualities(String videoId) async {
    try {
      final result = await resolve(videoId);
      return result.qualities;
    } catch (_) {
      return const [];
    }
  }

  Future<StreamResolution?> _tryClient(
    YoutubeExplode client,
    String videoId,
    List<YoutubeApiClient> clients,
    String? requestedQuality,
  ) async {
    final manifest = await client.videos.streams
        .getManifest(
          videoId,
          ytClients: clients,
          requireWatchPage: false,
        )
        .timeout(_perClientTimeout);

    final qualityUrls = <String, String>{};

    for (final stream in manifest.muxed) {
      final quality = '${stream.videoResolution.height}p';

      final existingUrl = qualityUrls[quality];

      if (existingUrl == null) {
        qualityUrls[quality] = stream.url.toString();
      }
    }

    // Some manifests only provide separate video and audio tracks.
    String? audioUrl;
    final hls = manifest.hls.whereType<HlsMuxedStreamInfo>().firstOrNull;
    if (qualityUrls.isEmpty && hls == null) {
      final audio = manifest.audioOnly.where(
          (a) => a.fragments.isEmpty && (a.audioTrack?.audioIsDefault ?? true));
      if (audio.isNotEmpty) {
        audioUrl = audio.withHighestBitrate().url.toString();
        for (final stream in manifest.videoOnly) {
          if (stream.fragments.isNotEmpty || stream.videoResolution.height <= 0)
            continue;
          final label = '${stream.videoResolution.height}p';
          if (!qualityUrls.containsKey(label) ||
              stream.videoCodec.startsWith('avc1')) {
            qualityUrls[label] = stream.url.toString();
          }
        }
      }
    }

    final qualities = qualityUrls.keys.toList()
      ..sort((a, b) {
        final aHeight = int.tryParse(a.replaceAll('p', '')) ?? 0;
        final bHeight = int.tryParse(b.replaceAll('p', '')) ?? 0;

        return bHeight.compareTo(aHeight);
      });

    // Ручное качество.
    //
    // В старой версии здесь сначала выбирался HLS. Из-за этого
    // запрошенное качество игнорировалось, поскольку HLS URL обычно
    // не содержит строки вида "360p" или "720p".
    if (requestedQuality != null) {
      final selectedUrl = qualityUrls[requestedQuality];

      if (selectedUrl == null) {
        debugPrint(
          'StreamService: ${clients.first} does not provide '
          'quality $requestedQuality',
        );

        return null;
      }

      debugPrint(
        'StreamService: selected $requestedQuality '
        'using ${clients.first}',
      );

      return StreamResolution(
        url: selectedUrl,
        audioUrl: audioUrl,
        qualities: qualities,
        isHls: false,
        qualityUrls: qualityUrls,
      );
    }

    // Auto: HLS может самостоятельно адаптировать качество.
    if (hls != null) {
      debugPrint(
        'StreamService: selected HLS Auto using ${clients.first}',
      );

      return StreamResolution(
        url: hls.url.toString(),
        qualities: qualities,
        isHls: true,
        qualityUrls: qualityUrls,
      );
    }

    // Если HLS нет, используем лучший muxed-поток.
    if (manifest.muxed.isNotEmpty) {
      final muxed = manifest.muxed.withHighestBitrate();

      debugPrint(
        'StreamService: selected highest muxed stream '
        'using ${clients.first}',
      );

      return StreamResolution(
        url: muxed.url.toString(),
        qualities: qualities,
        isHls: false,
        qualityUrls: qualityUrls,
      );
    }

    if (audioUrl != null && qualities.isNotEmpty) {
      final auto = qualities.firstWhere(
        (q) => int.parse(q.substring(0, q.length - 1)) <= 720,
        orElse: () => qualities.last,
      );
      return StreamResolution(
          url: qualityUrls[auto]!,
          audioUrl: audioUrl,
          qualities: qualities,
          isHls: false,
          qualityUrls: qualityUrls);
    }
    return null;
  }

  StreamResolution? _getValidCache(String key) {
    final resolution = _cache[key];
    final expiry = _cacheExpiry[key];

    if (resolution == null || expiry == null) {
      return null;
    }

    if (DateTime.now().isAfter(expiry)) {
      _cache.remove(key);
      _cacheExpiry.remove(key);
      return null;
    }

    return resolution;
  }

  StreamResolution _store(
    String key,
    StreamResolution resolution,
  ) {
    _cache[key] = resolution;
    _cacheExpiry[key] = DateTime.now().add(
      const Duration(minutes: _cacheDurationMinutes),
    );

    return resolution;
  }

  /// Each request closes its own transport in _resolveOnce.
  void dispose() {}
}
