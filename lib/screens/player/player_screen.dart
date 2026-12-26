import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:provider/provider.dart';
import '../../widgets/player/following_replica_list.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../models/subtitle_line.dart';
import '../../models/video_item.dart';
import '../../providers/player_provider.dart';
import '../../providers/video_provider.dart';
import '../../providers/vocabulary_provider.dart';
import '../../services/movie_stream_service.dart';
import '../../services/stream_quality.dart';
import '../../widgets/player/player_glass.dart';
import '../../services/picture_in_picture_service.dart';
import '../../services/stream_service.dart';
import '../../services/supabase_service.dart';
import '../../services/tts_service.dart';
import '../../widgets/dual_subtitles_widget.dart' show TappableSubtitleText;
import '../../widgets/player/custom_video_controls.dart';
import '../../widgets/player/player_settings_sheet.dart';
import '../../widgets/player/quality_menu.dart';
import '../../widgets/player/player_video_layout.dart';
import '../../widgets/word_tap_overlay.dart';
import '../../widgets/youtube_player_widget.dart';

/// Высота, которую «съедает» плавающая таблетка управления снизу.
/// Контент под плеером получает такой же нижний паддинг, чтобы таблетка
/// ничего не перекрывала.
const double _kPillReserve = 96;

class PlayerScreen extends StatefulWidget {
  final VideoItem video;
  const PlayerScreen({super.key, required this.video});

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  late final Player _player;
  late final VideoController _videoController;
  final StreamService _streamService = StreamService();

  // Провайдер захватываем один раз — обращаться к context из stream-колбэков
  // после dispose небезопасно.
  late final PlayerProvider _pp;

  final List<StreamSubscription<dynamic>> _subs = [];

  final _youtubeKey = GlobalKey<YouTubePlayerWidgetState>();
  bool _embedded = false;
  double? _videoAspectRatio;
  Duration _embedDuration = Duration.zero;
  bool get _canEmbed =>
      widget.video.sourceType == 'youtube' &&
      RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(widget.video.youtubeId) &&
      (kIsWeb ||
          defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.macOS);
  Duration get _position => _embedded ? _pp.position : _player.state.position;
  bool get _playing => _embedded ? _pp.isPlaying : _player.state.playing;

  void _seek(Duration target) {
    _pendingResume = null;
    _pp.updatePosition(target);
    if (_embedded) {
      _youtubeKey.currentState?.seekTo(target.inMilliseconds / 1000);
    } else {
      _player.seek(target);
    }
  }

  void _playOrPause() {
    if (!_embedded) {
      _player.playOrPause();
    } else if (_pp.isPlaying) {
      _youtubeKey.currentState?.pause();
    } else {
      _youtubeKey.currentState?.play();
    }
  }

  void _setPlaying(bool playing) {
    if (!mounted) return;
    if (playing) {
      _watchStopwatch.start();
    } else {
      _watchStopwatch.stop();
    }
    _pp.setPlaying(playing);
    unawaited(
        PictureInPictureService.setAutoEnterEnabled(playing && !_embedded));
  }

  Duration _embedStart = Duration.zero;
  bool _embedAutoplay = true;
  bool _switching = false;
  bool _tracksStarted = false;
  Timer? _errorGrace;
  int _mediaEpoch = 0;
  Duration? _pendingResume;
  bool _pendingPlay = true;
  String? _currentAudioUrl;

  void _startTracks(VideoItem video) {
    if (_tracksStarted) return;
    _tracksStarted = true;
    unawaited(_pp.loadVideo(video,
        cacheOnly: _streamService.limited ||
            (kIsWeb && video.sourceType == 'youtube')));
  }

  void _useEmbed({bool automatic = false, Duration? resume, bool? play}) {
    if (!mounted || _embedded || _changingQuality.value) return;
    _mediaEpoch++;
    _errorGrace?.cancel();
    _errorGrace = null;
    _embedStart = resume ?? _pendingResume ?? _pp.position;
    _embedAutoplay =
        play ?? (_pendingResume != null ? _pendingPlay : _loading || _playing);
    _pendingResume = null;
    setState(() {
      _embedded = true;
      _switching = false;
      _loading = false;
      _error = null;
    });
    unawaited(_player.stop());
    _setPlaying(false);
    _pp.setAvailableQualities(const []);
    _pp.setSelectedQuality(null);
    _startTracks(widget.video);
    _pp.updatePosition(_embedStart);
    if (automatic) _explainFallback();
  }

  void _explainFallback() {
    final message = _streamService.limited
        ? 'YouTube временно ограничил прямое воспроизведение. Попробуйте CineWords позже.'
        : 'Прямой поток недоступен. Видео открыто в плеере YouTube.';
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _openMedia(Media media, String? audioUrl, bool play) async {
    final epoch = _mediaEpoch;
    bool current() => mounted && !_embedded && epoch == _mediaEpoch;
    await _player.open(media, play: play && audioUrl == null);
    if (!current()) return;
    if (audioUrl != null) {
      // mpv can attach an external track only after opening the video.
      if (_player.state.duration == Duration.zero) {
        await _player.stream.duration
            .firstWhere((d) => d > Duration.zero)
            .timeout(const Duration(seconds: 10));
      }
      if (!current()) return;
      await _player.setAudioTrack(AudioTrack.uri(audioUrl));
      if (play && current()) await _player.play();
    }
    if (current() && _player.state.rate != _pp.playbackSpeed) {
      await _player.setRate(_pp.playbackSpeed);
    }
  }

  Future<void> _switchToNative() async {
    if (kIsWeb || !_embedded || _switching) return;
    final epoch = ++_mediaEpoch;
    setState(() => _switching = true);
    Duration? resume;
    bool? play;
    try {
      // Keep the iframe playing until we actually have a native stream.
      final resolution = await _streamService.resolve(widget.video.youtubeId);
      if (!mounted || !_embedded) return;
      resume = _pp.position;
      play = _playing;
      await _youtubeKey.currentState?.pause();
      if (!mounted) return;
      _pendingResume = resume;
      _pendingPlay = play;
      setState(() {
        _embedded = false;
        _loading = true;
      });
      _setPlaying(false);
      _pp.setAvailableQualities(resolution.qualities);
      await _openMedia(
          Media(resolution.url, start: resume), resolution.audioUrl, play);
      if (!mounted || _embedded || epoch != _mediaEpoch) return;
      _currentMediaUrl = resolution.url;
      _currentAudioUrl = resolution.audioUrl;
      _currentMediaHeaders = null;
      _pp.setSelectedQuality(null);
      setState(() => _loading = false);
      if (_pp.englishSubs.isEmpty &&
          !_pp.isLoadingSubs &&
          !_streamService.limited) {
        _tracksStarted = false;
        _startTracks(widget.video);
        _pp.updatePosition(resume);
        _pp.setPlaying(_player.state.playing);
      }
    } catch (error) {
      if (!mounted || epoch != _mediaEpoch) return;
      if (!_embedded) {
        _streamService.invalidate(widget.video.youtubeId);
        _useEmbed(resume: resume, play: play);
      }
      _explainFallback();
    } finally {
      if (mounted && epoch == _mediaEpoch) setState(() => _switching = false);
    }
  }

  bool _loading = true;
  bool _isExtracting = false;
  String? _error;
  bool _showSubList = false;

  /// Смена разрешения. Именно ValueNotifier, а не поле + setState: полноэкранный
  /// роут строится один раз, и через setState родителя он бы не обновился.
  final ValueNotifier<bool> _changingQuality = ValueNotifier<bool>(false);

  int _qualityRequestId = 0;
  StreamQuality? _hlsQuality;
  String? _movieMaster;
  Map<String, String> _movieLevels = {};

  /// Открыт ли собственный полноэкранный роут (защита от двойного push).
  bool _fullscreenRouteOpen = false;

  String? _currentMediaUrl;
  Map<String, String>? _currentMediaHeaders;

  final Stopwatch _watchStopwatch = Stopwatch();

  @override
  void initState() {
    super.initState();
    _pp = context.read<PlayerProvider>();

    // Сбрасываем данные предыдущего видео до первого build.
    // notify: false нужен, чтобы не вызывать notifyListeners во время
    // построения нового маршрута.
    _pp.prepareVideo(widget.video, notify: false);

    _player = Player();
    _videoController = VideoController(_player);

    _subs.add(_player.stream.videoParams.listen(_updateVideoAspectRatio));
    _subs.add(_player.stream.position.listen((pos) {
      if (!mounted || _embedded) return;
      if (_pendingResume != null) {
        // Opening a new stream can briefly report zero before Media.start.
        if (pos == Duration.zero && _pendingResume! > Duration.zero) return;
        _pendingResume = null;
      }
      _pp.updatePosition(pos);
    }));

    _subs.add(_player.stream.playing.listen((playing) {
      if (!_embedded) _setPlaying(playing);
    }));

    _subs.add(_player.stream.error.listen((error) {
      if (_embedded) return;
      debugPrint('[Player] Error: $error');

      // При смене media source backend может временно отправить ошибку
      // старого потока. Не переводим весь экран в состояние ошибки.
      if (mounted && error.isNotEmpty && !_changingQuality.value) {
        if (_canEmbed && !_fullscreenRouteOpen) {
          // A recoverable decoder warning should not replace a working player.
          final position = _player.state.position;
          _errorGrace ??= Timer(const Duration(milliseconds: 850), () {
            _errorGrace = null;
            if (!mounted ||
                _embedded ||
                _fullscreenRouteOpen ||
                _changingQuality.value ||
                _player.state.position != position) {
              return;
            }
            _streamService.invalidate(widget.video.youtubeId);
            _useEmbed(
                automatic: true,
                play: _pendingResume != null ? _pendingPlay : true);
          });
        } else {
          setState(() => _error = 'Playback error: $error');
        }
      }
    }));

    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  void _updateVideoAspectRatio(VideoParams params) {
    final width = params.dw ?? params.w;
    final height = params.dh ?? params.h;
    final ratio = params.aspect ??
        (width != null && height != null && height > 0 ? width / height : null);
    if (!mounted || ratio == null || !ratio.isFinite || ratio <= 0) return;
    if (((_videoAspectRatio ?? 0) - ratio).abs() < 0.001) return;
    setState(() => _videoAspectRatio = ratio);
  }

  @override
  void dispose() {
    unawaited(PictureInPictureService.setAutoEnterEnabled(false));
    _watchStopwatch.stop();
    final durationSec = _watchStopwatch.elapsed.inSeconds;
    final posMs = _position.inMilliseconds;
    if (durationSec > 10) {
      SupabaseService.updateWatchProgress(widget.video.id, posMs, durationSec)
          .catchError((_) {});
    }

    for (final s in _subs) {
      s.cancel();
    }
    _errorGrace?.cancel();
    _changingQuality.dispose();
    _player.dispose();
    _streamService.dispose();
    super.dispose();
  }

  // ──────────────────────────────── loading ────────────────────────────────

  Future<void> _load() async {
    if (!mounted) return;
    final epoch = ++_mediaEpoch;
    _pendingResume = null;
    _errorGrace?.cancel();
    _errorGrace = null;

    setState(() {
      _embedded = false;
      _loading = true;
      _error = null;
      _videoAspectRatio = null;
    });

    String? audioUrl;
    try {
      if (kIsWeb && _canEmbed) {
        _useEmbed();
        return;
      }
      String url;
      Map<String, String>? headers;
      VideoItem effectiveVideo = widget.video;

      if (widget.video.sourceType == 'vidapi') {
        debugPrint('[Player] Resolving stream via MovieStreamService...');

        if (mounted) {
          setState(() => _isExtracting = true);
        }

        final tmdbId = int.tryParse(widget.video.youtubeId);

        if (tmdbId == null) {
          throw Exception('У фильма отсутствует TMDB id');
        }

        final stream = await MovieStreamService.fetchStream(
          tmdbId: tmdbId,
          imdbId: widget.video.imdbId,
        );

        if (!mounted) return;

        setState(() => _isExtracting = false);

        if (stream == null) {
          throw Exception(
            'Не удалось получить поток фильма. '
            'Возможно, он недоступен у Rivestream-провайдеров.',
          );
        }

        url = stream.url;
        headers = stream.headers;

        _movieMaster = stream.url;
        _movieLevels = {
          for (final level in stream.qualities)
            if (level.quality.isNotEmpty &&
                level.quality.toLowerCase() != 'auto')
              level.quality: level.url
        };
        _pp.setAvailableQualities(_movieLevels.keys.toList());

        final enSubtitle = stream.subtitleFor('en');
        final ruSubtitle = stream.subtitleFor('ru');

        effectiveVideo = widget.video.copyWith(
          subtitleUrl: enSubtitle?.url,
          subtitleUrlRu: ruSubtitle?.url,
        );
      } else if (widget.video.sourceType == 'direct' &&
          widget.video.videoUrl != null) {
        url = widget.video.videoUrl!;
        _movieMaster = url;
        _movieLevels = {};
        _pp.setAvailableQualities(const []);
      } else {
        debugPrint('[Player] Getting stream for ${widget.video.youtubeId}...');

        final resolution = await _streamService.resolve(
          widget.video.youtubeId,
        );

        if (!mounted) return;

        _pp.setAvailableQualities(
          resolution.qualities
              .where((quality) => quality != 'Auto')
              .toSet()
              .toList(),
        );

        url = resolution.url;
        audioUrl = resolution.audioUrl;
      }

      // Субтитры загружаются параллельно.
      _startTracks(effectiveVideo);
      await _openMedia(Media(url, httpHeaders: headers), audioUrl, true);

      if (!mounted || _embedded || epoch != _mediaEpoch) return;
      _currentAudioUrl = audioUrl;
      _currentMediaUrl = url;
      _currentMediaHeaders = headers;
      _hlsQuality = null;
      if (widget.video.sourceType == 'direct' ||
          widget.video.sourceType == 'vidapi') {
        bool active() =>
            mounted &&
            epoch == _mediaEpoch &&
            !_embedded &&
            !_changingQuality.value &&
            _currentMediaUrl == url;
        unawaited(StreamQuality.discover(_player, url, headers, active)
            .then((result) {
          if (!active() ||
              result.variants.isEmpty ||
              _pp.selectedQuality != null) return;
          _hlsQuality = result;
          _movieLevels = result.variants;
          _pp.setAvailableQualities(_movieLevels.keys.toList());
        }));
      }

      // null соответствует Auto в PlayerSettingsSheet и в меню кнопки HQ.
      _pp.setSelectedQuality(null);

      setState(() {
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted || epoch != _mediaEpoch) return;
      if (_canEmbed) {
        _streamService.invalidate(widget.video.youtubeId);
        _useEmbed(automatic: true);
        return;
      }
      debugPrint('[Player] Error loading video: $e');

      if (mounted) {
        setState(() {
          _loading = false;
          _isExtracting = false;
          _error = e.toString().replaceAll('Exception: ', '');
        });
      }
    }
  }

  Future<void> _changeQuality(String? newQuality) async {
    if (!mounted || _changingQuality.value) {
      return;
    }

    // null означает Auto.
    final requestedQuality = newQuality == 'Auto' ? null : newQuality;

    if (requestedQuality == _pp.selectedQuality) return;
    if (_hlsQuality?.handle != null) {
      if (_hlsQuality!.select(requestedQuality)) {
        _pp.setSelectedQuality(requestedQuality);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Не удалось изменить качество')));
      }
      return;
    }
    final movie = widget.video.sourceType == 'vidapi' ||
        widget.video.sourceType == 'direct';
    final movieUrl = requestedQuality == null
        ? _movieMaster
        : _movieLevels[requestedQuality];
    if (movie && movieUrl == null) return;

    final previousQuality = _pp.selectedQuality;
    final previousUrl = _currentMediaUrl;
    final previousAudio = _currentAudioUrl;
    final previousHeaders = _currentMediaHeaders;

    final requestId = ++_qualityRequestId;

    _changingQuality.value = true;

    try {
      debugPrint(
        '[Player] Resolving quality: ${requestedQuality ?? "Auto"}',
      );

      // Сначала получаем новый URL.
      //
      // Пока resolve выполняется, старый поток продолжает воспроизводиться.
      // Позицию намеренно сохраняем после resolve, а не до него.
      final resolution = movie
          ? StreamResolution(
              url: movieUrl!,
              qualities: _movieLevels.keys.toList(),
              isHls: movieUrl.contains('.m3u8'))
          : await _streamService.resolve(widget.video.youtubeId,
              quality: requestedQuality);
      final headers = movie ? previousHeaders : null;

      if (!mounted || requestId != _qualityRequestId) {
        return;
      }

      final position = _player.state.position;
      final wasPlaying = _player.state.playing;

      debugPrint(
        '[Player] Changing quality: '
        '${previousQuality ?? "Auto"} -> '
        '${requestedQuality ?? "Auto"}, '
        'position=${position.inMilliseconds}ms, '
        'hls=${resolution.isHls}',
      );

      // Media.start передаёт стартовую позицию непосредственно новому
      // media source. Это надёжнее, чем seek сразу после open.
      await _openMedia(
          Media(resolution.url, httpHeaders: headers, start: position),
          resolution.audioUrl,
          wasPlaying);

      if (!mounted || requestId != _qualityRequestId) {
        return;
      }

      // На некоторых Android-устройствах HLS/muxed backend может
      // проигнорировать start при первой инициализации декодера.
      // Проверяем фактическую позицию и при необходимости повторяем seek.
      await Future<void>.delayed(const Duration(milliseconds: 350));

      if (!mounted || requestId != _qualityRequestId) {
        return;
      }

      final actualPosition = _player.state.position;

      final positionDifference =
          (actualPosition.inMilliseconds - position.inMilliseconds).abs();

      if (position.inMilliseconds > 1000 && positionDifference > 2000) {
        debugPrint(
          '[Player] Position was not restored: '
          'expected=${position.inMilliseconds}, '
          'actual=${actualPosition.inMilliseconds}. Retrying seek...',
        );

        await _player.seek(position);
      }

      if (wasPlaying && !_player.state.playing) {
        await _player.play();
      } else if (!wasPlaying && _player.state.playing) {
        await _player.pause();
      }

      _currentMediaUrl = resolution.url;
      _currentAudioUrl = resolution.audioUrl;
      _currentMediaHeaders = headers;

      // Обновляем выбранное качество только после успешного open.
      _pp.setSelectedQuality(requestedQuality);

      debugPrint(
        '[Player] Quality changed successfully: '
        '${requestedQuality ?? "Auto"}, '
        'position=${_player.state.position.inMilliseconds}ms',
      );
    } catch (e, stackTrace) {
      debugPrint('[Player] Error changing quality: $e');
      debugPrintStack(stackTrace: stackTrace);

      // Если новый URL уже начал открываться, но open завершился ошибкой,
      // пробуем восстановить предыдущий поток.
      if (mounted && previousUrl != null) {
        try {
          final restorePosition = _pp.position;
          final shouldPlay = _pp.isPlaying;

          debugPrint(
            '[Player] Restoring previous stream at '
            '${restorePosition.inMilliseconds}ms',
          );

          await _openMedia(
              Media(previousUrl,
                  httpHeaders: previousHeaders, start: restorePosition),
              previousAudio,
              shouldPlay);

          _currentMediaUrl = previousUrl;
          _currentMediaHeaders = previousHeaders;
        } catch (restoreError) {
          debugPrint(
            '[Player] Could not restore previous stream: $restoreError',
          );
        }
      }

      // Возвращаем прежнее значение выбранного качества.
      _pp.setSelectedQuality(previousQuality);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Не удалось сменить качество: '
              '${e.toString().replaceAll("Exception: ", "")}',
            ),
          ),
        );
      }
    } finally {
      if (mounted && requestId == _qualityRequestId) {
        _changingQuality.value = false;
      }
    }
  }

  // ────────────────────────────── fullscreen ──────────────────────────────

  /// Свой полноэкранный роут вместо `toggleFullscreen` из media_kit_video:
  /// нам нужно, чтобы видео было отдельным слоем под контролами (иначе
  /// `Transform.scale` жеста пинча растягивал бы и интерфейс).
  Future<void> _enterFullscreen() async {
    if (_fullscreenRouteOpen) return;
    _fullscreenRouteOpen = true;

    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    await SystemChrome.setPreferredOrientations([
      if ((_videoAspectRatio ?? 16 / 9) < 1)
        DeviceOrientation.portraitUp
      else ...[
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ],
    ]);

    if (!mounted) {
      _fullscreenRouteOpen = false;
      return;
    }

    await Navigator.of(context).push(
      PageRouteBuilder<void>(
        opaque: true,
        barrierColor: Colors.black,
        transitionDuration: const Duration(milliseconds: 200),
        pageBuilder: (routeContext, _, __) => Scaffold(
          backgroundColor: Colors.black,
          body: PlayerVideoSurface(
            player: _player,
            videoController: _videoController,
            videoAspectRatio: _videoAspectRatio,
            title: widget.video.title,
            isFullscreen: true,
            isChangingQuality: _changingQuality,
            onQualityChanged: _changeQuality,
            onSettingsTap: _showSettingsSheet,
            onWordTap: _onWordTap,
            onPictureInPictureTap: PictureInPictureService.isSupported
                ? _enterPictureInPicture
                : null,
            onToggleFullscreen: () => Navigator.of(routeContext).maybePop(),
            onBackTap: () => Navigator.of(routeContext).maybePop(),
          ),
        ),
      ),
    );

    _fullscreenRouteOpen = false;

    // Зум и режим вписывания держим общими для обоих режимов, но интерфейс
    // после возврата считаем видимым.
    _pp.setControlsVisible(true);

    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    await SystemChrome.setPreferredOrientations(DeviceOrientation.values);
  }

  // ──────────────────────────────── actions ────────────────────────────────

  void _seekToLineStart() {
    final l = _pp.currentEnglishLine;
    if (l != null) _seek(Duration(milliseconds: l.startMs));
  }

  Future<void> _enterPictureInPicture() async {
    final entered = await PictureInPictureService.enter();
    if (!entered && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Режим «Картинка в картинке» недоступен')),
      );
    }
  }

  void _addCurrentPhrase() {
    final en = _pp.currentEnglishLine;
    if (en == null) return;
    final ru = _pp.currentRussianLine;
    _onPhraseAdd(en.text, ru?.text ?? en.translation, en);
  }

  void _seekRelative(int seconds) {
    final target = _position + Duration(seconds: seconds);
    final duration = _embedded ? _embedDuration : _player.state.duration;
    if (target < Duration.zero) {
      _seek(Duration.zero);
    } else if (duration > Duration.zero && target > duration) {
      _seek(duration);
    } else {
      _seek(target);
    }
  }

  void _showSettingsSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => PlayerSettingsSheet(
          player: _embedded ? null : _player,
          onQualityChanged: _embedded ? null : _changeQuality,
          onSpeedChanged: (rate) {
            if (!_embedded) _player.setRate(rate);
          }),
    );
  }

  Future<void> _openInYouTube() async {
    final url =
        Uri.parse('https://www.youtube.com/watch?v=${widget.video.youtubeId}');
    try {
      if (await launchUrl(url, mode: LaunchMode.externalApplication)) return;
    } catch (_) {}
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Не удалось открыть YouTube.')));
    }
  }

  void _showProxyDialog() {
    final controller = TextEditingController();
    StreamService.getProxy().then((current) => controller.text = current ?? '');

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Настройки прокси'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'HTTP-прокси для обхода ограничений YouTube.\n'
              'Формат: host:port (например, 192.168.1.1:8080)',
              style: TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: controller,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(
                labelText: 'Адрес прокси',
                hintText: 'host:port',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.vpn_key_rounded),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await StreamService.setProxy(null);
              await _streamService.recreateClient();
              if (ctx.mounted) Navigator.pop(ctx);
              if (!mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Прокси отключён')),
              );
            },
            child: const Text('Сбросить'),
          ),
          FilledButton(
            onPressed: () async {
              final proxy = controller.text.trim();
              await StreamService.setProxy(proxy.isEmpty ? null : proxy);
              await _streamService.recreateClient();
              if (ctx.mounted) Navigator.pop(ctx);
              if (!mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(proxy.isEmpty
                      ? 'Прокси отключён'
                      : 'Прокси установлен: $proxy'),
                ),
              );
              if (_embedded) {
                _switchToNative();
              } else {
                _load();
              }
            },
            child: const Text('Сохранить и повторить'),
          ),
        ],
      ),
    );
  }

  // ───────────────────────────────── build ─────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final pp = _pp;
    context.select<PlayerProvider, Object>((p) => (
          p.playbackSpeed,
          p.subtitleDisplayMode,
          p.isAutoTranslating,
          p.subtitleError,
          p.englishSubs.length
        ));

    return Scaffold(
      backgroundColor: cs.surface,
      // В неполноэкранном режиме заголовок не дублируем: он есть в блоке
      // информации под плеером. В AppBar остаётся только навигация и действия.
      appBar: AppBar(
        titleSpacing: 0,
        title: const SizedBox.shrink(),
        actions: [
          if (_embedded) const SourceQualityButton(source: 'YouTube'),
          if (_embedded)
            PopupMenuButton<double>(
              icon: const Icon(Icons.speed_rounded),
              tooltip: 'Скорость',
              onSelected: pp.setPlaybackSpeed,
              itemBuilder: (_) => [0.5, 0.75, 1.0, 1.25, 1.5]
                  .map(
                    (s) => PopupMenuItem(
                      value: s,
                      child: Text(
                        '${s}x',
                        style: TextStyle(
                          fontWeight: pp.playbackSpeed == s
                              ? FontWeight.bold
                              : FontWeight.normal,
                        ),
                      ),
                    ),
                  )
                  .toList(),
            ),
          IconButton(
            tooltip: 'Перевод',
            icon: Icon(pp.showTranslation
                ? Icons.translate_rounded
                : Icons.g_translate_outlined),
            onPressed: pp.toggleTranslation,
          ),
          IconButton(
            tooltip: 'Транскрипт',
            icon: Icon(_showSubList
                ? Icons.movie_outlined
                : Icons.format_list_bulleted_rounded),
            onPressed: () => setState(() => _showSubList = !_showSubList),
          ),
          if (_canEmbed)
            PopupMenuButton<String>(
              tooltip: 'Выбрать плеер',
              enabled: !_loading && !_switching && !_changingQuality.value,
              icon: _switching
                  ? const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : Icon(_embedded
                      ? Icons.smart_display_outlined
                      : Icons.video_settings_rounded),
              onSelected: (choice) {
                switch (choice) {
                  case 'native':
                    _switchToNative();
                  case 'youtube':
                    _useEmbed();
                  case 'external':
                    _openInYouTube();
                  case 'proxy':
                    _showProxyDialog();
                }
              },
              itemBuilder: (_) => [
                if (!kIsWeb)
                  CheckedPopupMenuItem(
                      value: 'native',
                      checked: !_embedded,
                      child: const Text('Плеер CineWords')),
                CheckedPopupMenuItem(
                    value: 'youtube',
                    checked: _embedded,
                    child: const Text('Плеер YouTube')),
                const PopupMenuDivider(),
                const PopupMenuItem(
                    value: 'external', child: Text('Открыть в YouTube')),
                if (!kIsWeb)
                  const PopupMenuItem(value: 'proxy', child: Text('Прокси')),
              ],
            )
          else if (!kIsWeb)
            IconButton(
              tooltip: 'Прокси',
              icon: const Icon(Icons.vpn_key_rounded),
              onPressed: _showProxyDialog,
            ),
        ],
      ),
      body: LayoutBuilder(builder: (context, box) {
        final compact = box.maxHeight < 380;
        final videoHeight = playerVideoViewportHeight(
          availableWidth: box.maxWidth,
          availableHeight: box.maxHeight,
          aspectRatio: _videoAspectRatio,
        );
        return Stack(
          children: [
            Column(
              children: [
                SizedBox(
                    width: double.infinity,
                    height: videoHeight,
                    child: _buildPlayer(pp)),
                if (!compact) ...[
                  if (pp.isAutoTranslating) _autoTranslateBanner(cs),
                  if (_embedded &&
                      pp.subtitleError != null &&
                      (kIsWeb || _streamService.limited))
                    Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(pp.subtitleError!,
                            style: Theme.of(context).textTheme.bodySmall))
                  else if (pp.onVideoSubtitlesEnabled)
                    Consumer<PlayerProvider>(builder: (_, state, __) {
                      final panel = _SubtitlePanel(
                        englishLine: state.currentEnglishLine,
                        russianLine: state.currentRussianLine,
                        showEnglish: pp.showEnglishSubtitles,
                        showTranslation: pp.showTranslation,
                        onWordTap: _onWordTap,
                      );
                      if (!_showSubList) return panel;
                      // Keep the transcript viewport stable between cues.
                      return SizedBox(
                        height: ((box.maxHeight - videoHeight) * .32)
                            .clamp(64.0, pp.showTranslation ? 132.0 : 90.0),
                        child: SingleChildScrollView(
                          key: ValueKey((
                            state.currentEnglishLine,
                            state.currentRussianLine
                          )),
                          primary: false,
                          child: panel,
                        ),
                      );
                    }),
                  Expanded(
                      child: _showSubList
                          ? Selector<PlayerProvider, Object>(
                              selector: (_, p) => (
                                    p.currentEnglishIndex,
                                    p.englishSubs,
                                    p.russianSubs,
                                    p.isLoadingSubs,
                                    p.subtitleError,
                                    p.showTranslation
                                  ),
                              builder: (_, __, ___) => _subList(pp))
                          : _info(pp)),
                ],
              ],
            ),
            if (!compact)
              Positioned(
                left: 12,
                right: 12,
                bottom: 16,
                child: Selector<PlayerProvider, (bool, bool)>(
                        selector: (_, p) =>
                            (p.isPlaying, p.currentEnglishLine != null),
                        builder: (_, status, __) => _FloatingControls(
                              video: widget.video,
                              isPlaying: status.$1,
                              hasActiveLine: status.$2,
                              onPlayPause: _playOrPause,
                              onSeekBack: () => _seekRelative(-5),
                              onSeekForward: () => _seekRelative(5),
                              onLineStart: _seekToLineStart,
                              onAddPhrase: _addCurrentPhrase,
                            ))
                    .animate()
                    .scale(delay: 300.ms, curve: Curves.easeOutBack)
                    .fadeIn(),
              ),
          ],
        );
      }),
    );
  }

  Widget _autoTranslateBanner(ColorScheme cs) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 16),
      color: cs.tertiaryContainer,
      child: Row(
        children: [
          SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(
                strokeWidth: 2, color: cs.onTertiaryContainer),
          ),
          const SizedBox(width: 10),
          Text(
            'Переводим субтитры…',
            style: TextStyle(
              color: cs.onTertiaryContainer,
              fontWeight: FontWeight.w500,
              fontSize: 12,
            ),
          ),
        ],
      ),
    ).animate().fadeIn().slideY();
  }

  Widget _buildPlayer(PlayerProvider pp) {
    if (_loading) {
      final msg = _isExtracting
          ? 'Ищем поток через Rivestream Scraper…'
          : 'Загружаем видео…';
      return Container(
        color: Colors.black,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator(color: Colors.white),
              const SizedBox(height: 12),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Text(
                  msg,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white70, fontSize: 13),
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (_embedded) {
      return YouTubePlayerWidget(
        key: _youtubeKey,
        initialPosition: _embedStart,
        autoPlay: _embedAutoplay,
        videoId: widget.video.youtubeId,
        playbackRate: pp.playbackSpeed,
        onPlayingChanged: (playing) {
          if (_embedded) _setPlaying(playing);
        },
        onDurationChanged: (duration) => _embedDuration = duration,
        onPositionChanged: (position) {
          if (_embedded) pp.updatePosition(position);
        },
        onOpenExternal: _openInYouTube,
      );
    }
    if (_error != null) {
      return Container(
        color: Colors.black,
        padding: const EdgeInsets.all(12),
        child: Center(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.error_outline,
                    color: Colors.white70, size: 40),
                const SizedBox(height: 10),
                Text(
                  _error!,
                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                  textAlign: TextAlign.center,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 12),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ElevatedButton.icon(
                      onPressed: _load,
                      icon: const Icon(Icons.refresh, size: 16),
                      label: const Text('Повторить'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _showProxyDialog,
                      icon: const Icon(Icons.vpn_key, size: 16),
                      label: const Text('Прокси'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _openInYouTube,
                      icon: const Icon(Icons.open_in_new, size: 16),
                      label: const Text('YouTube'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    }

    return PlayerVideoSurface(
      player: _player,
      videoController: _videoController,
      videoAspectRatio: _videoAspectRatio,
      title: widget.video.title,
      isFullscreen: false,
      isChangingQuality: _changingQuality,
      onQualityChanged: _changeQuality,
      onSettingsTap: _showSettingsSheet,
      onWordTap: _onWordTap,
      onPictureInPictureTap:
          PictureInPictureService.isSupported ? _enterPictureInPicture : null,
      onToggleFullscreen: _enterFullscreen,
      onBackTap: () => Navigator.of(context).maybePop(),
    );
  }

  Widget _subList(PlayerProvider pp) {
    final cs = Theme.of(context).colorScheme;
    if (pp.isLoadingSubs) {
      return const Center(child: CircularProgressIndicator());
    }
    if (pp.englishSubs.isEmpty) {
      return Center(
        child: Text(
          pp.subtitleError ?? 'Субтитры недоступны',
          style: Theme.of(context).textTheme.titleSmall,
        ),
      );
    }

    final activeIndex = pp.currentEnglishIndex;
    return FollowingReplicaList(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, _kPillReserve),
      activeIndex: activeIndex,
      contentKey: (pp.englishSubs, pp.russianSubs, pp.showTranslation),
      itemCount: pp.englishSubs.length,
      itemBuilder: (ctx, i) {
        final line = pp.englishSubs[i];
        final isActive = i == activeIndex;
        final translation = pp.showTranslation ? pp.translationFor(line) : null;

        return Container(
          margin: const EdgeInsets.only(bottom: 4),
          decoration: BoxDecoration(
            color: isActive ? cs.primaryContainer.withOpacity(0.5) : null,
            borderRadius: BorderRadius.circular(14),
          ),
          child: ListTile(
            dense: true,
            visualDensity: VisualDensity.compact,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            leading: Text(
              _fmt(line.startMs),
              style: Theme.of(ctx)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: cs.primary, fontWeight: FontWeight.w600),
            ),
            title: Text(
              line.text,
              style: Theme.of(ctx).textTheme.bodyMedium?.copyWith(
                  fontWeight: isActive ? FontWeight.w600 : FontWeight.normal),
            ),
            subtitle: pp.showTranslation && translation != null
                ? Text(
                    translation,
                    style: Theme.of(ctx)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: cs.onSurfaceVariant),
                  )
                : null,
            onTap: () {
              _seek(Duration(milliseconds: line.startMs));
            },
          ),
        );
      },
    );
  }

  Widget _info(PlayerProvider pp) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, _kPillReserve),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.video.title,
            style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          if (widget.video.channelName != null) ...[
            const SizedBox(height: 4),
            Text(
              widget.video.channelName!,
              style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
          ],
          const SizedBox(height: 12),
          if (_embedded && !kIsWeb)
            OutlinedButton.icon(
              onPressed: _switching ? null : _switchToNative,
              icon: const Icon(Icons.video_settings_rounded),
              label: Text(
                  _switching ? 'Подключение…' : 'Перейти в плеер CineWords'),
            ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _Chip(
                Icons.signal_cellular_alt_rounded,
                widget.video.difficultyLabel,
                Color(widget.video.difficultyColorValue),
              ),
              _Chip(Icons.timer_outlined, widget.video.formattedDuration,
                  cs.secondary),
              _Chip(Icons.text_fields_rounded,
                  '${pp.englishSubs.length} реплик', cs.tertiary),
            ],
          ),
        ],
      ),
    );
  }

  // ──────────────────────────── vocabulary sheets ──────────────────────────

  void _onWordTap(String word, SubtitleLine line) {
    final wasPlaying = _playing;
    if (_embedded) {
      _youtubeKey.currentState?.pause();
    } else {
      _player.pause();
    }
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => WordTapOverlay(
        word: word,
        contextSentence: line.text,
        contextVideoId: widget.video.id,
        contextTimestampMs: line.startMs,
        onAddToVocabulary: (w, t, p) async {
          try {
            await context.read<VocabularyProvider>().addWord(
                  word: w,
                  translation: t,
                  phonetic: p,
                  contextSentence: line.text,
                  contextVideoId: widget.video.id,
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
      if (mounted && wasPlaying) {
        if (_embedded) {
          _youtubeKey.currentState?.play();
        } else {
          _player.play();
        }
      }
    });
  }

  void _onPhraseAdd(
      String phrase, String? translationFallback, SubtitleLine line) {
    final wasPlaying = _playing;
    if (_embedded) {
      _youtubeKey.currentState?.pause();
    } else {
      _player.pause();
    }
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => WordTapOverlay(
        word: phrase,
        prefilledTranslation: translationFallback,
        contextSentence: line.text,
        contextVideoId: widget.video.id,
        contextTimestampMs: line.startMs,
        onAddToVocabulary: (w, t, p) async {
          try {
            await context.read<VocabularyProvider>().addWord(
                  word: w,
                  translation: t,
                  phonetic: p,
                  contextSentence: line.text,
                  contextVideoId: widget.video.id,
                  contextTimestampMs: line.startMs,
                  type: 'phrase',
                );
            if (ctx.mounted) Navigator.pop(ctx);
            if (!mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Фраза добавлена'),
                behavior: SnackBarBehavior.floating,
              ),
            );
          } catch (e) {
            if (!mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('Не удалось добавить фразу: $e'),
                backgroundColor: Theme.of(context).colorScheme.error,
                behavior: SnackBarBehavior.floating,
              ),
            );
          }
        },
        onSpeak: () => TtsService.speak(phrase),
      ),
    ).whenComplete(() {
      if (mounted && wasPlaying) {
        if (_embedded) {
          _youtubeKey.currentState?.play();
        } else {
          _player.play();
        }
      }
    });
  }

  String _fmt(int ms) {
    final d = Duration(milliseconds: ms);
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return d.inHours > 0 ? '${d.inHours}:$m:$s' : '$m:$s';
  }
}

// ──────────────────── видео + контролы + субтитры одним слоем ────────────────

/// Используется и во врезке 16:9, и в собственном полноэкранном роуте.
///
/// Видео лежит отдельным слоем под контролами: это позволяет применять
/// [Transform.scale] (жест пинча) только к картинке, не искажая интерфейс.
/// Субтитры — средний слой, он поднимается при появлении контролов.
class PlayerVideoSurface extends StatelessWidget {
  const PlayerVideoSurface({
    super.key,
    this.player,
    this.videoController,
    this.embedded,
    this.videoChild,
    this.videoAspectRatio,
    this.controlsEnabled = true,
    this.captionsEnabled,
    this.muted = false,
    this.onMute,
    this.onSpeed,
    this.onSourceTap,
    required this.title,
    required this.isFullscreen,
    this.isChangingQuality,
    this.onQualityChanged,
    required this.onSettingsTap,
    required this.onWordTap,
    required this.onToggleFullscreen,
    required this.onPictureInPictureTap,
    required this.onBackTap,
  }) : assert((player != null &&
                videoController != null &&
                embedded == null &&
                videoChild == null) ||
            (player == null &&
                videoController == null &&
                embedded != null &&
                videoChild != null));

  final Player? player;
  final VideoController? videoController;
  final EmbeddedPlayback? embedded;
  final Widget? videoChild;
  final double? videoAspectRatio;
  final bool controlsEnabled, muted;
  final bool? captionsEnabled;
  final VoidCallback? onMute, onSourceTap;
  final ValueChanged<double>? onSpeed;
  static final _unchanged = ValueNotifier(false);
  final String title;
  final bool isFullscreen;
  final ValueListenable<bool>? isChangingQuality;
  final Future<void> Function(String?)? onQualityChanged;
  final VoidCallback onSettingsTap;
  final void Function(String word, SubtitleLine line) onWordTap;
  final VoidCallback onToggleFullscreen;
  final VoidCallback? onPictureInPictureTap;
  final VoidCallback onBackTap;

  @override
  Widget build(BuildContext context) {
    final pp = context.read<PlayerProvider>();
    context.select<PlayerProvider, Object>((p) => (
          p.videoScale,
          p.videoFit,
          p.playbackSpeed,
          p.englishSubs.isNotEmpty,
          p.availableQualities,
          p.qualityAuto,
          p.selectedQuality,
          p.onVideoSubtitlesEnabled
        ));

    void jumpCue(bool forward) {
      final lines = pp.englishSubs;
      if (lines.isEmpty) return;
      final now = pp.position.inMilliseconds;
      var lo = 0, hi = lines.length;
      while (lo < hi) {
        final mid = (lo + hi) >> 1;
        if (lines[mid].startMs <= now) {
          lo = mid + 1;
        } else {
          hi = mid;
        }
      }
      final target =
          forward ? lo : lo - (pp.currentEnglishIndex == null ? 1 : 2);
      final pos = lines[target.clamp(0, lines.length - 1)].startDuration;
      if (forward && lo == lines.length) return;
      if (embedded != null) {
        embedded!.seek(pos);
      } else {
        player!.seek(pos);
      }
    }

    return ColoredBox(
      color: Colors.black,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final availableHeight = constraints.maxHeight;

          return Stack(
            fit: StackFit.expand,
            children: [
              // 1. Картинка. Масштаб меняется жестом пинча.
              ClipRect(
                child: Transform.scale(
                  scale: pp.videoScale,
                  child: videoChild ??
                      Video(
                        controller: videoController!,
                        controls: NoVideoControls,
                        fit: playerVideoFit(pp.videoFit, videoAspectRatio),
                        fill: Colors.black,
                        // Свои субтитры рисуем сами — встроенный слой отключаем.
                        subtitleViewConfiguration:
                            const SubtitleViewConfiguration(visible: false),
                      ),
                ),
              ),

              // 2. Субтитры: поднимаются вместе с интерфейсом и плавно
              //    опускаются, когда он скрывается.
              if (captionsEnabled ?? controlsEnabled)
                _SubtitleOverlay(
                  onWordTap: onWordTap,
                  availableHeight: availableHeight,
                  availableWidth: constraints.maxWidth,
                ),

              // 3. Контролы. Перерисовываются при смене разрешения.
              if (controlsEnabled)
                Positioned.fill(
                  child: ValueListenableBuilder<bool>(
                    valueListenable: isChangingQuality ?? _unchanged,
                    builder: (context, changing, _) {
                      return CustomVideoControls(
                        key: ObjectKey(player ?? embedded),
                        player: player,
                        embedded: embedded,
                        onMute: onMute,
                        speed: pp.playbackSpeed,
                        onSpeed: onSpeed ??
                            (player == null
                                ? null
                                : (rate) {
                                    pp.setPlaybackSpeed(rate);
                                    player!.setRate(rate);
                                  }),
                        onPrevious: pp.englishSubs.isEmpty
                            ? null
                            : () => jumpCue(false),
                        onNext:
                            pp.englishSubs.isEmpty ? null : () => jumpCue(true),
                        muted: muted,
                        onSourceTap: onSourceTap,
                        title: title,
                        isFullscreen: isFullscreen,
                        onToggleFullscreen: onToggleFullscreen,
                        onSettingsTap: onSettingsTap,
                        onBackTap: onBackTap,
                        onPictureInPictureTap: onPictureInPictureTap,
                        qualities: pp.availableQualities,
                        allowAuto: pp.qualityAuto,
                        selectedQuality: pp.selectedQuality,
                        onQualityChanged: onQualityChanged,
                        isChangingQuality: changing,
                        subtitlesEnabled: pp.onVideoSubtitlesEnabled,
                        onToggleSubtitles: pp.toggleOnVideoSubtitles,
                        videoScale: pp.videoScale,
                        onVideoScaleChanged: pp.setVideoScale,
                        onVideoScaleReset: pp.resetVideoScale,
                        onVisibilityChanged: pp.setControlsVisible,
                      );
                    },
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

// ─────────────────────────── панель реплик (full width) ───────────────────────

/// Панель текущей реплики. Занимает всю ширину плеера, без внутренних кнопок —
/// перемотка к началу реплики и сохранение фразы вынесены в нижнюю таблетку.
class _SubtitlePanel extends StatelessWidget {
  final SubtitleLine? englishLine;
  final SubtitleLine? russianLine;
  final bool showTranslation;
  final bool showEnglish;
  final void Function(String word, SubtitleLine line) onWordTap;

  const _SubtitlePanel({
    required this.englishLine,
    required this.russianLine,
    required this.showTranslation,
    required this.showEnglish,
    required this.onWordTap,
  });

  String? get _translation {
    if (russianLine != null) return russianLine!.text;
    return englishLine?.translation;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final translation = _translation;

    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(minHeight: 64),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        border: Border(
          top: BorderSide(color: cs.outlineVariant.withOpacity(0.35)),
          bottom: BorderSide(color: cs.outlineVariant.withOpacity(0.35)),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showEnglish && englishLine != null)
            TappableSubtitleText(
              line: englishLine!,
              style: tt.bodyLarge!.copyWith(
                fontWeight: FontWeight.w600,
                height: 1.35,
                color: cs.onSurface,
              ),
              onWordTap: onWordTap,
              accentColor: cs.primary,
            )
          else if (showEnglish || translation == null)
            Text(
              '♪  …',
              style: tt.bodyLarge?.copyWith(
                color: cs.onSurfaceVariant.withOpacity(0.4),
                fontStyle: FontStyle.italic,
              ),
            ),
          if (showTranslation && translation != null) ...[
            const SizedBox(height: 6),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: cs.secondaryContainer.withOpacity(0.3),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                translation,
                style: tt.bodyMedium
                    ?.copyWith(color: cs.onSecondaryContainer, height: 1.3),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ─────────────────────── субтитры поверх видео ──────────────────────

/// Пока интерфейс плеера на экране, строка поднимается на
/// [PlayerProvider.controlsSubtitleLift] пикселей и не прячется за
/// прогресс-баром; после автоскрытия контролов — плавно опускается назад.
class _SubtitleOverlay extends StatelessWidget {
  final void Function(String word, SubtitleLine line) onWordTap;

  /// Высота области видео: нужна, чтобы поднятая строка не улетела
  /// за верхнюю границу маленькой врезки 16:9.
  final double availableHeight;
  final double availableWidth;

  const _SubtitleOverlay({
    required this.onWordTap,
    required this.availableHeight,
    required this.availableWidth,
  });

  @override
  Widget build(BuildContext context) {
    return Consumer<PlayerProvider>(
      builder: (context, pp, _) {
        if (!pp.onVideoSubtitlesEnabled) return const SizedBox.shrink();

        final en = pp.currentEnglishLine;
        final ru = pp.currentRussianLine;
        if (en == null && ru == null) return const SizedBox.shrink();

        // Во врезке текст делаем компактнее — там всего ~200 px высоты.
        final isCompact = availableHeight < 280 || availableWidth < 440;
        final scale = pp.subtitleScale * (isCompact ? 0.7 : 1.0);

        final limit = availableHeight.isFinite ? availableHeight * 0.6 : 300.0;
        final inset = MediaQuery.paddingOf(context).bottom;
        // Map the height slider to the space left above the playback bar.
        final fraction =
            ((pp.subtitleBottomPadding - 20) / 280).clamp(0.0, 1.0);
        final inline = availableWidth -
                MediaQuery.paddingOf(context).horizontal -
                (isCompact ? 10 : 20) >=
            632;
        final lift = pp.controlsVisible
            ? (inline ? 62.0 : (isCompact ? 75.0 : 88.0))
            : (isCompact ? 6.0 : 16.0);
        final minimum = (lift + inset).clamp(0.0, limit);
        final bottom = minimum + (limit - minimum) * fraction;

        // A separate Russian track has its own timings, even if its cues
        // only partially intersect the current English line.
        final translation = ru?.text ?? en?.translation;

        return AnimatedPositioned(
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
          left: 16,
          right: 16,
          bottom: bottom,
          child: ConstrainedBox(
              constraints: BoxConstraints(
                  maxHeight: (availableHeight -
                          bottom -
                          (pp.controlsVisible ? (isCompact ? 46 : 68) : 0))
                      .clamp(1.0, double.infinity)),
              child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: SizedBox(
                      width: (availableWidth - 32).clamp(1.0, 800.0),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (pp.showEnglishSubtitles && en != null)
                            _OverlayTextWrapper(
                              child: Padding(
                                padding: EdgeInsets.all(10 * scale),
                                child: TappableSubtitleText(
                                  line: en,
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 20 * scale,
                                    fontWeight: FontWeight.w700,
                                    shadows: const [
                                      Shadow(blurRadius: 4, color: Colors.black)
                                    ],
                                  ),
                                  onWordTap: onWordTap,
                                  accentColor: Colors.white70,
                                ),
                              ),
                            ),
                          if (pp.showTranslation &&
                              translation != null &&
                              translation.isNotEmpty)
                            _OverlayTextWrapper(
                              isRussian: true,
                              child: Padding(
                                padding: EdgeInsets.symmetric(
                                    horizontal: 14 * scale,
                                    vertical: 7 * scale),
                                child: Text(
                                  translation,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 16 * scale,
                                    fontWeight: FontWeight.w500,
                                    shadows: const [
                                      Shadow(blurRadius: 4, color: Colors.black)
                                    ],
                                  ),
                                ),
                              ),
                            ),
                        ],
                      )))),
        );
      },
    );
  }
}

class _OverlayTextWrapper extends StatelessWidget {
  final Widget child;
  final bool isRussian;
  const _OverlayTextWrapper({required this.child, this.isRussian = false});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(isRussian ? 0.4 : 0.6),
        borderRadius: BorderRadius.circular(16),
      ),
      child: child,
    );
  }
}

// ────────────────────────── нижняя таблетка управления ──────────────────────

/// Компактная таблетка: начало реплики · −5s · play/pause · +5s ·
/// сохранить фразу · избранное.
/// Кнопки размера субтитров и их включения перенесены в PlayerSettingsSheet.
class _FloatingControls extends StatelessWidget {
  final VideoItem video;
  final bool isPlaying;
  final bool hasActiveLine;
  final VoidCallback onPlayPause;
  final VoidCallback onSeekBack;
  final VoidCallback onSeekForward;
  final VoidCallback onLineStart;
  final VoidCallback onAddPhrase;

  const _FloatingControls({
    required this.video,
    required this.isPlaying,
    required this.hasActiveLine,
    required this.onPlayPause,
    required this.onSeekBack,
    required this.onSeekForward,
    required this.onLineStart,
    required this.onAddPhrase,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Center(
      child: PlayerGlass(
        radius: 32,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          // Если экран узкий — таблетка скроллится по горизонтали
          // вместо overflow.
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _PillButton(
                  icon: Icons.replay_rounded,
                  tooltip: 'К началу реплики',
                  onPressed: hasActiveLine ? onLineStart : null,
                  color: cs.primary,
                ),
                _PillButton(
                  icon: Icons.replay_5_rounded,
                  tooltip: '−5 сек',
                  onPressed: onSeekBack,
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: IconButton.filled(
                    onPressed: onPlayPause,
                    iconSize: 26,
                    icon: Icon(isPlaying
                        ? Icons.pause_rounded
                        : Icons.play_arrow_rounded),
                    style: IconButton.styleFrom(
                      fixedSize: const Size(48, 48),
                      padding: EdgeInsets.zero,
                    ),
                  ),
                ),
                _PillButton(
                  icon: Icons.forward_5_rounded,
                  tooltip: '+5 сек',
                  onPressed: onSeekForward,
                ),
                _PillButton(
                  icon: Icons.bookmark_add_outlined,
                  tooltip: 'Сохранить фразу',
                  onPressed: hasActiveLine ? onAddPhrase : null,
                  color: cs.tertiary,
                ),
                Consumer<VideoProvider>(
                  builder: (context, vp, _) {
                    final isFav = vp.isFavorite(video.id);
                    return _PillButton(
                      icon: isFav
                          ? Icons.favorite_rounded
                          : Icons.favorite_outline_rounded,
                      tooltip: isFav ? 'Убрать из избранного' : 'В избранное',
                      onPressed: () => vp.toggleFavorite(video),
                      color: isFav ? cs.primary : null,
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PillButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final Color? color;

  const _PillButton({
    required this.icon,
    required this.tooltip,
    this.onPressed,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: onPressed,
      tooltip: tooltip,
      icon: Icon(icon),
      iconSize: 22,
      color: color,
      visualDensity: VisualDensity.compact,
      padding: const EdgeInsets.all(8),
      constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
    );
  }
}

class _Chip extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  const _Chip(this.icon, this.label, this.color);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withOpacity(0.12),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 6),
          Text(
            label,
            style: Theme.of(context)
                .textTheme
                .labelSmall
                ?.copyWith(color: color, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}
