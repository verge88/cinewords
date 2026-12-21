import 'dart:convert';
import 'dart:math' show min, max;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import '../models/subtitle_line.dart';
import '../models/video_item.dart';
import '../services/youtube_service.dart';
import '../services/supabase_service.dart';
import '../services/dictionary_service.dart';
import '../services/subdl_service.dart';
import '../utils/vtt_parser.dart';
import 'dart:async';

enum SubtitleDisplayMode { both, english, russian, hidden }

typedef MovieSubtitleFallback = Future<List<SubtitleLine>> Function(
    VideoItem video, String language);

class PlayerProvider extends ChangeNotifier {
  PlayerProvider({
    SubdlService? subtitleService,
    Future<List<SubtitleLine>> Function(String videoId, String language)?
        movieSubtitleCache,
    Future<void> Function(List<SubtitleLine>)? saveMovieSubtitles,
    Future<List<SubtitleLine>> Function(List<SubtitleLine>)?
        translateMovieSubtitles,
  })  : _subdlService = subtitleService ?? SubdlService(),
        _movieSubtitleCache = movieSubtitleCache ??
            ((id, language) =>
                SupabaseService.getSubtitles(id, language: language)),
        _translateMovieSubtitles =
            translateMovieSubtitles ?? DictionaryService.translateSubtitles,
        _saveMovieSubtitles =
            saveMovieSubtitles ?? SupabaseService.saveSubtitles;

  final YouTubeService _ytService = YouTubeService();
  final SubdlService _subdlService;
  final Future<List<SubtitleLine>> Function(String, String) _movieSubtitleCache;
  final Future<void> Function(List<SubtitleLine>) _saveMovieSubtitles;
  final Future<List<SubtitleLine>> Function(List<SubtitleLine>)
      _translateMovieSubtitles;
  int _subtitleGeneration = 0;
  final _embeddedSubtitleLanguages = <String>{};
  final _receivedEmbeddedLanguages = <String>{};
  final _completeEmbeddedLanguages = <String>{};
  bool _movieRussianLookupFinished = false;

  VideoItem? _currentVideo;
  List<SubtitleLine> _englishTrack = [];
  List<SubtitleLine> get _englishSubs => _englishTrack;
  set _englishSubs(List<SubtitleLine> lines) {
    _englishTrack = lines;
    _lastEnIndex = -1;
    _syncPosition(_position);
  }

  List<SubtitleLine> _russianTrack = [];
  List<int>? _translationEnds;
  List<SubtitleLine> get _russianSubs => _russianTrack;
  set _russianSubs(List<SubtitleLine> lines) {
    _russianTrack = lines;
    _translationEnds = null;
    _lastRuIndex = -1;
    _syncPosition(_position);
  }

  String? translationFor(SubtitleLine english) {
    // Tracks are independently segmented. Find overlapping intervals in
    // O(log n + matches), including long captions spanning several cues.
    final ends = _translationEnds ??= _prefixEnds();
    var low = 0, high = ends.length;
    while (low < high) {
      final mid = (low + high) >> 1;
      if (ends[mid] <= english.startMs) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    final parts = <String>{};
    int best = 0;
    SubtitleLine? previous;
    for (var i = low; i < _russianSubs.length; i++) {
      final line = _russianSubs[i];
      if (line.startMs >= english.endMs) break;
      final overlap = min<int>(line.endMs, english.endMs) -
          max<int>(line.startMs, english.startMs);
      if (overlap <= 0 || line.text.isEmpty) continue;
      final shorter =
          min(english.endMs - english.startMs, line.endMs - line.startMs);
      if (overlap * 3 < shorter) continue;
      if (previous != null &&
          previous.endMs > line.startMs &&
          (previous.endMs - line.startMs) * 2 >=
              min(previous.endMs - previous.startMs,
                  line.endMs - line.startMs)) {
        if (overlap <= best) continue;
        parts.remove(previous.text);
      }
      parts.add(line.text);
      previous = line;
      best = overlap;
    }
    return parts.isEmpty ? english.translation : parts.join(' ');
  }

  List<int> _prefixEnds() {
    var end = 0;
    return [for (final line in _russianSubs) end = max(end, line.endMs)];
  }

  int? get currentEnglishIndex {
    final active = _currentEnglishLine;
    if (active == null) return null;
    if (_lastEnIndex >= 0 &&
        _lastEnIndex < _englishSubs.length &&
        identical(_englishSubs[_lastEnIndex], active)) {
      return _lastEnIndex;
    }
    final index = _englishSubs.indexOf(active);
    return index < 0 ? null : index;
  }

  SubtitleLine? _currentEnglishLine;
  SubtitleLine? _currentRussianLine;
  Duration _position = Duration.zero;
  bool _isPlaying = false;
  bool _showTranslation = true;
  SubtitleDisplayMode _subtitleDisplayMode = SubtitleDisplayMode.both;
  SubtitleDisplayMode _lastVisibleSubtitleMode = SubtitleDisplayMode.both;
  double _playbackSpeed = 1.0;
  double _subtitleScale = 1.0;
  bool _onVideoSubtitlesEnabled = true;
  double _subtitleBottomPadding = 80.0;
  bool _isLoadingSubs = false;
  String? _subtitleError;

  List<String> _availableQualities = [];
  bool _qualityAuto = true;
  bool get qualityAuto => _qualityAuto;
  String? _selectedQuality;

  VideoItem? get currentVideo => _currentVideo;
  List<SubtitleLine> get englishSubs => _englishSubs;
  List<SubtitleLine> get russianSubs => _russianSubs;
  SubtitleLine? get currentEnglishLine => _currentEnglishLine;
  SubtitleLine? get currentRussianLine => _currentRussianLine;
  Duration get position => _position;
  bool get isPlaying => _isPlaying;
  bool get showTranslation => _showTranslation;
  SubtitleDisplayMode get subtitleDisplayMode => _subtitleDisplayMode;
  bool get showEnglishSubtitles =>
      _subtitleDisplayMode == SubtitleDisplayMode.both ||
      _subtitleDisplayMode == SubtitleDisplayMode.english;
  double get playbackSpeed => _playbackSpeed;
  double get subtitleScale => _subtitleScale;
  bool get onVideoSubtitlesEnabled => _onVideoSubtitlesEnabled;
  double get subtitleBottomPadding => _subtitleBottomPadding;
  bool get isLoadingSubs => _isLoadingSubs;
  bool get isWaitingForEmbeddedSubtitles =>
      _isLoadingSubs && _embeddedSubtitleLanguages.contains('en');
  String? get subtitleError => _subtitleError;
  List<String> get availableQualities => _availableQualities;
  String? get selectedQuality => _selectedQuality;

  Future<void> loadVideo(VideoItem video,
      {MovieSubtitleFallback? subtitleFallback, bool cacheOnly = false}) async {
    prepareVideo(video, resetQualities: false);
    final generation = _subtitleGeneration;
    if (cacheOnly && video.sourceType == 'youtube') {
      final tracks = await Future.wait([
        for (final lang in ['en', 'ru'])
          _movieSubtitleCache(video.id, lang)
              .timeout(const Duration(seconds: 3))
              .catchError((_) => <SubtitleLine>[]),
      ]);
      if (!_isCurrentSubtitleRequest(video, generation)) return;
      _englishSubs = tracks.first;
      _russianSubs = tracks.last;
      _isLoadingSubs = false;
      if (_englishSubs.isEmpty) {
        _subtitleError = kIsWeb
            ? 'Сохранённых реплик нет. Включите субтитры в плеере YouTube.'
            : 'YouTube ограничил загрузку реплик. Включите субтитры в плеере YouTube.';
      }
      _syncPosition(_position);
      notifyListeners();
      return;
    }

    if (video.id.isEmpty && video.sourceType == 'youtube') {
      try {
        video = await SupabaseService.addVideo(video);
      } catch (error) {
        // Playback and subtitles still work when the optional cache is down.
        debugPrint('[Subs] Could not save video for subtitle cache: $error');
      }
      if (generation != _subtitleGeneration ||
          _currentVideo?.youtubeId != video.youtubeId) {
        return;
      }
      if (video.id.isNotEmpty) _currentVideo = video;
    }

    // Для фильмов (vidapi) загружаем субтитры из SubDL.
    if (video.sourceType == 'vidapi') {
      await _loadMovieSubtitles(video, _subtitleGeneration, subtitleFallback);
      return;
    }

    // Для прямых источников (Internet Archive) — субтитры из URL,
    // если они приложены к VideoItem.
    if (video.sourceType == 'direct') {
      await _loadDirectSubtitles(video);
      return;
    }

    // Для YouTube видео — стандартный путь
    bool cached = false;
    try {
      final c = await SupabaseService.getSubtitles(video.id, language: 'en')
          .timeout(const Duration(seconds: 3));
      if (generation != _subtitleGeneration) return;
      if (c.isNotEmpty) {
        _englishSubs = c;
        cached = true;
        debugPrint('[Subs] Loaded ${c.length} EN subs from cache');
      }
    } catch (_) {}

    if (generation != _subtitleGeneration) return;
    if (!cached) {
      try {
        final english = await _ytService.getSubtitles(
          video.youtubeId,
          language: 'en',
          dbVideoId: video.id,
        );
        if (generation != _subtitleGeneration) return;
        _englishSubs = english;
        debugPrint('[Subs] YouTube EN subs: ${_englishSubs.length}');
        if (_englishSubs.isNotEmpty) {
          SupabaseService.saveSubtitles(_englishSubs).catchError((_) {});
        }
      } catch (e) {
        if (generation != _subtitleGeneration) return;
        debugPrint('[Subs] EN failed: $e');
        _subtitleError = 'Could not load subtitles';
      }
    }

    _isLoadingSubs = false;
    notifyListeners();

    // Russian subs in background
    _loadRussianSubs(video);
  }

  /// Загрузка субтитров для прямых источников (Internet Archive и т.п.).
  /// Берёт URL из [VideoItem.subtitleUrl] / `subtitleUrlRu`, парсит .srt/.vtt
  /// и при отсутствии русских — автопереводит через DictionaryService.
  Future<void> _loadDirectSubtitles(VideoItem video) async {
    // Кэш в Supabase
    try {
      final cached =
          await SupabaseService.getSubtitles(video.id, language: 'en')
              .timeout(const Duration(seconds: 3));
      if (cached.isNotEmpty) {
        _englishSubs = cached;
      }
    } catch (_) {}

    if (_englishSubs.isEmpty && video.subtitleUrl != null) {
      try {
        final res = await _ytService.client
            .get(Uri.parse(video.subtitleUrl!))
            .timeout(const Duration(seconds: 15));
        if (res.statusCode == 200) {
          final body = _decodeSubtitleBody(res.bodyBytes);
          _englishSubs = VttParser.parse(body, video.id, 'en');
          debugPrint('[DirectSubs] Loaded ${_englishSubs.length} EN lines');
          if (_englishSubs.isNotEmpty) {
            SupabaseService.saveSubtitles(_englishSubs).catchError((_) {});
          }
        }
      } catch (e) {
        debugPrint('[DirectSubs] EN fetch failed: $e');
      }
    }

    if (_englishSubs.isEmpty) {
      _subtitleError = 'Subtitles not found';
    }
    _isLoadingSubs = false;
    notifyListeners();

    // Русские: либо из URL, либо автоперевод
    try {
      if (video.subtitleUrlRu != null) {
        final res = await _ytService.client
            .get(Uri.parse(video.subtitleUrlRu!))
            .timeout(const Duration(seconds: 15));
        if (res.statusCode == 200) {
          final body = _decodeSubtitleBody(res.bodyBytes);
          _russianSubs = VttParser.parse(body, video.id, 'ru');
        }
      }
    } catch (e) {
      debugPrint('[DirectSubs] RU fetch failed: $e');
    }

    if (_russianSubs.isEmpty && _englishSubs.isNotEmpty) {
      _isAutoTranslating = true;
      notifyListeners();
      try {
        _russianSubs = await DictionaryService.translateSubtitles(_englishSubs);
        if (_russianSubs.isNotEmpty) {
          SupabaseService.saveSubtitles(_russianSubs).catchError((_) {});
        }
      } catch (e) {
        debugPrint('[DirectSubs] Auto-translate failed: $e');
      }
      _isAutoTranslating = false;
    }
    notifyListeners();
  }

  /// SRT-файлы часто приходят в windows-1251/cp1251 (особенно русские) или
  /// latin-1. Сначала пробуем UTF-8, при ошибке — latin1.
  String _decodeSubtitleBody(List<int> bytes) {
    try {
      return utf8.decode(bytes);
    } catch (_) {
      return latin1.decode(bytes);
    }
  }

  bool _isCurrentSubtitleRequest(VideoItem video, int generation) =>
      generation == _subtitleGeneration && _currentVideo?.id == video.id;

  /// Subtitle results stay local until their episode is still current. A slow
  /// response from the previous episode can never replace the new transcript.
  Future<void> _loadMovieSubtitles(
      VideoItem video, int generation, MovieSubtitleFallback? fallback) async {
    final tmdbId = int.tryParse(video.youtubeId.trim());
    final imdbId = video.imdbId?.trim();
    if (tmdbId == null && (imdbId == null || imdbId.isEmpty)) {
      _isLoadingSubs = false;
      _subtitleError = 'Отсутствуют TMDB и IMDb ID';
      notifyListeners();
      return;
    }
    var english = await _findMovieSubtitles(video, 'en', generation, fallback);
    if (!_isCurrentSubtitleRequest(video, generation)) return;
    if (_receivedEmbeddedLanguages.contains('en')) english = _englishSubs;
    _englishSubs = english;
    _subtitleError = english.isNotEmpty
        ? null
        : _subdlService.isConfigured
            ? 'Реплики не найдены в SubDL${fallback == null ? '' : ' и плеере. Запустите видео или выберите английские субтитры в плеере'}'
            : fallback == null
                ? 'Для загрузки реплик нужен ключ SubDL'
                : 'Запустите видео или выберите английские субтитры в плеере — реплики загрузятся автоматически, если дорожка доступна.';
    _isLoadingSubs = false;
    if (english.isNotEmpty && !_embeddedSubtitleLanguages.contains('en')) {
      _cacheMovieSubtitles(english);
    }
    notifyListeners();
    unawaited(_loadMovieRussianSubs(video, generation, fallback));
  }

  Future<List<SubtitleLine>> _findMovieSubtitles(VideoItem video,
      String language, int generation, MovieSubtitleFallback? fallback) async {
    try {
      final cached = await _movieSubtitleCache(video.id, language)
          .timeout(const Duration(seconds: 3));
      if (cached.isNotEmpty) return VttParser.repairCached(cached);
    } catch (error) {
      debugPrint('[MovieSubs] $language cache unavailable: $error');
    }
    final direct = language == 'en' ? video.subtitleUrl : video.subtitleUrlRu;
    if (direct != null && direct.isNotEmpty) {
      try {
        final response = await _ytService.client
            .get(Uri.parse(direct))
            .timeout(const Duration(seconds: 15));
        if (response.statusCode == 200) {
          final lines = VttParser.parse(
              _decodeSubtitleBody(response.bodyBytes), video.id, language);
          if (lines.isNotEmpty) return lines;
        }
      } catch (error) {
        debugPrint(
            '[MovieSubs] Direct $language subtitles unavailable: $error');
      }
    }
    try {
      final content = await _subdlService.fetchSubtitle(
        tmdbId: int.tryParse(video.youtubeId.trim()),
        imdbId: video.imdbId,
        language: language,
        seasonNumber: video.seasonNumber,
        episodeNumber: video.episodeNumber,
      );
      if (content != null && content.trim().isNotEmpty) {
        return VttParser.parse(content, video.id, language);
      }
    } catch (error) {
      debugPrint('[MovieSubs] $language subtitles unavailable: $error');
    }
    if (fallback != null && _isCurrentSubtitleRequest(video, generation)) {
      _embeddedSubtitleLanguages.add(language);
      notifyListeners();
      try {
        return await fallback(video, language);
      } catch (error) {
        debugPrint(
            '[MovieSubs] Embedded $language subtitles unavailable: $error');
      }
    }
    return [];
  }

  /// Late tracks are common: the embedded player may not fetch captions until
  /// Play. Only languages that already missed in SubDL can be filled this way.
  void acceptEmbeddedSubtitles(
      String videoId, String language, List<SubtitleLine> lines,
      {bool complete = false}) {
    final video = _currentVideo;
    if (video == null ||
        video.id != videoId ||
        video.sourceType != 'vidapi' ||
        !_embeddedSubtitleLanguages.contains(language) ||
        lines.isEmpty ||
        lines.any(
            (line) => line.videoId != videoId || line.language != language)) {
      return;
    }
    _receivedEmbeddedLanguages.add(language);
    if (complete) {
      _completeEmbeddedLanguages.add(language);
      _cacheMovieSubtitles(lines);
    }
    if (language == 'en') {
      _englishSubs = lines;
      _lastEnIndex = -1;
      _subtitleError = null;
      _isLoadingSubs = false;
    } else if (language == 'ru') {
      _russianSubs = lines;
      _lastRuIndex = -1;
    } else {
      return;
    }
    _syncPosition(_position);
    notifyListeners();
    if (language == 'en' &&
        _movieRussianLookupFinished &&
        _russianSubs.isEmpty &&
        !_isAutoTranslating) {
      unawaited(_translateMovieRussianSubs(video, _subtitleGeneration, lines));
    }
  }

  void _cacheMovieSubtitles(List<SubtitleLine> subtitles) {
    unawaited(_saveMovieSubtitles(subtitles).catchError((Object _) {}));
  }

  Future<void> _loadMovieRussianSubs(
      VideoItem video, int generation, MovieSubtitleFallback? fallback) async {
    final russian =
        await _findMovieSubtitles(video, 'ru', generation, fallback);
    if (!_isCurrentSubtitleRequest(video, generation)) return;
    _movieRussianLookupFinished = true;
    if (_receivedEmbeddedLanguages.contains('ru')) return;
    if (russian.isNotEmpty) {
      _russianSubs = russian;
      _cacheMovieSubtitles(russian);
      notifyListeners();
      return;
    }
    if (_englishSubs.isEmpty) return;
    await _translateMovieRussianSubs(video, generation, _englishSubs);
  }

  Future<void> _translateMovieRussianSubs(
      VideoItem video, int generation, List<SubtitleLine> english) async {
    _isAutoTranslating = true;
    notifyListeners();
    try {
      final translated = await _translateMovieSubtitles(english);
      if (!_isCurrentSubtitleRequest(video, generation) ||
          _receivedEmbeddedLanguages.contains('ru')) {
        return;
      }
      _russianSubs = translated;
      if (translated.isNotEmpty &&
          (!_receivedEmbeddedLanguages.contains('en') ||
              _completeEmbeddedLanguages.contains('en'))) {
        _cacheMovieSubtitles(translated);
      }
    } catch (error) {
      debugPrint('[MovieSubs] Auto-translation unavailable: $error');
    } finally {
      if (_isCurrentSubtitleRequest(video, generation)) {
        _isAutoTranslating = false;
        notifyListeners();
      }
    }
  }

  bool _isAutoTranslating = false;
  bool get isAutoTranslating => _isAutoTranslating;

  Future<void> _loadRussianSubs(VideoItem video) async {
    final generation = _subtitleGeneration;
    _isAutoTranslating = false;
    try {
      final c = await SupabaseService.getSubtitles(video.id, language: 'ru')
          .timeout(const Duration(seconds: 3));
      if (generation != _subtitleGeneration) return;
      if (c.isNotEmpty) {
        _russianSubs = c;
        notifyListeners();
        return;
      }
    } catch (_) {}

    if (generation != _subtitleGeneration) return;
    try {
      final russian = await _ytService.getSubtitles(
        video.youtubeId,
        language: 'ru',
        dbVideoId: video.id,
      );
      if (generation != _subtitleGeneration) return;
      _russianSubs = russian;
      debugPrint('[Subs] RU subs from YT: ${_russianSubs.length}');
      if (_russianSubs.isNotEmpty) {
        SupabaseService.saveSubtitles(_russianSubs).catchError((_) {});
        notifyListeners();
        return; // Success!
      }
    } catch (_) {}

    if (generation != _subtitleGeneration) return;
    // Fallback: Auto-translate english subtitles
    if (_englishSubs.isNotEmpty) {
      debugPrint('[Subs] Native RU subs not found. Auto-translating...');
      _isAutoTranslating = true;
      notifyListeners();

      try {
        final translated =
            await DictionaryService.translateSubtitles(_englishSubs);
        if (generation != _subtitleGeneration) return;
        _russianSubs = translated;
        debugPrint('[Subs] Auto-translated ${_russianSubs.length} lines.');
        if (_russianSubs.isNotEmpty) {
          // Cache to Supabase for next time so we don't translate again
          SupabaseService.saveSubtitles(_russianSubs).catchError((_) {});
        }
      } catch (e) {
        if (generation != _subtitleGeneration) return;
        debugPrint('[Subs] Auto-translation failed: $e');
      }

      _isAutoTranslating = false;
      notifyListeners();
    }
  }

  // Кэшируем индекс последней найденной строки для оптимизации последовательного
  // воспроизведения — в типичном случае позиция меняется монотонно, и можно
  // делать O(1)-проверку, прежде чем уходить в бинарный поиск.
  int _lastEnIndex = -1;
  int _lastRuIndex = -1;

  void updatePosition(Duration pos) {
    if (_syncPosition(pos)) notifyListeners();
  }

  bool _syncPosition(Duration pos) {
    _position = pos;
    final prevEn = _currentEnglishLine;
    final prevRu = _currentRussianLine;
    final ms = pos.inMilliseconds;

    final enRes = _findActiveLineFast(_englishSubs, ms, _lastEnIndex);
    _currentEnglishLine = enRes.line;
    _lastEnIndex = enRes.index;

    final ruRes = _findActiveLineFast(_russianSubs, ms, _lastRuIndex);
    _currentRussianLine = ruRes.line;
    _lastRuIndex = ruRes.index;

    return _currentEnglishLine != prevEn || _currentRussianLine != prevRu;
  }

  /// Синхронно подготавливает состояние для нового видео.
  ///
  /// Вызывается сразу при открытии PlayerScreen, чтобы интерфейс не показывал
  /// субтитры, позицию и последнюю реплику предыдущего видео, пока загружается
  /// новый видеопоток.
  void prepareVideo(VideoItem video,
      {bool notify = true, bool resetQualities = true}) {
    _subtitleGeneration++;
    _embeddedSubtitleLanguages.clear();
    _receivedEmbeddedLanguages.clear();
    _completeEmbeddedLanguages.clear();
    _movieRussianLookupFinished = false;
    _videoScale = 1.0;
    _videoFit = BoxFit.contain;
    _controlsVisible = true;

    _currentVideo = video;

    _englishTrack = [];
    _russianTrack = [];
    _translationEnds = null;
    _currentEnglishLine = null;
    _currentRussianLine = null;

    _lastEnIndex = -1;
    _lastRuIndex = -1;

    _position = Duration.zero;
    _isPlaying = false;

    _isLoadingSubs = true;
    _isAutoTranslating = false;
    _subtitleError = null;

    if (resetQualities) {
      _availableQualities = [];
      _qualityAuto = true;
      _selectedQuality = null;
    }

    if (notify) {
      notifyListeners();
    }
  }

  /// Быстрый поиск активной строки за O(log n) бинарным поиском.
  /// Сначала пробует hot-path: предыдущий индекс / следующий за ним
  /// (типичный случай монотонного воспроизведения) — это даёт O(1).
  _ActiveLineResult _findActiveLineFast(
    List<SubtitleLine> subs,
    int ms,
    int lastIndex,
  ) {
    if (subs.isEmpty) return const _ActiveLineResult(null, -1);

    // The latest cue whose start has passed wins, even when the previous
    // YouTube caption hasn't ended. Match the binary search after a seek.
    if (lastIndex >= 0 && lastIndex < subs.length) {
      final current = subs[lastIndex];
      final next = lastIndex + 1;
      if (ms >= current.startMs &&
          (next == subs.length || ms < subs[next].startMs)) {
        return _ActiveLineResult(
            ms < current.endMs ? current : null, lastIndex);
      }
      if (next < subs.length &&
          ms >= subs[next].startMs &&
          (next + 1 == subs.length || ms < subs[next + 1].startMs)) {
        final line = subs[next];
        return _ActiveLineResult(ms < line.endMs ? line : null, next);
      }
    }

    // Fallback: бинарный поиск по startMs.
    int lo = 0;
    int hi = subs.length - 1;
    int candidate = -1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      final line = subs[mid];
      if (line.startMs <= ms) {
        candidate = mid;
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    if (candidate == -1) return const _ActiveLineResult(null, -1);
    final line = subs[candidate];
    if (ms >= line.startMs && ms < line.endMs) {
      return _ActiveLineResult(line, candidate);
    }
    return _ActiveLineResult(null, candidate);
  }

  void setPlaying(bool p) {
    if (_isPlaying == p) return;
    _isPlaying = p;
    notifyListeners();
  }

  void toggleTranslation() {
    setSubtitleDisplayMode(_showTranslation
        ? SubtitleDisplayMode.english
        : SubtitleDisplayMode.both);
  }

  void setSubtitleDisplayMode(SubtitleDisplayMode mode) {
    if (_subtitleDisplayMode == mode) return;
    _subtitleDisplayMode = mode;
    _onVideoSubtitlesEnabled = mode != SubtitleDisplayMode.hidden;
    _showTranslation =
        mode == SubtitleDisplayMode.both || mode == SubtitleDisplayMode.russian;
    if (_onVideoSubtitlesEnabled) _lastVisibleSubtitleMode = mode;
    notifyListeners();
  }

  void setPlaybackSpeed(double s) {
    if (_playbackSpeed == s) return;
    _playbackSpeed = s;
    notifyListeners();
  }

  void setSubtitleScale(double s) {
    if (_subtitleScale == s) return;
    _subtitleScale = s;
    notifyListeners();
  }

  void toggleOnVideoSubtitles() {
    setSubtitleDisplayMode(_onVideoSubtitlesEnabled
        ? SubtitleDisplayMode.hidden
        : _lastVisibleSubtitleMode);
  }

  void setSubtitleBottomPadding(double p) {
    if (_subtitleBottomPadding == p) return;
    _subtitleBottomPadding = p;
    notifyListeners();
  }

  Duration? seekToLine(int index) {
    if (index >= 0 && index < _englishSubs.length) {
      return _englishSubs[index].startDuration;
    }
    return null;
  }

  void setAvailableQualities(List<String> q, {bool allowAuto = true}) {
    _availableQualities = q;
    _qualityAuto = allowAuto;
    notifyListeners();
  }

  void setSelectedQuality(String? q) {
    if (_selectedQuality == q) return;
    _selectedQuality = q;
    notifyListeners();
  }

  Future<void> loadSubtitlesFromUrl(String url, String language) async {
    if (_currentVideo == null) return;

    // Если субтитры этой группы уже загружены, не грузим повторно
    if (language == 'en' && _englishSubs.isNotEmpty) return;
    if (language == 'ru' && _russianSubs.isNotEmpty) return;

    debugPrint('[PlayerProvider] Loading $language subs from: $url');

    try {
      final response = await _ytService.client.get(Uri.parse(url));
      if (response.statusCode == 200) {
        final lines =
            VttParser.parse(response.body, _currentVideo!.id, language);
        if (language == 'en') {
          _englishSubs = lines;
          // Trigger auto-translation if Russian is missing
          if (_russianSubs.isEmpty) {
            _loadRussianSubs(_currentVideo!);
          }
        } else {
          _russianSubs = lines;
        }
        notifyListeners();
        debugPrint(
            '[PlayerProvider] Loaded ${lines.length} $language lines from URL');
      }
    } catch (e) {
      debugPrint('[PlayerProvider] Failed to load subs from URL: $e');
    }
  }

  // ─────────────────── масштаб видео и видимость интерфейса ───────────────────

  static const double minVideoScale = 1.0;
  static const double maxVideoScale = 3.0;

  /// На сколько субтитры поднимаются, пока виден интерфейс плеера.
  static const double controlsSubtitleLift = 96.0;

  double _videoScale = 1.0;
  BoxFit _videoFit = BoxFit.contain;
  bool _controlsVisible = true;

  double get videoScale => _videoScale;
  BoxFit get videoFit => _videoFit;
  bool get controlsVisible => _controlsVisible;

  /// Фактический нижний отступ субтитров: пока контролы на экране, строка
  /// поднимается над прогресс-баром, после автоскрытия — плавно опускается.
  double get effectiveSubtitleBottomPadding =>
      _subtitleBottomPadding + (_controlsVisible ? controlsSubtitleLift : 0);

  void setVideoScale(double scale) {
    final next = scale.clamp(minVideoScale, maxVideoScale).toDouble();
    if ((next - _videoScale).abs() < 0.001) return;
    _videoScale = next;
    notifyListeners();
  }

  void resetVideoScale() {
    if (_videoScale == 1.0 && _videoFit == BoxFit.contain) return;
    _videoScale = 1.0;
    _videoFit = BoxFit.contain;
    notifyListeners();
  }

  /// Переключение режима вписывания (contain → cover → fill).
  void cycleVideoFit() {
    _videoFit = switch (_videoFit) {
      BoxFit.contain => BoxFit.cover,
      BoxFit.cover => BoxFit.fill,
      _ => BoxFit.contain,
    };
    notifyListeners();
  }

  void setControlsVisible(bool visible) {
    if (_controlsVisible == visible) return;
    _controlsVisible = visible;
    notifyListeners();
  }

  @override
  void dispose() {
    _subtitleGeneration++;
    _ytService.dispose();
    _subdlService.dispose();
    super.dispose();
  }
}

/// Результат поиска активной строки субтитров (строка + её индекс в списке,
/// чтобы можно было кэшировать положение между вызовами `updatePosition`).
class _ActiveLineResult {
  final SubtitleLine? line;
  final int index;
  const _ActiveLineResult(this.line, this.index);
}
