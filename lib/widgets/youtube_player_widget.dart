import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'youtube_web_frame_stub.dart'
    if (dart.library.js_interop) 'youtube_web_frame.dart';

// Android applicationId and iOS bundle identifier. The local wrapper supplies
// the app's origin as the Referer for the official YouTube iframe.
const youtubeAppOrigin = 'https://com.example.cinewords';

String youtubePlayerHtml(String id,
    {bool autoPlay = true,
    bool controls = true,
    Duration initialPosition = Duration.zero}) {
  if (!RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(id)) {
    throw ArgumentError.value(id, 'videoId');
  }
  return '''
<!doctype html><html><head>
<meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="referrer" content="strict-origin-when-cross-origin">
<style>html,body,#player{margin:0;width:100%;height:100%;background:black;border:0;overflow:hidden}</style>
</head><body><div id="player"></div>
<script>
var player, ready=false, failure=null, timer;
const resumeSeconds=${initialPosition.inMilliseconds / 1000};
let lastTime,lastState,lastDuration;
function report(){
  if(!window.flutter_inappwebview?.callHandler) return;
  if(failure!==null){
    window.flutter_inappwebview.callHandler('ytError',failure);
    clearInterval(timer);
    return;
  }
  if(!ready) return;
  const time=player.getCurrentTime()||0, duration=player.getDuration()||0, state=player.getPlayerState();
  if(time===lastTime && duration===lastDuration && state===lastState) return;
  lastTime=time; lastDuration=duration; lastState=state;
  window.flutter_inappwebview.callHandler('ytState',time,duration,state);
}
function onYouTubeIframeAPIReady(){
  player=new YT.Player('player',{
    videoId:${jsonEncode(id)},width:'100%',height:'100%',
    playerVars:{origin:'$youtubeAppOrigin',playsinline:1,controls:${controls ? 1 : 0},autoplay:${autoPlay ? 1 : 0},fs:1},
    events:{
      onReady:function(){
        ready=true;
        if(resumeSeconds>0){
          player.seekTo(resumeSeconds,true);
          if(${autoPlay ? 1 : 0}) player.playVideo();
          else player.pauseVideo();
          return;
        }
        report();
      },
      onStateChange:report,
      onError:function(event){failure=event.data;report();}
    }
  });
}
timer=setInterval(report,100);
window.addEventListener('pagehide',()=>clearInterval(timer));
</script><script src="https://www.youtube.com/iframe_api"></script></body></html>
''';
}

class YouTubePlayerWidget extends StatefulWidget {
  final String videoId;
  final bool autoPlay;
  final Duration initialPosition;
  final bool showControls;
  final double playbackRate;
  final ValueChanged<Duration>? onPositionChanged;
  final ValueChanged<bool>? onPlayingChanged;
  final ValueChanged<Duration>? onDurationChanged;
  final VoidCallback onOpenExternal;

  const YouTubePlayerWidget({
    super.key,
    required this.videoId,
    required this.onOpenExternal,
    this.autoPlay = true,
    this.initialPosition = Duration.zero,
    this.showControls = true,
    this.playbackRate = 1.0,
    this.onPositionChanged,
    this.onPlayingChanged,
    this.onDurationChanged,
  });

  @override
  State<YouTubePlayerWidget> createState() => YouTubePlayerWidgetState();
}

class YouTubePlayerWidgetState extends State<YouTubePlayerWidget> {
  InAppWebViewController? _controller;
  final _webKey = GlobalKey<WebYoutubeFrameState>();
  Timer? _timeout;
  String? _error;
  bool _ready = false;
  bool? _playing;

  @override
  void initState() {
    super.initState();
    if (kIsWeb) _startTimeout();
  }

  void _startTimeout() {
    _timeout?.cancel();
    _timeout =
        Timer(const Duration(seconds: 20), () => _fail('YouTube не отвечает'));
  }

  @override
  void didUpdateWidget(covariant YouTubePlayerWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playbackRate != widget.playbackRate && _ready)
      setPlaybackRate(widget.playbackRate);
  }

  Future<void> _command(String code) async {
    if (!_ready) return;
    try {
      await _controller?.evaluateJavascript(
          source: 'if(window.ready){player.$code;}');
    } catch (_) {
      if (mounted) _fail('Плеер недоступен');
    }
  }

  Future<void> seekTo(double seconds) async {
    if (kIsWeb) {
      _webKey.currentState?.command('seek', seconds);
    } else {
      await _command('seekTo($seconds,true)');
    }
  }

  Future<void> play() async {
    if (kIsWeb) {
      _webKey.currentState?.command('play');
    } else {
      await _command('playVideo()');
    }
  }

  Future<void> pause() async {
    if (kIsWeb) {
      _webKey.currentState?.command('pause');
    } else {
      await _command('pauseVideo()');
    }
  }

  Future<void> setPlaybackRate(double rate) async {
    if (kIsWeb) {
      _webKey.currentState?.command('rate', rate);
    } else {
      await _command('setPlaybackRate($rate)');
    }
  }

  void _reportState(num position, num duration, num state) {
    if (!mounted || _error != null) return;
    if (!_ready) {
      _ready = true;
      _timeout?.cancel();
      if (widget.playbackRate != 1) setPlaybackRate(widget.playbackRate);
    }
    widget.onPositionChanged
        ?.call(Duration(milliseconds: (position * 1000).round()));
    widget.onDurationChanged
        ?.call(Duration(milliseconds: (duration * 1000).round()));
    if (_playing != (state == 1)) {
      _playing = state == 1;
      widget.onPlayingChanged?.call(_playing!);
    }
  }

  void _reportWebError(Object? code) {
    _fail(switch (code) {
      101 || 150 => 'Автор запретил просмотр на других сайтах.',
      100 => 'Видео удалено или доступ ограничен.',
      _ => 'Не удалось загрузить видео YouTube (код $code).',
    });
  }

  void _fail(String message) {
    if (!mounted || _error != null) return;
    _timeout?.cancel();
    _controller = null;
    _ready = false;
    _playing = false;
    widget.onPlayingChanged?.call(false);
    setState(() => _error = message);
  }

  void _attach(InAppWebViewController controller) {
    if (!mounted) return;
    _controller = controller;
    _timeout?.cancel();
    _timeout =
        Timer(const Duration(seconds: 20), () => _fail('YouTube не отвечает'));
    controller.addJavaScriptHandler(
        handlerName: 'ytError',
        callback: (args) {
          if (!mounted || controller != _controller) return null;
          final code = args.isEmpty ? null : args.first;
          _fail(switch (code) {
            101 || 150 => 'Автор запретил просмотр на других сайтах.',
            100 => 'Видео удалено или доступ ограничен.',
            _ => 'Не удалось запустить плеер YouTube (код $code).',
          });
          return null;
        });
    controller.addJavaScriptHandler(
        handlerName: 'ytState',
        callback: (args) {
          if (!mounted || controller != _controller || args.length != 3)
            return null;
          final position = args[0], duration = args[1], state = args[2];
          if (position is! num ||
              duration is! num ||
              state is! num ||
              !position.isFinite ||
              !duration.isFinite ||
              position < 0 ||
              duration < 0) return null;
          if (!_ready) {
            _ready = true;
            _timeout?.cancel();
            if (widget.playbackRate != 1) setPlaybackRate(widget.playbackRate);
          }
          widget.onPositionChanged
              ?.call(Duration(milliseconds: (position * 1000).round()));
          widget.onDurationChanged
              ?.call(Duration(milliseconds: (duration * 1000).round()));
          if (_playing != (state == 1)) {
            _playing = state == 1;
            widget.onPlayingChanged?.call(_playing!);
          }
          return null;
        });
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return ColoredBox(
          color: Colors.black,
          child: Center(
              child: SingleChildScrollView(
                  padding: const EdgeInsets.all(12),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(_error!,
                        style: const TextStyle(color: Colors.white),
                        textAlign: TextAlign.center),
                    const SizedBox(height: 8),
                    Wrap(alignment: WrapAlignment.center, children: [
                      TextButton(
                          onPressed: () {
                            if (kIsWeb) _startTimeout();
                            setState(() => _error = null);
                          },
                          style: TextButton.styleFrom(
                              foregroundColor: Colors.white),
                          child: const Text('Повторить')),
                      FilledButton(
                          onPressed: widget.onOpenExternal,
                          child: const Text('Открыть в YouTube')),
                    ])
                  ]))));
    }
    if (kIsWeb) {
      return WebYoutubeFrame(
        key: _webKey,
        videoId: widget.videoId,
        autoPlay: widget.autoPlay,
        initialPosition: widget.initialPosition,
        showControls: widget.showControls,
        onState: _reportState,
        onError: _reportWebError,
      );
    }
    return InAppWebView(
      initialData: InAppWebViewInitialData(
          data: youtubePlayerHtml(widget.videoId,
              initialPosition: widget.initialPosition,
              autoPlay: widget.autoPlay,
              controls: widget.showControls),
          baseUrl: WebUri('$youtubeAppOrigin/'),
          mimeType: 'text/html',
          encoding: 'utf-8'),
      initialSettings: InAppWebViewSettings(
          javaScriptEnabled: true,
          allowsInlineMediaPlayback: true,
          mediaPlaybackRequiresUserGesture: false,
          domStorageEnabled: true,
          iframeAllowFullscreen: true,
          useShouldOverrideUrlLoading: true),
      onWebViewCreated: _attach,
      shouldOverrideUrlLoading: (_, action) async {
        final url = action.request.url;
        if (action.isForMainFrame == true &&
            url?.scheme != 'about' &&
            url?.scheme != 'data' &&
            (url?.scheme != 'https' || url?.host != 'com.example.cinewords')) {
          if (url?.host == 'www.youtube.com' || url?.host == 'm.youtube.com')
            widget.onOpenExternal();
          return NavigationActionPolicy.CANCEL;
        }
        return NavigationActionPolicy.ALLOW;
      },
      onReceivedError: (c, req, error) {
        if (c == _controller && req.isForMainFrame == true)
          _fail('Не удалось подключиться к YouTube.');
      },
    );
  }

  @override
  void dispose() {
    _timeout?.cancel();
    _controller = null;
    super.dispose();
  }
}
