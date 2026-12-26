import 'dart:async';
import 'dart:convert';
import 'dart:collection';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb, listEquals;
import 'package:flutter/services.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:media_kit/media_kit.dart' as mk;
import 'package:media_kit_video/media_kit_video.dart';
import '../../services/movie_stream_service.dart';
import '../../services/stream_quality.dart';
import '../../widgets/player/quality_menu.dart';
import '../../services/picture_in_picture_service.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:provider/provider.dart';

import '../../models/movie.dart';
import '../../models/series_episode.dart';
import '../../widgets/series_episode_picker.dart';
import '../../widgets/movie_web_frame_stub.dart'
    if (dart.library.js_interop) '../../widgets/movie_web_frame.dart';
import '../../services/movie_embed_source.dart';
import '../../services/movie_media_bridge.dart';
import '../../services/embedded_subtitle_bridge.dart';
import '../../services/embedded_subtitle_script.dart';
import '../../models/subtitle_line.dart';
import '../../models/video_item.dart';
import '../../providers/player_provider.dart';
import '../../providers/vocabulary_provider.dart';
import '../../services/tts_service.dart';
import '../../widgets/dual_subtitles_widget.dart' show TappableSubtitleText;
import '../../widgets/word_tap_overlay.dart';
import '../../widgets/player/following_replica_list.dart';
import '../../widgets/player/current_replica_panel.dart';
import '../../widgets/player/movie_playback_pill.dart';
import '../player/player_screen.dart' show PlayerVideoSurface;
import '../../widgets/player/custom_video_controls.dart';
import '../../widgets/player/player_settings_sheet.dart';

/// Название класса сохранено для обратной совместимости.
///
/// Direct playback with a WebView fallback for embed-only sources.
class VidsrcPlayerScreen extends StatefulWidget {
  final Movie movie;

  /// false — только видеоплеер;
  /// true — видеоплеер, управление CineWords и список реплик.
  final bool showReplicas;
  final EpisodeSelection? initialEpisode;

  const VidsrcPlayerScreen({
    super.key,
    required this.movie,
    this.showReplicas = true,
    this.initialEpisode,
  });

  @override
  State<VidsrcPlayerScreen> createState() => _VidsrcPlayerScreenState();
}

class _VidsrcPlayerScreenState extends State<VidsrcPlayerScreen> {
  MovieEmbedSource _source = MovieEmbedSource.vidSrcSh;
  int _generation = 0;
  mk.Player? _native;
  VideoController? _surface;
  bool _resolving = false;
  bool _preferNative = true;
  bool _muted = false;
  bool _overlayReady = false;
  bool _autoplay = true;
  final _buffered = ValueNotifier<Duration>(Duration.zero);
  final _changingQuality = ValueNotifier<bool>(false);
  final Map<String, String> _qualityUrls = {};
  StreamQuality? _hlsQuality;
  String? _masterStreamUrl;
  String? _activeStreamUrl;
  Map<String, String> _streamHeaders = const {};
  Timer? _feedbackTimer;
  int? _skipSeconds;
  void _skip(int seconds) {
    _feedbackTimer?.cancel();
    setState(() => _skipSeconds = seconds);
    _feedbackTimer = Timer(const Duration(milliseconds: 650), () {
      if (mounted) setState(() => _skipSeconds = null);
    });
    _seekRelative(Duration(seconds: seconds));
  }

  String? _activeElement;
  bool get _useOverlay => !_interactWithSource && (_hasNative || _overlayReady);
  void _toggleInterface() {
    _playerProvider.resetVideoScale();
    setState(() {
      _interactWithSource = !_interactWithSource;
      _autoplay = false;
      _overlayReady = false;
    });
  }

  bool get _hasNative => _native != null;
  bool get _directEligible =>
      widget.showReplicas &&
      widget.movie.archiveId == null &&
      widget.movie.isPlayable;
  bool get _controlled => _hasNative || _mediaBridge.isAvailable;

  void _closeNative() {
    _hlsQuality = null;
    final player = _native;
    _native = null;
    _surface = null;
    _resolving = false;
    if (player != null) unawaited(player.dispose());
  }

  Future<void> _startPlayback({bool fallback = false}) async {
    final id = widget.movie.tmdbId;
    if (fallback || !_directEligible || !_preferNative) {
      await _loadReplicas();
      return;
    }
    final generation = _generation;
    bool valid() => mounted && generation == _generation;
    if (!valid()) return;
    _playerProvider.prepareVideo(_video);
    setState(() => _resolving = true);
    await for (final stream in MovieStreamService.candidates(
        tmdbId: id,
        imdbId: widget.movie.imdbId,
        season: _video.seasonNumber,
        episode: _video.episodeNumber)) {
      if (!valid()) return;
      try {
        final player = mk.Player();
        _native = player;
        _surface = VideoController(player);
        bool current() => valid() && identical(_native, player);
        final started = Completer<bool>();
        player.stream.videoParams.listen((params) {
          if (!current()) return;
          final width = params.dw ?? params.w;
          final height = params.dh ?? params.h;
          final ratio = params.aspect ??
              (width != null && height != null && height > 0
                  ? width / height
                  : null);
          if (ratio == null ||
              !ratio.isFinite ||
              ratio <= 0 ||
              ((_videoAspectRatio ?? 0) - ratio).abs() < 0.001) {
            return;
          }
          setState(() => _videoAspectRatio = ratio);
        });
        player.stream.position.listen((position) {
          if (!current()) return;
          if (!started.isCompleted && position > Duration.zero) {
            started.complete(true);
          }
          _eventPosition = position;
          _hasPlaybackPosition = true;
          _playerProvider.updatePosition(position);
          _updateTimeline();
        });
        player.stream.duration.listen((duration) {
          if (!current()) return;
          _duration = duration;
          _updateTimeline();
        });
        player.stream.buffer.listen((value) {
          if (current()) _buffered.value = Duration(seconds: value.inSeconds);
        });
        player.stream.rate.listen((rate) {
          if (current()) _updateTimeline(speed: rate);
        });
        player.stream.playing.listen((playing) {
          if (current()) _setPlaybackState(playing);
        });
        player.stream.error.listen((message) {
          if (!current() || message.isEmpty) return;
          final position = player.state.position;
          Future<void>.delayed(const Duration(seconds: 2), () {
            if (!current() || player.state.position != position) return;
            if (!started.isCompleted) {
              started.complete(false);
            } else if (_playerReady &&
                player.state.playing &&
                !player.state.completed) {
              _fallback();
            }
          });
        });
        setState(() => _resolving = false);
        // Some HLS playlists report no duration until decoding has started.
        await player
            .open(mk.Media(stream.url, httpHeaders: stream.headers), play: true)
            .timeout(const Duration(seconds: 6));
        if (!current()) return;
        final playing =
            await started.future.timeout(const Duration(seconds: 8));
        if (!current()) return;
        if (!playing) throw StateError('Playback failed');
        _masterStreamUrl = stream.url;
        _activeStreamUrl = stream.url;
        _streamHeaders = stream.headers;
        _qualityUrls
          ..clear()
          ..addEntries(
            stream.qualities
                .where((quality) =>
                    quality.quality.trim().isNotEmpty &&
                    quality.quality.toLowerCase() != 'auto')
                .map((quality) => MapEntry(quality.quality, quality.url)),
          );
        _video = _video.copyWith(
            subtitleUrl: stream.subtitleFor('en')?.url,
            subtitleUrlRu: stream.subtitleFor('ru')?.url);
        unawaited(_loadReplicas());
        _playerProvider.setAvailableQualities(_qualityUrls.keys.toList());
        _playerProvider.setSelectedQuality(null);
        bool active() =>
            current() &&
            !_changingQuality.value &&
            _activeStreamUrl == stream.url;
        unawaited(
            StreamQuality.discover(player, stream.url, stream.headers, active)
                .then((result) {
          if (!active() ||
              result.variants.isEmpty ||
              _playerProvider.selectedQuality != null) return;
          _hlsQuality = result;
          _qualityUrls
            ..clear()
            ..addAll(result.variants);
          _playerProvider.setAvailableQualities(_qualityUrls.keys.toList());
        }));
        setState(() => _playerReady = true);
        return;
      } catch (error) {
        if (!valid()) return;
        debugPrint('[MovieStream] native startup: ${error.runtimeType}');
        setState(() {
          _resetTimeline();
          _resolving = true;
        });
      }
    }
    if (valid()) _fallback();
  }

  void _fallback() {
    // Don't persist an automatic fallback as a manual choice.
    _source = MovieEmbedSource.binge;
    unawaited(_reloadPlayer(fallback: true));
  }

  bool _embedVisible = false;

  void _onEmbedStalled() {
    if (_embedVisible ||
        _overlayReady ||
        _interactWithSource ||
        _hasNative ||
        _resolving) {
      return;
    }
    debugPrint('[MovieStream] ${_source.label} no playback event after 10s');
    if (!_tryNextEmbed()) {
      // A loaded iframe can work even if its browser has no subframe bridge.
      setState(() => _embedVisible = true);
    }
  }

  bool _tryNextEmbed() {
    if (!widget.showReplicas ||
        !_preferNative ||
        _embedVisible ||
        _overlayReady ||
        _interactWithSource) {
      return false;
    }
    final order = [
      MovieEmbedSource.binge,
      if ((widget.movie.tmdbId ?? 0) > 0) MovieEmbedSource.vidLink,
      MovieEmbedSource.superEmbed,
      MovieEmbedSource.vidSrcSh,
    ];
    final index = order.indexOf(_source);
    if (index < 0 || index + 1 >= order.length) return false;
    _source = order[index + 1];
    unawaited(_reloadPlayer(fallback: true));
    return true;
  }

  Widget _videoArea(Uri uri, {required bool captionsOnVideo}) {
    if (!widget.showReplicas) return _buildWebView(uri);
    if (_resolving) return const Center(child: CircularProgressIndicator());
    final native = _native;
    return PlayerVideoSurface(
      player: native,
      videoController: _surface,
      embedded: native == null ? _embeddedPlayback : null,
      videoChild: native == null ? _buildWebView(uri) : null,
      videoAspectRatio: _videoAspectRatio,
      controlsEnabled: _useOverlay && _error == null,
      captionsEnabled: captionsOnVideo &&
          !_interactWithSource &&
          _error == null &&
          _hasPlaybackPosition,
      isChangingQuality: _changingQuality,
      onQualityChanged: _changeQuality,
      title: _video.title,
      isFullscreen: _videoFullscreen,
      onBackTap: () => _videoFullscreen
          ? _toggleFullscreen()
          : Navigator.of(context).maybePop(),
      onSettingsTap: _settings,
      onSpeed: _setSpeed,
      onToggleFullscreen: _toggleFullscreen,
      onWordTap: _onWordTap,
      onPictureInPictureTap: _videoFullscreen &&
              PictureInPictureService.isSupported
          ? () async {
              final entered = await PictureInPictureService.enter();
              if (!entered && mounted) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                    content: Text('Режим «Картинка в картинке» недоступен')));
              }
            }
          : null,
      onSourceTap: native == null ? _toggleInterface : null,
      muted: _muted,
      onMute: native == null
          ? () => _sendPlayerCommand('mute', parameters: {'muted': !_muted})
          : null,
    );
  }

  InAppWebViewController? _controller;
  final _webFrame = MovieWebFrame();
  late final MovieMediaBridge _mediaBridge;
  late final EmbeddedSubtitleBridge _subtitleBridge;
  late final String _bridgeToken;
  bool _videoFullscreen = false;

  bool _interactWithSource = false;
  SubtitleDisplayMode get _captions => _playerProvider.subtitleDisplayMode;
  final _playback = ValueNotifier<PlaybackSnapshot>((
    position: Duration.zero,
    duration: Duration.zero,
    buffer: Duration.zero,
    playing: false,
    buffering: false
  ));
  late final _embeddedPlayback = EmbeddedPlayback(
      state: _playback, toggle: _togglePlayback, seek: _seekTo);
  bool _buffering = false;
  void _reportPlayback() {
    _playback.value = (
      position:
          Duration(milliseconds: _eventPosition.inMilliseconds ~/ 200 * 200),
      duration: _duration,
      buffer: _buffered.value,
      playing: _isPlaying,
      buffering: _buffering
    );
  }

  Future<void> _setSpeed(double speed) async {
    final generation = _generation;
    final success =
        await _sendPlayerCommand('speed', parameters: {'rate': speed});
    if (mounted && generation == _generation) {
      _playerProvider.setPlaybackSpeed(success ? speed : _timeline.value.speed);
    }
  }

  Future<void> _changeQuality(String? quality) async {
    final player = _native;
    if (player == null) {
      if (!_mediaBridge.isAvailable || _changingQuality.value) return;
      final generation = _generation;
      _changingQuality.value = true;
      try {
        await _sendPlayerCommand('quality', parameters: {'value': quality});
      } finally {
        if (mounted && generation == _generation) {
          _changingQuality.value = false;
        }
      }
      return;
    }
    if (_hlsQuality?.handle != null) {
      if (_hlsQuality!.select(quality)) {
        _playerProvider.setSelectedQuality(quality);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Не удалось изменить качество')));
      }
      return;
    }
    final targetUrl =
        quality == null ? _masterStreamUrl : _qualityUrls[quality];
    final previousUrl = _activeStreamUrl;
    if (targetUrl == null ||
        previousUrl == null ||
        _changingQuality.value ||
        quality == _playerProvider.selectedQuality) {
      return;
    }

    final generation = _generation;
    final position = player.state.position;
    final wasPlaying = player.state.playing;
    bool current() =>
        mounted && generation == _generation && identical(_native, player);
    _changingQuality.value = true;
    try {
      await player.open(
        mk.Media(targetUrl, httpHeaders: _streamHeaders, start: position),
        play: wasPlaying,
      );
      if (!current()) return;
      _activeStreamUrl = targetUrl;
      _playerProvider.setSelectedQuality(quality);
    } catch (error) {
      if (!current()) return;
      debugPrint('[MovieStream] quality change failed: ${error.runtimeType}');
      try {
        await player.open(
          mk.Media(previousUrl, httpHeaders: _streamHeaders, start: position),
          play: wasPlaying,
        );
      } catch (restoreError) {
        if (current()) {
          debugPrint(
              '[MovieStream] quality restore failed: ${restoreError.runtimeType}');
        }
      }
      if (mounted && current()) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Не удалось изменить качество')),
        );
      }
    } finally {
      if (current()) _changingQuality.value = false;
    }
  }

  void _settings() {
    showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (_) => PlayerSettingsSheet(
            onSpeedChanged: _setSpeed,
            player: _native,
            onQualityChanged: _changeQuality));
  }

  final _timeline = ValueNotifier<MovieTimeline>(
      (position: Duration.zero, duration: Duration.zero, speed: 1.0));

  void _updateTimeline({double? speed}) {
    _reportPlayback();
    if (widget.showReplicas &&
        speed != null &&
        speed != _playerProvider.playbackSpeed) {
      _playerProvider.setPlaybackSpeed(speed);
    }
    _timeline.value = (
      position: Duration(seconds: _eventPosition.inSeconds),
      duration: _duration,
      speed: speed ?? _timeline.value.speed
    );
  }

  void _resetTimeline() {
    _closeNative();
    _qualityUrls.clear();
    _changingQuality.value = false;

    _videoAspectRatio = null;
    _embedVisible = false;
    _interactWithSource = false;
    _muted = false;
    _autoplay = true;
    _buffering = false;
    _isPlaying = false;
    _buffered.value = Duration.zero;
    _feedbackTimer?.cancel();
    _skipSeconds = null;
    _overlayReady = false;
    _activeElement = null;
    _eventPosition = Duration.zero;
    _duration = Duration.zero;
    _updateTimeline(speed: 1);
    _hasPlaybackPosition = false;
  }

  void _toggleFullscreen() {
    SystemChrome.setEnabledSystemUIMode(_videoFullscreen
        ? SystemUiMode.edgeToEdge
        : SystemUiMode.immersiveSticky);
    setState(() {
      _videoFullscreen = !_videoFullscreen;
      _interactWithSource = false;
    });
  }

  bool get _canControl =>
      _controlled || (!_resolving && _source.supportsCommands);
  bool get _canSync => _controlled || _source.supportsPlaybackEvents;

  late final PlayerProvider _playerProvider;
  late VideoItem _video;
  late EpisodeSelection _episode;

  Duration _eventPosition = Duration.zero;
  Duration _duration = Duration.zero;

  bool _isPlaying = false;
  bool _playerReady = false;
  bool _hasPlaybackPosition = false;
  bool _wordSheetOpen = false;
  double? _videoAspectRatio;

  double _progress = 0;
  String? _error;

  Uri? get _embedUri {
    final archive = widget.movie.archiveId;
    if (archive != null && archive.isNotEmpty) {
      return Uri(
          scheme: 'https',
          host: 'archive.org',
          pathSegments: ['embed', archive]);
    }
    final uri = _source.movieUri(widget.movie, episode: _episode);
    if (!widget.showReplicas || uri == null) return uri;
    return uri.replace(queryParameters: {
      ...uri.queryParameters,
      'autoplay': _source == MovieEmbedSource.vidLink ? 'true' : '1'
    });
  }

  Future<void> _loadReplicas() {
    _subtitleBridge.reset(_video.id);
    final loading = _playerProvider.loadVideo(_video,
        subtitleFallback: _hasNative || kIsWeb ? null : _subtitleBridge.load);
    // Retrying captions must preserve the clock of an already playing film.
    _playerProvider.updatePosition(_eventPosition);
    _playerProvider.setPlaying(_isPlaying);
    return loading;
  }

  Future<void> _chooseEpisode() async {
    final episode = await showSeriesEpisodePicker(context,
        movie: widget.movie, selection: _episode);
    if (!mounted || episode == null || episode == _episode) return;
    _mediaBridge.reset();
    _controller = null;
    setState(() {
      _episode = episode;
      _video = widget.movie.toVideoItem(episode: episode);
      _generation++;
      _resetTimeline();
      _isPlaying = false;
      _playerReady = false;
      _hasPlaybackPosition = false;
      _progress = 0;
      _error = null;
    });
    if (widget.showReplicas) _startPlayback();
  }

  void _selectSource(MovieEmbedSource source) {
    if (source == _source && !_hasNative && !_resolving) return;
    _preferNative = false;
    _mediaBridge.reset();
    _controller = null;
    if (widget.showReplicas) {
      _playerProvider.setPlaying(false);
      _playerProvider.updatePosition(Duration.zero);
    }
    setState(() {
      _source = source;
      _video = widget.movie.toVideoItem(episode: _episode);
      _generation++;
      _resetTimeline();
      _isPlaying = false;
      _playerReady = false;
      _hasPlaybackPosition = false;
      _progress = 0;
      _error = null;
    });
    if (widget.showReplicas) _startPlayback();
  }

  Widget _buildSourceSelector() {
    final direct = _resolving || _hasNative;
    return PopupMenuButton<String>(
      tooltip: direct ? 'Плеер CineWords' : 'Источник · ${_source.label}',
      icon: const Icon(Icons.dns_outlined),
      onSelected: (name) {
        if (name == 'native') {
          if (direct) return;
          _preferNative = true;
          _reloadPlayer();
        } else {
          _selectSource(MovieEmbedSource.values.byName(name));
        }
      },
      itemBuilder: (_) => [
        if (_directEligible)
          CheckedPopupMenuItem(
              value: 'native',
              checked: direct,
              child: const Text('Прямой поток')),
        for (final source in MovieEmbedSource.values)
          if (source.movieUri(widget.movie, episode: _episode) != null)
            CheckedPopupMenuItem(
                value: source.name,
                checked: !direct && source == _source,
                child: Text(source.label)),
      ],
    );
  }

  Widget _refreshPlaceholder(Widget child) {
    return LayoutBuilder(builder: (context, constraints) {
      return SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: child),
      );
    });
  }

  @override
  void initState() {
    super.initState();
    final random = Random.secure();
    _bridgeToken = List.generate(
            24, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'))
        .join();

    _mediaBridge = MovieMediaBridge(onState: (state) {
      if (!mounted) return;
      final element = state['mediaId'] as String;
      final w = state['videoWidth'], h = state['videoHeight'];
      if (w is num &&
          h is num &&
          w > 0 &&
          h > 0 &&
          (w / h).isFinite &&
          ((_videoAspectRatio ?? 0) - w / h).abs() > .001) {
        setState(() => _videoAspectRatio = w / h);
      }
      final raw = state['qualities'];
      final levels = raw is List
          ? raw
              .whereType<String>()
              .where((s) => s.isNotEmpty && s.length <= 24)
              .take(32)
              .toSet()
              .toList()
          : <String>[];
      final allowAuto = levels.isEmpty || state['qualityAuto'] != false;
      if (!listEquals(levels, _playerProvider.availableQualities) ||
          allowAuto != _playerProvider.qualityAuto) {
        _playerProvider.setAvailableQualities(levels, allowAuto: allowAuto);
      }
      final selected = state['quality'];
      _playerProvider.setSelectedQuality(
          selected is String && levels.contains(selected) ? selected : null);
      final muted = state['muted'] == true;
      _buffering = state['buffering'] == true;
      final ready = (_activeElement == element && _overlayReady) ||
          state['cleanFrame'] == true;
      if (ready) _autoplay = false;
      final buffered = state['buffered'];
      if (buffered is num &&
          buffered.isFinite &&
          buffered >= 0 &&
          buffered < 864000) {
        _buffered.value = Duration(seconds: buffered.floor());
      }
      if (_overlayReady != ready || _muted != muted) {
        setState(() {
          _overlayReady = ready;
          _muted = muted;
        });
      }
      _activeElement = element;
      _handlePlayerEvent([
        {
          'source': 'vidspark-player',
          'event': 'playerstatus',
          'currentTime': state['currentTime'],
          'duration': state['duration'],
          'paused': state['paused'],
          'speed': state['speed'],
        }
      ]);
    });

    if (widget.showReplicas) _playerProvider = context.read<PlayerProvider>();
    _episode = widget.initialEpisode ?? const EpisodeSelection();
    _video = widget.movie.toVideoItem(episode: _episode);
    _subtitleBridge =
        EmbeddedSubtitleBridge(onSubtitles: (id, language, lines, complete) {
      if (mounted && widget.showReplicas && _video.id == id) {
        _playerProvider.acceptEmbeddedSubtitles(id, language, lines,
            complete: complete);
      }
    });

    if (widget.showReplicas) {
      _source = MovieEmbedSource.binge;
      _resolving = _preferNative && _directEligible;
      _playerProvider.prepareVideo(
        _video,
        notify: false,
      );

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _startPlayback();
      });

      // Реплики следуют за фактическим currentTime видео, включая буферизацию.
    }
  }

  /// Локальная HTML-обёртка необходима, потому что VidSpark API
  /// предназначен для iframe:
  ///
  /// iframe.contentWindow.postMessage(...)
  ///
  /// Обёртка также позволяет проверять source и origin событий.
  String _buildPlayerHtml(Uri uri) {
    final parentOrigin = kIsWeb ? jsonEncode(Uri.base.origin) : 'null';
    final escapedUrl = const HtmlEscape(
      HtmlEscapeMode.attribute,
    ).convert(uri.toString());

    return '''
<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">

  <meta
    name="viewport"
    content="width=device-width,
             initial-scale=1,
             maximum-scale=1,
             user-scalable=no"
  >

  <style>
    html,
    body {
      width: 100%;
      height: 100%;
      margin: 0;
      padding: 0;
      overflow: hidden;
      background: #000000;
    }

    #vidspark-player {
      display: block;
      width: 100%;
      height: 100%;
      margin: 0;
      padding: 0;
      border: 0;
      background: #000000;
    }
  </style>
</head>

<body>
  <iframe
    id="vidspark-player"
    src="$escapedUrl"
    title="${_source.label} player"
    allow="autoplay; fullscreen; picture-in-picture; encrypted-media"
    allowfullscreen
    referrerpolicy="origin"
  ></iframe>

  <script>
    (() => {
      const VIDSPARK_ORIGIN = ${jsonEncode(uri.origin)};
      const playerFrame = document.getElementById('vidspark-player');

      function sendToFlutter(handlerName, payload) {
        if ($kIsWeb) {
          window.parent.postMessage(JSON.stringify({handler: handlerName, payload}), $parentOrigin);
          return;
        }
        if (
          window.flutter_inappwebview &&
          typeof window.flutter_inappwebview.callHandler === 'function'
        ) {
          window.flutter_inappwebview.callHandler(
            handlerName,
            JSON.stringify(payload)
          );
        }
      }

      window.addEventListener('message', (event) => {
        let message = event.data;
        if (typeof message === 'string') {
          try { message = JSON.parse(message); } catch (_) { return; }
        }

        if ($kIsWeb && event.source === window.parent && event.origin === $parentOrigin) {
          window.__cinewordsSendPlayerCommand(message);
          return;
        }
        if (event.source !== playerFrame.contentWindow) {
          return;
        }

        if (event.origin !== VIDSPARK_ORIGIN) {
          return;
        }

        if (${_source == MovieEmbedSource.vidLink} && message?.type === 'PLAYER_EVENT') {
          const data = message.data;
          if (!data || !['play','pause','seeked','ended','timeupdate'].includes(data.event)) return;
          message = {source: 'vidspark-player', event: data.event,
            currentTime: data.currentTime, duration: data.duration};
        }
        if (${_source == MovieEmbedSource.binge} && message?.source === 'bingeapi_player') {
          const {event, info} = message;
          message = {source: 'vidspark-player', event};
          if (event === 'time' || event === 'seek') message.currentTime = info;
          if (event === 'duration') message.duration = info;
        }
        if (${_source == MovieEmbedSource.vidSrcSh} && message?.type === 'PLAYER_EVENT') {
          const data = message.data;
          if (!data || typeof data !== 'object') return;
          const events = {playing: 'play', paused: 'pause', completed: 'ended', seeked: 'seeked'};
          if (!events[data.player_status]) return;
          message = {
            source: 'vidspark-player',
            event: events[data.player_status],
            currentTime: data.player_progress,
            duration: data.player_duration,
            playerInfo: data.player_info
          };
        }

        if (!message || message.source !== 'vidspark-player') {
          return;
        }

        sendToFlutter('cinewordsPlayerEvent', message);
      });

      window.__cinewordsSendPlayerCommand = (command) => {
        if (!playerFrame || !playerFrame.contentWindow) {
          return false;
        }

        playerFrame.contentWindow.postMessage(
          command,
          VIDSPARK_ORIGIN
        );

        return true;
      };

      playerFrame.addEventListener('load', () => {
        sendToFlutter('cinewordsPlayerReady', {
          ready: true
        });

        if (${widget.showReplicas && _source.supportsCommands}) setTimeout(() => {
          window.__cinewordsSendPlayerCommand({
            action: 'getStatus'
          });
        }, 500);
      });
    })();
  </script>
</body>
</html>
''';
  }

  void _handlePlayerEvent(List<dynamic> arguments,
      {bool metadataOnly = false}) {
    if (arguments.isEmpty || !mounted) {
      return;
    }

    try {
      final dynamic raw = arguments.first;
      final Map<String, dynamic> data;

      if (raw is String) {
        final decoded = jsonDecode(raw);

        if (decoded is! Map) {
          return;
        }

        data = Map<String, dynamic>.from(decoded);
      } else if (raw is Map) {
        data = Map<String, dynamic>.from(raw);
      } else {
        return;
      }

      if (data['source'] != 'vidspark-player') {
        return;
      }

      final info = data['playerInfo'];
      if (widget.movie.isSeries && info is Map) {
        final matches = (widget.movie.imdbId != null &&
                info['imdb'] == widget.movie.imdbId) ||
            (widget.movie.tmdbId != null &&
                '${info['tmdb']}' == '${widget.movie.tmdbId}');
        final episode = matches ? EpisodeSelection.fromPlayerInfo(info) : null;
        if (episode != null && episode != _episode) {
          setState(() {
            _episode = episode;
            _video = widget.movie.toVideoItem(episode: episode);
            _resetTimeline();
          });
          if (widget.showReplicas) _startPlayback();
        }
      }
      // The iframe can already be playing even when the subframe script
      // is unavailable. Never keep a poster over a playing film.
      if (widget.showReplicas &&
          !_embedVisible &&
          (data['event'] == 'play' ||
              (const ['time', 'timeupdate', 'playerstatus']
                      .contains(data['event']) &&
                  (_readDouble(data['currentTime']) ?? 0) > 0))) {
        setState(() => _embedVisible = true);
      }
      if (metadataOnly) return;

      final event = data['event']?.toString() ?? '';
      final currentTime = _readDouble(data['currentTime']);
      final duration = _readDouble(data['duration']);

      if (currentTime != null && currentTime.isFinite && currentTime >= 0) {
        if (!_hasPlaybackPosition) {
          setState(() => _hasPlaybackPosition = true);
        }
        _eventPosition = Duration(
          milliseconds: (currentTime * 1000).round(),
        );

        if (widget.showReplicas) {
          _playerProvider.updatePosition(_eventPosition);
        }
      }

      if (duration != null && duration.isFinite && duration > 0) {
        _duration = Duration(
          milliseconds: (duration * 1000).round(),
        );
      }

      final speed = _readDouble(data['speed']);
      _updateTimeline(
          speed: speed != null && speed.isFinite && speed > 0 ? speed : null);
      switch (event) {
        case 'play':
          _setPlaybackState(true);
          break;

        case 'pause':
        case 'ended':
          _setPlaybackState(false);
          break;

        case 'playerstatus':
          final paused = data['paused'];

          if (paused is bool) {
            _setPlaybackState(!paused);
          }
          break;

        case 'seeked':
        case 'timeupdate':
          break;
      }
    } catch (error, stackTrace) {
      debugPrint('[VidSpark] Invalid player event: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  double? _readDouble(dynamic value) {
    if (value is num) {
      return value.toDouble();
    }

    if (value is String) {
      return double.tryParse(value);
    }

    return null;
  }

  void _setPlaybackState(bool playing) {
    final changed = _isPlaying != playing;
    _isPlaying = playing;

    if (widget.showReplicas && changed) {
      _playerProvider.setPlaying(playing);
    }

    if (mounted && changed) {
      _reportPlayback();
      setState(() {});
    }
  }

  Future<bool> _sendPlayerCommand(
    String action, {
    Map<String, dynamic> parameters = const {},
  }) async {
    final native = _native;
    if (native != null) {
      if (!_playerReady) return false;
      try {
        switch (action) {
          case 'togglePlay':
            await native.playOrPause();
          case 'seek':
            await native.seek(Duration(
                milliseconds: ((parameters['time'] as num) * 1000).round()));
          case 'speed':
            await native.setRate(parameters['rate'] as double);
          default:
            return false;
        }
        return mounted && identical(_native, native);
      } catch (_) {
        return false;
      }
    }
    if (_mediaBridge.isAvailable) {
      final generation = _generation;
      final success = await _mediaBridge.send(action, parameters: parameters);
      if (!success &&
          mounted &&
          generation == _generation &&
          action != 'getStatus') {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(
              'Источник не выполнил команду. Управление доступно на самом видео.'),
        ));
      }
      return success;
    }
    if (!_source.supportsCommands) return false;
    final controller = _controller;

    final command = jsonEncode({
      'action': action,
      ...parameters,
    });

    if (kIsWeb) return _webFrame.send(command);
    if (controller == null) return false;
    try {
      final result = await controller.evaluateJavascript(
        source: '''
          (() => {
            if (
              typeof window.__cinewordsSendPlayerCommand === 'function'
            ) {
              return window.__cinewordsSendPlayerCommand($command);
            }

            return false;
          })();
        ''',
      );
      return result == true;
    } catch (error) {
      debugPrint(
        '[VidSpark] Failed to send command "$action": $error',
      );
      return false;
    }
  }

  Future<void> _togglePlayback() async {
    _autoplay = false;
    await _sendPlayerCommand('togglePlay');
  }

  Future<void> _seekTo(Duration position) async {
    if (!_canControl) return;
    var milliseconds = position.inMilliseconds;

    if (milliseconds < 0) {
      milliseconds = 0;
    }

    if (_duration > Duration.zero && milliseconds > _duration.inMilliseconds) {
      milliseconds = _duration.inMilliseconds;
    }

    final target = Duration(milliseconds: milliseconds);
    final generation = _generation;
    final videoId = _video.id;

    final success = await _sendPlayerCommand(
      'seek',
      parameters: {
        'time': target.inMilliseconds / 1000,
      },
    );
    if (!success ||
        !mounted ||
        generation != _generation ||
        videoId != _video.id) {
      return;
    }

    _eventPosition = target;
    _updateTimeline();

    if (widget.showReplicas) {
      _playerProvider.updatePosition(target);
    }
  }

  Future<void> _seekRelative(Duration difference) async {
    final currentPosition =
        widget.showReplicas ? _playerProvider.position : _eventPosition;

    await _seekTo(currentPosition + difference);
  }

  Future<void> _requestPlayerStatus() async {
    await _sendPlayerCommand('getStatus');
  }

  Future<void> _reloadPlayer({bool fallback = false}) async {
    if (!mounted) return;
    _mediaBridge.reset();
    _controller = null;
    _resetTimeline();
    _video = widget.movie.toVideoItem(episode: _episode);
    _isPlaying = false;
    _playerReady = false;
    _hasPlaybackPosition = false;

    if (widget.showReplicas) {
      _playerProvider.updatePosition(Duration.zero);
      _playerProvider.setPlaying(false);
    }

    setState(() {
      _generation++;
      _error = null;
      _progress = 0;
    });
    if (widget.showReplicas) _startPlayback(fallback: fallback);
  }

  Future<bool> _handleBack() async {
    if (_videoFullscreen) {
      _toggleFullscreen();
      return false;
    }
    // В iframe собственная история не должна блокировать закрытие экрана.
    // Проверяем только историю главной HTML-обёртки.
    final controller = _controller;

    if (controller != null && await controller.canGoBack()) {
      await controller.goBack();
      return false;
    }

    return true;
  }

  @override
  void dispose() {
    if (_videoFullscreen) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
    _closeNative();
    _feedbackTimer?.cancel();
    _buffered.dispose();
    _changingQuality.dispose();
    _playback.dispose();
    _timeline.dispose();

    _webFrame.dispose();
    _subtitleBridge.reset(null);
    _mediaBridge.reset();
    if (widget.showReplicas) {
      _playerProvider.setPlaying(false);
    }

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.showReplicas) {
      context.select<PlayerProvider, SubtitleDisplayMode>(
          (p) => p.subtitleDisplayMode);
    }
    final uri = _embedUri;

    if (uri == null) {
      return Scaffold(
        appBar: AppBar(
          title: Text(widget.movie.title),
        ),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'У фильма отсутствует IMDb или TMDB идентификатор.',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }

    return WillPopScope(
      onWillPop: _handleBack,
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: _videoFullscreen
            ? null
            : AppBar(
                backgroundColor: const Color(0xff111111),
                foregroundColor: Colors.white,
                title: Text(
                  widget.movie.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                actions: [
                  if (widget.movie.isSeries)
                    TextButton(
                        style:
                            TextButton.styleFrom(foregroundColor: Colors.white),
                        onPressed: _chooseEpisode,
                        child: Text(_episode.code)),
                  if (widget.showReplicas &&
                      !_useOverlay &&
                      (_mediaBridge.isAvailable || _interactWithSource))
                    IconButton(
                        tooltip: _interactWithSource
                            ? 'Управление CineWords'
                            : 'Управление источника',
                        icon: Icon(_interactWithSource
                            ? Icons.smart_display_outlined
                            : Icons.touch_app_outlined),
                        onPressed: _toggleInterface),
                  if (!_useOverlay || !widget.showReplicas)
                    if (widget.showReplicas &&
                        _controlled &&
                        !_interactWithSource)
                      IconButton(
                          tooltip: 'Качество',
                          onPressed: _settings,
                          icon: const Icon(Icons.high_quality_rounded))
                    else
                      const SourceQualityButton(),
                  if (widget.movie.archiveId == null) _buildSourceSelector(),
                  if (!widget.showReplicas)
                    IconButton(
                        tooltip: 'Обновить',
                        onPressed: _reloadPlayer,
                        icon: const Icon(Icons.refresh_rounded)),
                ],
              ),
        body: SafeArea(
          top: false,
          bottom: !_videoFullscreen,
          child: LayoutBuilder(builder: (context, constraints) {
            final width = constraints.maxWidth;
            final height = constraints.maxHeight;
            final custom = widget.showReplicas;
            // In very short windows the second row of controls would cover the film.
            final full = _videoFullscreen || !custom || height < 200;
            final split = !full && width >= 540 && width > height;
            final panel = custom && !full && !_interactWithSource;
            final videoWidth = split ? width * .6 : width;
            // The video, current cue, transcript and lower controls have
            // separate paint/layout areas. Leave enough room for the list.
            final controlsHeight = panel ? 92.0 : 0.0;
            final cueHeight = custom && !full
                ? (height * .24).clamp(52.0, 100.0).toDouble()
                : 0.0;
            final room = height - controlsHeight - cueHeight;
            final videoHeight = full
                ? height
                : split
                    ? room
                    : (width / (_videoAspectRatio ?? (16 / 9)))
                        .clamp(min(104.0, room * .76),
                            room - min(72.0, room * .24))
                        .toDouble();
            return Stack(children: [
              // Preserve this subtree when rotating or entering fullscreen.
              Positioned(
                  left: 0,
                  top: 0,
                  width: videoWidth,
                  height: videoHeight,
                  child: _videoArea(uri, captionsOnVideo: full)),
              if (custom &&
                  !_hasNative &&
                  !_resolving &&
                  !_interactWithSource &&
                  !_overlayReady &&
                  !_embedVisible &&
                  _error == null)
                Positioned(
                    left: 0,
                    top: 0,
                    width: videoWidth,
                    height: videoHeight,
                    child: _MovieLoadingCover(
                        key: ValueKey(_generation),
                        movie: widget.movie,
                        episode: _episode,
                        onStalled: _onEmbedStalled)),
              if (_skipSeconds != null && _useOverlay)
                Positioned(
                    left: 0,
                    top: 0,
                    width: videoWidth,
                    height: videoHeight,
                    child: IgnorePointer(
                        child: Align(
                            alignment:
                                Alignment(_skipSeconds! < 0 ? -.65 : .65, 0),
                            child: Chip(
                                backgroundColor: Colors.black87,
                                side: BorderSide.none,
                                label: Text(_skipSeconds! < 0 ? '−5 с' : '+5 с',
                                    style: const TextStyle(
                                        color: Colors.white)))))),
              if (custom && _videoFullscreen && !_useOverlay)
                Positioned(
                    top: 0,
                    left: 8,
                    child: SafeArea(
                        child: IconButton.filledTonal(
                            tooltip: 'Закрыть полный экран',
                            icon: const Icon(Icons.fullscreen_exit_rounded),
                            onPressed: _toggleFullscreen))),
              if (custom && _videoFullscreen && _interactWithSource)
                Positioned(
                    top: 0,
                    right: 8,
                    child: SafeArea(
                        child: IconButton.filledTonal(
                            onPressed: _toggleInterface,
                            tooltip: 'Управление CineWords',
                            icon: const Icon(Icons.smart_display_outlined)))),
              if (custom && !full)
                Positioned(
                  left: 0,
                  top: videoHeight,
                  width: videoWidth,
                  height: cueHeight,
                  child: CurrentReplicaPanel(
                    dark: true,
                    hasPlaybackPosition: _hasPlaybackPosition,
                    onWordTap: _onWordTap,
                  ),
                ),
              if (custom && !full)
                Positioned(
                  left: split ? videoWidth : 0,
                  right: 0,
                  top: split ? 0 : videoHeight + cueHeight,
                  bottom: split ? 0 : controlsHeight,
                  child: RefreshIndicator(
                      onRefresh: _reloadPlayer, child: _buildReplicas()),
                ),
              if (panel)
                Positioned(
                    left: 8,
                    width: max(0.0, videoWidth - 16),
                    bottom: 8,
                    child: SafeArea(
                        top: false,
                        bottom: full,
                        child: Center(
                            child: ConstrainedBox(
                                constraints:
                                    const BoxConstraints(maxWidth: 680),
                                child: _buildCineWordsControls())))),
            ]);
          }),
        ),
      ),
    );
  }

  void _onPlayerReady() {
    setState(() {
      _playerReady = true;
      _progress = 1;
    });

    if (widget.showReplicas && _source.supportsCommands) {
      _requestPlayerStatus();
      if (_autoplay && !_mediaBridge.isAvailable && !_interactWithSource) {
        _sendPlayerCommand('play');
      }
    }
  }

  Widget _buildWebView(Uri uri) {
    final generation = _generation;
    bool isCurrent() => mounted && generation == _generation;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (kIsWeb)
          _webFrame.build(generation, _buildPlayerHtml(uri),
              (handler, payload) {
            if (!isCurrent()) return;
            if (handler == 'cinewordsPlayerEvent' &&
                _source.supportsPlaybackEvents) {
              _handlePlayerEvent([payload]);
            } else if (handler == 'cinewordsPlayerReady') {
              _onPlayerReady();
            }
          })
        else
          InAppWebView(
            key: ValueKey(_generation),
            initialUserScripts: !widget.showReplicas
                ? null
                : UnmodifiableListView([
                    UserScript(
                      source: movieMediaBridgeScript.replaceAll(
                          '__CINEWORDS_BRIDGE_TOKEN__', _bridgeToken),
                      injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
                      forMainFrameOnly: false,
                    ),
                    UserScript(
                        source: embeddedSubtitleScript,
                        injectionTime:
                            UserScriptInjectionTime.AT_DOCUMENT_START,
                        forMainFrameOnly: false),
                  ]),
            initialData: InAppWebViewInitialData(
              data: _buildPlayerHtml(uri),
              mimeType: 'text/html',
              encoding: 'utf-8',
              baseUrl: WebUri('https://cinewords.local/player/'),
            ),
            initialSettings: InAppWebViewSettings(
              javaScriptEnabled: true,
              allowsInlineMediaPlayback: true,
              mediaPlaybackRequiresUserGesture: false,
              useShouldOverrideUrlLoading: true,
              supportMultipleWindows: true,
              javaScriptCanOpenWindowsAutomatically: false,
              thirdPartyCookiesEnabled: true,
              transparentBackground: false,
              disableContextMenu: true,
            ),
            onWebViewCreated: (controller) {
              if (!isCurrent()) return;
              _controller = controller;

              if (widget.showReplicas) {
                controller.addJavaScriptHandler(
                    handlerName: 'cinewordsStartRequested',
                    callback: (arguments) =>
                        isCurrent() &&
                        _autoplay &&
                        !_interactWithSource &&
                        (!_mediaBridge.isAvailable ||
                            (arguments.isNotEmpty &&
                                arguments.first is Map &&
                                _mediaBridge
                                    .ownsMedia(arguments.first['mediaId']))) &&
                        _error == null);
                controller.addJavaScriptHandler(
                    handlerName: 'cinewordsSubtitleRequest',
                    callback: (arguments) {
                      if (!isCurrent() ||
                          !widget.showReplicas ||
                          arguments.isEmpty) {
                        return null;
                      }
                      final raw = arguments.first;
                      if (raw is! Map ||
                          !_mediaBridge.ownsMedia(raw['mediaId']) ||
                          raw['duration'] is! num ||
                          !(raw['duration'] as num).isFinite ||
                          (raw['duration'] as num) < 60) {
                        return null;
                      }
                      return _subtitleBridge.request(raw);
                    });
                controller.addJavaScriptHandler(
                    handlerName: 'cinewordsSubtitleData',
                    callback: (arguments) {
                      if (!isCurrent() ||
                          !widget.showReplicas ||
                          arguments.isEmpty) {
                        return false;
                      }
                      final raw = arguments.first;
                      if (raw is! Map ||
                          !_mediaBridge.ownsMedia(raw['mediaId'])) {
                        return false;
                      }
                      return _subtitleBridge.accept(raw);
                    });

                controller.addJavaScriptHandler(
                  handlerName: 'cinewordsMediaState',
                  callback: (arguments) {
                    if (!isCurrent() || arguments.isEmpty) return null;
                    final wasAvailable = _mediaBridge.isAvailable;
                    final command = _mediaBridge.report(arguments.first);
                    if (wasAvailable != _mediaBridge.isAvailable) {
                      if (!_mediaBridge.isAvailable) {
                        _overlayReady = false;
                        _activeElement = null;
                        _playerProvider.setAvailableQualities(const []);
                        _playerProvider.setSelectedQuality(null);
                        _interactWithSource = false;
                        _setPlaybackState(false);
                      }
                      setState(() {});
                    }
                    final raw = arguments.first;
                    if (raw is! Map ||
                        !_mediaBridge.ownsMedia(raw['mediaId'])) {
                      return null;
                    }
                    final custom = !_interactWithSource && _error == null;
                    return {
                      'overlay': custom,
                      'autoplay': custom && _autoplay,
                      'command': command
                    };
                  },
                );
                controller.addJavaScriptHandler(
                  handlerName: 'cinewordsMediaCommandResult',
                  callback: (arguments) {
                    if (isCurrent() && arguments.isNotEmpty) {
                      _mediaBridge.acknowledge(arguments.first);
                    }
                    return null;
                  },
                );
              }
              controller.addJavaScriptHandler(
                handlerName: 'cinewordsPlayerEvent',
                callback: (arguments) {
                  if (isCurrent() && _source.supportsPlaybackEvents) {
                    _handlePlayerEvent(arguments,
                        metadataOnly: _mediaBridge.isAvailable);
                  }
                  return null;
                },
              );

              controller.addJavaScriptHandler(
                handlerName: 'cinewordsPlayerReady',
                callback: (_) {
                  if (!isCurrent()) {
                    return null;
                  }

                  _onPlayerReady();
                  return null;
                },
              );
            },
            onLoadStart: (_, __) {
              if (!isCurrent()) return;

              setState(() {
                _error = null;
                _progress = 0;
                _playerReady = false;
              });
            },
            onLoadStop: (_, __) {
              if (!isCurrent()) return;

              // Это окончание загрузки локальной HTML-обёртки.
              // iframe VidSpark может продолжать загрузку.
              setState(() {
                if (_progress < 0.9) {
                  _progress = 0.9;
                }
              });
            },
            onProgressChanged: (_, progress) {
              if (!isCurrent() || _playerReady) {
                return;
              }

              setState(() {
                final value = progress / 100;

                // Последние 10% оставляем загрузке iframe.
                _progress = value * 0.9;
              });
            },
            onReceivedError: (_, request, error) {
              if (!isCurrent() ||
                  (request.isForMainFrame != true &&
                      (request.url.host != uri.host ||
                          request.url.path != uri.path))) {
                return;
              }
              debugPrint(
                  '[MovieStream] ${_source.label} WebView ${error.type}');
              if (_tryNextEmbed()) return;

              setState(() {
                _error = error.description;
              });
            },
            onReceivedHttpError: (_, request, response) {
              if (!isCurrent() ||
                  (response.statusCode ?? 0) < 400 ||
                  request.url.host != uri.host ||
                  request.url.path != uri.path) {
                return;
              }
              debugPrint(
                  '[MovieStream] ${_source.label} HTTP ${response.statusCode}');
              if (_tryNextEmbed()) return;
              setState(() {
                _error = response.statusCode != 404
                    ? '${_source.label} · HTTP ${response.statusCode}'
                    : widget.movie.isSeries
                        ? 'Источник не нашёл эту серию. Проверьте сезон и номер серии или выберите другой источник.'
                        : 'Источник не нашёл фильм. Выберите другой источник.';
              });
            },
            shouldOverrideUrlLoading: (_, action) async {
              final url = action.request.url;

              if (url == null) {
                return NavigationActionPolicy.CANCEL;
              }

              final scheme = url.scheme.toLowerCase();

              if (scheme == 'about' || scheme == 'data') {
                return NavigationActionPolicy.ALLOW;
              }

              if (scheme != 'http' && scheme != 'https') {
                return NavigationActionPolicy.CANCEL;
              }

              // Навигация ресурсов и документов внутри VidSpark iframe.
              if (action.isForMainFrame != true) {
                return NavigationActionPolicy.ALLOW;
              }

              final host = url.host.toLowerCase();

              if (host == 'cinewords.local' ||
                  host == 'vidspark.to' ||
                  host.endsWith('.vidspark.to')) {
                return NavigationActionPolicy.ALLOW;
              }

              // Запрещаем внешним страницам заменять основной экран WebView.
              return NavigationActionPolicy.CANCEL;
            },
            onCreateWindow: (_, __) async {
              // Блокируем popup-окна.
              return false;
            },
          ),
        if (_progress < 1 && _error == null)
          Align(
            alignment: Alignment.topCenter,
            child: LinearProgressIndicator(
              value: _progress > 0 ? _progress : null,
            ),
          ),
        if (_error != null)
          ColoredBox(
            color: Colors.black,
            child: SingleChildScrollView(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.error_outline_rounded,
                      color: Colors.white70,
                      size: 48,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      _error!,
                      style: const TextStyle(
                        color: Colors.white,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: _reloadPlayer,
                      icon: const Icon(Icons.refresh_rounded),
                      label: const Text('Повторить'),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  static const _captionLabels = {
    SubtitleDisplayMode.both: 'EN + RU',
    SubtitleDisplayMode.english: 'English',
    SubtitleDisplayMode.russian: 'Русский',
    SubtitleDisplayMode.hidden: 'Выкл.',
  };

  Future<void> _selectCaptions() async {
    final mode = await showModalBottomSheet<SubtitleDisplayMode>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (sheet) => SafeArea(
          child: ListView(shrinkWrap: true, children: [
        for (final entry in _captionLabels.entries)
          ListTile(
              title: Text(entry.value),
              selected: _captions == entry.key,
              trailing: _captions == entry.key
                  ? const Icon(Icons.check_circle)
                  : null,
              onTap: () => Navigator.pop(sheet, entry.key)),
      ])),
    );
    if (!mounted) return;

    if (mode == null) return;
    _playerProvider.setSubtitleDisplayMode(mode);
  }

  Widget _buildCineWordsControls() {
    return Selector<PlayerProvider, (int?, List<SubtitleLine>)>(
      selector: (_, p) => p.englishSubs.isEmpty
          ? (p.currentRussianIndex, p.russianSubs)
          : (p.currentEnglishIndex, p.englishSubs),
      builder: (context, state, _) {
        final enabled = _canControl &&
            (_playerReady || _mediaBridge.isAvailable) &&
            _error == null;
        final index = _hasPlaybackPosition ? state.$1 : null;
        final lines = state.$2;
        VoidCallback? jump(int offset) {
          if (!enabled || index == null) return null;
          final target = index + offset;
          if (target < 0 || target >= lines.length) return null;
          return () => _seekTo(lines[target].startDuration);
        }

        return MoviePlaybackPill(
          key: ValueKey((_generation, _video.id)),
          timeline: _timeline,
          buffered: _buffered,
          isPlaying: _isPlaying,
          isFullscreen: _videoFullscreen,
          muted: _muted,
          onMute: _mediaBridge.isAvailable
              ? () => _sendPlayerCommand('mute', parameters: {'muted': !_muted})
              : null,
          onPlayPause: enabled ? _togglePlayback : null,
          onSeek: enabled ? _seekTo : null,
          onSpeed: enabled && _controlled ? _setSpeed : null,
          onSeekBack: enabled ? () => _skip(-5) : null,
          onSeekForward: enabled ? () => _skip(5) : null,
          onLineStart: jump(0),
          onPrevious: jump(-1),
          onNext: jump(1),
          onSettings: enabled ? _settings : null,
          captions: _captionLabels[_captions]!,
          onCaptions: _selectCaptions,
          onFullscreen: _toggleFullscreen,
        );
      },
    );
  }

  Widget _buildReplicas() {
    return Selector<PlayerProvider, Object>(
      selector: (_, p) => (
        p.englishSubs.isEmpty ? p.currentRussianIndex : p.currentEnglishIndex,
        p.englishSubs,
        p.russianSubs,
        p.isLoadingSubs,
        p.isWaitingForEmbeddedSubtitles,
        p.subtitleError
      ),
      builder: (context, _, __) {
        final provider = context.read<PlayerProvider>();
        if (provider.isLoadingSubs && provider.russianSubs.isEmpty) {
          return _refreshPlaceholder(ColoredBox(
            color: const Color(0xFF111111),
            child: Center(
                child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const CircularProgressIndicator(),
                        if (provider.isWaitingForEmbeddedSubtitles) ...[
                          const SizedBox(height: 16),
                          const Text(
                              'Ищем реплики в плеере. Если видео ещё не запущено, нажмите Play.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: Colors.white70)),
                        ],
                      ],
                    ))),
          ));
        }

        final russianOnly = provider.englishSubs.isEmpty;
        final lines = russianOnly ? provider.russianSubs : provider.englishSubs;
        final currentIndex = _canSync && _hasPlaybackPosition
            ? (russianOnly
                ? provider.currentRussianIndex
                : provider.currentEnglishIndex)
            : null;

        if (lines.isEmpty) {
          final message = provider.subtitleError ??
              (widget.movie.tmdbId == null && widget.movie.imdbId == null
                  ? 'У фильма отсутствуют TMDB и IMDb ID'
                  : 'Реплики пока не найдены. Запустите видео или включите английские субтитры в плеере.');

          return _refreshPlaceholder(ColoredBox(
            color: const Color(0xFF111111),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.subtitles_off_rounded,
                      color: Colors.white54,
                      size: 42,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      message,
                      style: const TextStyle(
                        color: Colors.white70,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    OutlinedButton.icon(
                      onPressed: () {
                        _loadReplicas();
                      },
                      icon: const Icon(Icons.refresh_rounded),
                      label: const Text(
                        'Повторить загрузку',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ));
        }

        return ColoredBox(
          color: const Color(0xFF111111),
          child: Column(
            children: [
              const Divider(
                height: 1,
                color: Colors.white12,
              ),
              Expanded(
                flex: 5,
                child: FollowingReplicaList(
                  key: ValueKey(_generation),
                  padding: const EdgeInsets.only(top: 8, bottom: 12),
                  activeIndex: currentIndex,
                  contentKey: (
                    lines,
                    provider.russianSubs,
                    _captions,
                    _canControl
                  ),
                  itemCount: lines.length,
                  itemBuilder: (context, index) {
                    final line = lines[index];
                    final translation =
                        russianOnly || _captions == SubtitleDisplayMode.english
                            ? null
                            : provider.translationFor(line);

                    final active = index == currentIndex;

                    return Material(
                      color: active
                          ? Theme.of(context)
                              .colorScheme
                              .primary
                              .withValues(alpha: 0.18)
                          : Colors.transparent,
                      child: InkWell(
                        onTap: !_canControl
                            ? null
                            : () {
                                _seekTo(
                                  Duration(milliseconds: line.startMs),
                                );
                              },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 12,
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SizedBox(
                                width: 52,
                                child: Text(
                                  _formatMilliseconds(line.startMs),
                                  style: TextStyle(
                                    color: active
                                        ? Theme.of(context).colorScheme.primary
                                        : Colors.white38,
                                    fontSize: 12,
                                    fontWeight: active
                                        ? FontWeight.w700
                                        : FontWeight.w400,
                                  ),
                                ),
                              ),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (russianOnly)
                                      Text(line.text,
                                          style: const TextStyle(
                                              color: Colors.white,
                                              height: 1.35))
                                    else if (_captions !=
                                            SubtitleDisplayMode.russian ||
                                        translation == null ||
                                        translation.isEmpty)
                                      TappableSubtitleText(
                                        line: line,
                                        onWordTap: _onWordTap,
                                        accentColor: Theme.of(context)
                                            .colorScheme
                                            .primary,
                                        style: TextStyle(
                                          color: active
                                              ? Colors.white
                                              : Colors.white70,
                                          fontWeight: active
                                              ? FontWeight.w700
                                              : FontWeight.w400,
                                          height: 1.35,
                                        ),
                                      ),
                                    if (translation != null &&
                                        translation.isNotEmpty) ...[
                                      const SizedBox(height: 5),
                                      Text(
                                        translation,
                                        style: const TextStyle(
                                          color: Colors.white54,
                                          height: 1.3,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              if (_canControl)
                                Icon(
                                  Icons.play_circle_outline_rounded,
                                  size: 20,
                                  color: active
                                      ? Theme.of(context).colorScheme.primary
                                      : Colors.white24,
                                ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _onWordTap(String word, SubtitleLine line) {
    if (_wordSheetOpen) return;
    _wordSheetOpen = true;
    final generation = _generation;
    final resumePlayback = _canControl && _isPlaying;
    if (resumePlayback) _sendPlayerCommand('togglePlay');
    final vocabulary = context.read<VocabularyProvider>();
    var saving = false;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => WordTapOverlay(
        word: word,
        contextSentence: line.text,
        contextVideoId: _video.id,
        contextTimestampMs: line.startMs,
        onAddToVocabulary: (w, t, p) async {
          if (saving) return;
          saving = true;
          try {
            await vocabulary.addWord(
              word: w,
              translation: t,
              phonetic: p,
              contextSentence: line.text,
              contextVideoId: _video.id,
              contextTimestampMs: line.startMs,
              type: 'word',
            );
            if (ctx.mounted) Navigator.pop(ctx);
            if (!mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('«$w» добавлено'),
                behavior: SnackBarBehavior.floating,
              ),
            );
          } catch (e) {
            saving = false;
            if (!mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('Не удалось добавить «$w»: $e'),
                backgroundColor: Theme.of(context).colorScheme.error,
                behavior: SnackBarBehavior.floating,
              ),
            );
          }
        },
        onSpeak: () => TtsService.speak(word),
      ),
    ).whenComplete(() {
      _wordSheetOpen = false;
      if (mounted &&
          generation == _generation &&
          resumePlayback &&
          !_isPlaying) {
        _sendPlayerCommand('togglePlay');
      }
    });
  }

  String _formatMilliseconds(int milliseconds) {
    return _formatDuration(
      Duration(milliseconds: milliseconds),
    );
  }

  String _formatDuration(Duration duration) {
    final hours = duration.inHours;
    final minutes = duration.inMinutes.remainder(60);
    final seconds = duration.inSeconds.remainder(60);

    if (hours > 0) {
      return '${hours.toString().padLeft(2, '0')}:'
          '${minutes.toString().padLeft(2, '0')}:'
          '${seconds.toString().padLeft(2, '0')}';
    }

    return '${minutes.toString().padLeft(2, '0')}:'
        '${seconds.toString().padLeft(2, '0')}';
  }
}

class _MovieLoadingCover extends StatefulWidget {
  const _MovieLoadingCover(
      {super.key,
      required this.movie,
      required this.episode,
      required this.onStalled});
  final Movie movie;
  final EpisodeSelection episode;
  final VoidCallback onStalled;
  @override
  State<_MovieLoadingCover> createState() => _MovieLoadingCoverState();
}

class _MovieLoadingCoverState extends State<_MovieLoadingCover> {
  late final Timer _timer;
  @override
  void initState() {
    super.initState();
    _timer = Timer(const Duration(seconds: 10), widget.onStalled);
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final movie = widget.movie;
    final image =
        movie.backdropUrl.isEmpty ? movie.posterUrl : movie.backdropUrl;
    return ColoredBox(
        color: Colors.black,
        child: Stack(fit: StackFit.expand, children: [
          if (image.isNotEmpty)
            CachedNetworkImage(
                imageUrl: image,
                fit: BoxFit.cover,
                memCacheWidth: 960,
                errorWidget: (_, __, ___) => const SizedBox.shrink()),
          const DecoratedBox(
              decoration: BoxDecoration(
                  gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0x99000000), Color(0xEE000000)]))),
          Center(
              child: SingleChildScrollView(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const SizedBox.square(
                        dimension: 32,
                        child: CircularProgressIndicator(
                            color: Colors.white, strokeWidth: 2.5)),
                    const SizedBox(height: 14),
                    Text(
                        movie.isSeries
                            ? widget.episode.label
                            : 'Запускаем фильм',
                        style: const TextStyle(
                            color: Colors.white, fontWeight: FontWeight.w600)),
                  ])))
        ]));
  }
}
