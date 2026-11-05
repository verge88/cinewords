import 'dart:convert';
import 'dart:collection';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:provider/provider.dart';

import '../../models/movie.dart';
import '../../models/series_episode.dart';
import '../../widgets/series_episode_picker.dart';
import '../../services/movie_embed_source.dart';
import '../../services/movie_media_bridge.dart';
import '../../models/subtitle_line.dart';
import '../../models/video_item.dart';
import '../../providers/player_provider.dart';
import '../../providers/vocabulary_provider.dart';
import '../../services/tts_service.dart';
import '../../widgets/dual_subtitles_widget.dart' show TappableSubtitleText;
import '../../widgets/word_tap_overlay.dart';
import '../../widgets/player/following_replica_list.dart';
import '../../widgets/player/movie_playback_pill.dart';

/// Название класса сохранено для обратной совместимости.
///
/// Видео отображается через iframe. Общий мост WebView управляет видео
/// внутри фреймов; postMessage API источника используется как резерв.
class VidsrcPlayerScreen extends StatefulWidget {
  final Movie movie;

  /// false — только видеоплеер;
  /// true — видеоплеер, управление CineWords и список реплик.
  final bool showReplicas;
  final EpisodeSelection? initialEpisode;

  const VidsrcPlayerScreen({
    super.key,
    required this.movie,
    this.showReplicas = false,
    this.initialEpisode,
  });

  @override
  State<VidsrcPlayerScreen> createState() => _VidsrcPlayerScreenState();
}

class _VidsrcPlayerScreenState extends State<VidsrcPlayerScreen> {
  MovieEmbedSource _source = MovieEmbedSource.vidSrcSh;
  int _generation = 0;

  InAppWebViewController? _controller;
  late final MovieMediaBridge _mediaBridge;
  late final String _bridgeToken;
  bool _videoFullscreen = false;

  bool get _canControl => _mediaBridge.isAvailable || _source.supportsCommands;
  bool get _canSync =>
      _mediaBridge.isAvailable || _source.supportsPlaybackEvents;

  late final PlayerProvider _playerProvider;
  late VideoItem _video;
  late EpisodeSelection _episode;

  Duration _eventPosition = Duration.zero;
  Duration _duration = Duration.zero;

  bool _isPlaying = false;
  bool _playerReady = false;
  bool _hasPlaybackPosition = false;
  bool _wordSheetOpen = false;

  double _progress = 0;
  String? _error;

  Uri? get _embedUri => _source.movieUri(widget.movie, episode: _episode);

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
      _eventPosition = Duration.zero;
      _duration = Duration.zero;
      _isPlaying = false;
      _playerReady = false;
      _hasPlaybackPosition = false;
      _progress = 0;
      _error = null;
    });
    if (widget.showReplicas) _playerProvider.loadVideo(_video);
  }

  void _selectSource(MovieEmbedSource source) {
    if (source == _source) return;
    _mediaBridge.reset();
    _controller = null;
    if (widget.showReplicas) {
      _playerProvider.setPlaying(false);
      _playerProvider.updatePosition(Duration.zero);
    }
    setState(() {
      _source = source;
      _generation++;
      _eventPosition = Duration.zero;
      _duration = Duration.zero;
      _isPlaying = false;
      _playerReady = false;
      _hasPlaybackPosition = false;
      _progress = 0;
      _error = null;
    });
  }

  Widget _buildSourceSelector() {
    return PopupMenuButton<MovieEmbedSource>(
      tooltip:
          '\u0418\u0441\u0442\u043e\u0447\u043d\u0438\u043a: ${_source.label}',
      icon: const Icon(Icons.dns_outlined),
      initialValue: _source,
      onSelected: _selectSource,
      itemBuilder: (_) => MovieEmbedSource.values.map((source) {
        return CheckedPopupMenuItem<MovieEmbedSource>(
          value: source,
          checked: source == _source,
          child: Text(source.label),
        );
      }).toList(),
    );
  }

  Widget _refreshPlaceholder(Widget child) {
    return LayoutBuilder(builder: (context, constraints) {
      return SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: SizedBox(height: constraints.maxHeight, child: child),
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
      _handlePlayerEvent([
        {
          'source': 'vidspark-player',
          'event': 'playerstatus',
          'currentTime': state['currentTime'],
          'duration': state['duration'],
          'paused': state['paused'],
        }
      ]);
    });

    _playerProvider = context.read<PlayerProvider>();
    _episode = widget.initialEpisode ?? const EpisodeSelection();
    _video = widget.movie.toVideoItem(episode: _episode);

    if (widget.showReplicas) {
      _playerProvider.prepareVideo(
        _video,
        notify: false,
      );

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _playerProvider.loadVideo(_video);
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

        if (event.source !== playerFrame.contentWindow) {
          return;
        }

        if (event.origin !== VIDSPARK_ORIGIN) {
          return;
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

        setTimeout(() => {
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
            _hasPlaybackPosition = false;
          });
          if (widget.showReplicas) _playerProvider.loadVideo(_video);
        }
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
      setState(() {});
    }
  }

  Future<bool> _sendPlayerCommand(
    String action, {
    Map<String, dynamic> parameters = const {},
  }) async {
    if (_mediaBridge.isAvailable) {
      final generation = _generation;
      final success = await _mediaBridge.send(action, parameters: parameters);
      if (!success &&
          mounted &&
          generation == _generation &&
          action != 'getStatus') {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(
              'Плеер не выполнил команду. Попробуйте после загрузки видео.'),
        ));
      }
      return success;
    }
    if (!_source.supportsCommands) return false;
    final controller = _controller;

    if (controller == null) {
      return false;
    }

    final command = jsonEncode({
      'action': action,
      ...parameters,
    });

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

    final success = await _sendPlayerCommand(
      'seek',
      parameters: {
        'time': target.inMilliseconds / 1000,
      },
    );
    if (!success || !mounted) return;

    _eventPosition = target;

    if (widget.showReplicas) {
      _playerProvider.updatePosition(target);
    }

    if (mounted) {
      setState(() {});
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

  Future<void> _reloadPlayer() async {
    if (!mounted) return;
    _mediaBridge.reset();
    _controller = null;

    _eventPosition = Duration.zero;
    _duration = Duration.zero;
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
  }

  Future<bool> _handleBack() async {
    if (_videoFullscreen) {
      setState(() => _videoFullscreen = false);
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
    _mediaBridge.reset();
    if (widget.showReplicas) {
      _playerProvider.setPlaying(false);
    }

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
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
                title: Text(
                  widget.movie.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                actions: [
                  if (widget.movie.isSeries)
                    TextButton(
                        onPressed: _chooseEpisode, child: Text(_episode.code)),
                  _buildSourceSelector(),
                ],
              ),
        body: LayoutBuilder(
            builder: (context, constraints) => Stack(
                  children: [
                    RefreshIndicator(
                      onRefresh: _reloadPlayer,
                      notificationPredicate: (notification) =>
                          notification.metrics.axis == Axis.vertical,
                      child: Column(
                        children: [
                          SizedBox(
                            height: _videoFullscreen
                                ? constraints.maxHeight
                                : (constraints.maxWidth * 9 / 16)
                                    .clamp(0.0, constraints.maxHeight),
                            child: _buildWebView(uri),
                          ),
                          if (!_videoFullscreen && widget.showReplicas) ...[
                            Expanded(
                              child: _buildReplicas(),
                            ),
                          ] else if (!_videoFullscreen)
                            Expanded(
                                child: _refreshPlaceholder(
                                    const SizedBox.expand())),
                        ],
                      ),
                    ),
                    Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: _buildCineWordsControls()),
                  ],
                )),
      ),
    );
  }

  Widget _buildWebView(Uri uri) {
    final generation = _generation;
    bool isCurrent() => mounted && generation == _generation;
    return Stack(
      fit: StackFit.expand,
      children: [
        InAppWebView(
          key: ValueKey(_generation),
          initialUserScripts: UnmodifiableListView([
            UserScript(
              source: movieMediaBridgeScript.replaceAll(
                  '__CINEWORDS_BRIDGE_TOKEN__', _bridgeToken),
              injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
              forMainFrameOnly: false,
            ),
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

            controller.addJavaScriptHandler(
              handlerName: 'cinewordsMediaState',
              callback: (arguments) {
                if (!isCurrent() || arguments.isEmpty) return null;
                final wasAvailable = _mediaBridge.isAvailable;
                final command = _mediaBridge.report(arguments.first);
                if (wasAvailable != _mediaBridge.isAvailable) {
                  if (!_mediaBridge.isAvailable) _setPlaybackState(false);
                  setState(() {});
                }
                return command;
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

                setState(() {
                  _playerReady = true;
                  _progress = 1;
                  _error = null;
                });

                _requestPlayerStatus();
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
            if (request.isForMainFrame != true || !isCurrent()) {
              return;
            }

            setState(() {
              _error = error.description;
            });
          },
          onReceivedHttpError: (_, request, response) {
            if (!isCurrent() ||
                response.statusCode != 404 ||
                request.url.host != uri.host ||
                request.url.path != uri.path) {
              return;
            }
            setState(() {
              _error = widget.movie.isSeries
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
            child: Center(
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

  Widget _buildCineWordsControls() {
    return Consumer<PlayerProvider>(
      builder: (context, provider, _) {
        final enabled = _canControl && _playerReady;
        final line = _hasPlaybackPosition ? provider.currentEnglishLine : null;
        return MoviePlaybackPill(
          isPlaying: _isPlaying,
          isFullscreen: _videoFullscreen,
          onPlayPause: enabled ? _togglePlayback : null,
          onSeekBack:
              enabled ? () => _seekRelative(const Duration(seconds: -5)) : null,
          onSeekForward:
              enabled ? () => _seekRelative(const Duration(seconds: 5)) : null,
          onLineStart: enabled && line != null
              ? () => _seekTo(Duration(milliseconds: line.startMs))
              : null,
          onFullscreen: () =>
              setState(() => _videoFullscreen = !_videoFullscreen),
        );
      },
    );
  }

  Widget _buildReplicas() {
    return Consumer<PlayerProvider>(
      builder: (context, provider, _) {
        if (provider.isLoadingSubs) {
          return _refreshPlaceholder(const ColoredBox(
            color: Color(0xFF111111),
            child: Center(child: CircularProgressIndicator()),
          ));
        }

        final english = provider.englishSubs;
        final russian = provider.russianSubs;
        final currentId = provider.currentEnglishLine?.id;

        if (english.isEmpty) {
          final message = provider.subtitleError ??
              (widget.movie.tmdbId == null && widget.movie.imdbId == null
                  ? 'У фильма отсутствуют TMDB и IMDb ID'
                  : 'Реплики не найдены в SubDL');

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
                        _playerProvider.loadVideo(_video);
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
              if (_canSync) _buildCurrentReplica(provider),
              const Divider(
                height: 1,
                color: Colors.white12,
              ),
              Expanded(
                child: FollowingReplicaList(
                  key: ValueKey(_generation),
                  activeIndex:
                      _canSync && _hasPlaybackPosition && currentId != null
                          ? english.indexWhere((line) => line.id == currentId)
                          : null,
                  itemCount: english.length,
                  itemBuilder: (context, index) {
                    final line = english[index];
                    final translation = _findTranslation(
                      line,
                      russian,
                    );

                    final active = _canSync &&
                        _hasPlaybackPosition &&
                        line.id == currentId;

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
                        child: AnimatedContainer(
                          duration: const Duration(
                            milliseconds: 200,
                          ),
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
                                    TappableSubtitleText(
                                      line: line,
                                      onWordTap: _onWordTap,
                                      accentColor:
                                          Theme.of(context).colorScheme.primary,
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

  Widget _buildCurrentReplica(PlayerProvider provider) {
    final english = _hasPlaybackPosition ? provider.currentEnglishLine : null;
    final russian = _hasPlaybackPosition ? provider.currentRussianLine : null;

    final translation = russian?.text ?? english?.translation;

    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(
        minHeight: 78,
      ),
      padding: const EdgeInsets.fromLTRB(
        18,
        12,
        18,
        12,
      ),
      color: const Color(0xFF181818),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (english == null)
            Text(
              english?.text ?? 'Ожидание реплики…',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.w700,
                height: 1.35,
              ),
            ),
          if (english != null)
            TappableSubtitleText(
              line: english,
              onWordTap: _onWordTap,
              accentColor: Theme.of(context).colorScheme.primary,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.w700,
                height: 1.35,
              ),
            ),
          if (translation != null && translation.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              translation,
              style: const TextStyle(
                color: Colors.white60,
                fontSize: 14,
                height: 1.3,
              ),
            ),
          ],
        ],
      ),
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

  String? _findTranslation(
    SubtitleLine english,
    List<SubtitleLine> russian,
  ) {
    // Сначала ищем перевод по исходному порядковому номеру.
    for (final line in russian) {
      if (line.sequenceIndex == english.sequenceIndex) {
        return line.text;
      }
    }

    // Если индексы дорожек не совпадают, ищем пересечение по времени.
    for (final line in russian) {
      final intersects =
          line.startMs <= english.endMs && line.endMs >= english.startMs;

      if (intersects) {
        return line.text;
      }
    }

    return english.translation;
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
