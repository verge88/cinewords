import 'dart:async';

/// Routes controls to the actual HTML video in the current embedded player.
class MovieMediaBridge {
  MovieMediaBridge({required this.onState});

  final void Function(Map<String, dynamic> state) onState;
  String? _mediaId;
  double _score = 0;
  DateTime? _lastReport;
  int _nextCommandId = 0;
  _MediaCommand? _command;

  bool get isAvailable => _mediaId != null;

  Map<String, dynamic>? report(dynamic raw) {
    if (raw is! Map) return null;
    final id = raw['mediaId'];
    if (id is! String || id.isEmpty || id.length > 200) return null;
    if (raw['available'] == false) {
      if (id == _mediaId) reset();
      return null;
    }
    final time = raw['currentTime'];
    final duration = raw['duration'];
    final area = raw['area'];
    if (time is! num ||
        !time.isFinite ||
        time < 0 ||
        duration is! num ||
        !duration.isFinite ||
        duration < 0 ||
        area is! num ||
        !area.isFinite ||
        area <= 0 ||
        raw['paused'] is! bool) {
      return null;
    }
    // Prefer a full-length film over short advertising clips in other frames.
    final score = area.toDouble() + (duration >= 60 ? 100000000 : 0);
    if (id != _mediaId) {
      if (_mediaId != null &&
          score <= _score &&
          _lastReport != null &&
          DateTime.now().difference(_lastReport!) <
              const Duration(seconds: 2)) {
        return null;
      }
      reset();
      _mediaId = id;
    }
    _score = score;
    _lastReport = DateTime.now();
    onState(Map<String, dynamic>.from(raw));
    final command = _command;
    if (command == null || command.delivered) return null;
    command.delivered = true;
    return {'id': command.id, 'mediaId': id, ...command.payload};
  }

  Future<bool> send(String action,
      {Map<String, dynamic> parameters = const {}}) {
    if (!isAvailable || _command != null) return Future.value(false);
    final command =
        _MediaCommand(++_nextCommandId, {'action': action, ...parameters});
    _command = command;
    command.timeout =
        Timer(const Duration(seconds: 3), () => _finish(command, false));
    return command.result.future;
  }

  void acknowledge(dynamic raw) {
    final command = _command;
    if (raw is! Map ||
        command == null ||
        !command.delivered ||
        raw['mediaId'] != _mediaId ||
        raw['id'] != command.id) {
      return;
    }
    _finish(command, raw['success'] == true);
  }

  void _finish(_MediaCommand command, bool success) {
    if (_command != command) return;
    command.timeout?.cancel();
    _command = null;
    command.result.complete(success);
  }

  void reset() {
    final command = _command;
    if (command != null) _finish(command, false);
    _mediaId = null;
    _score = 0;
    _lastReport = null;
  }
}

class _MediaCommand {
  _MediaCommand(this.id, this.payload);
  final int id;
  final Map<String, dynamic> payload;
  final result = Completer<bool>();
  Timer? timeout;
  bool delivered = false;
}

/// Installed by the native WebView in each frame, without accessing other frames.
const movieMediaBridgeScript = r'''
(() => {
  if (window.__cinewordsMediaBridgeInstalled) return;
  window.__cinewordsMediaBridgeInstalled = true;
  const frameId = Date.now().toString(36) + '-' + Math.random().toString(36).slice(2);
  const bridgeToken = '__CINEWORDS_BRIDGE_TOKEN__';
  const isTop = !window.top || window.top === window;
  const requests = new Map();
  let nextRequest = 0;
  const ids = new WeakMap();
  let nextId = 0;
  let previousId = null;
  let pending = false;

  // Android's native bridge resolves replies in the main frame. Relay frame
  // requests through that frame instead of depending on a child-frame Promise.
  window.addEventListener('message', async (event) => {
    const data = event.data;
    if (!data || data.bridgeToken !== bridgeToken) return;
    if (isTop && data.type === 'cinewords-media-rpc' && event.source && event.source !== window) {
      if (!['cinewordsMediaState', 'cinewordsMediaCommandResult'].includes(data.handler)) return;
      let result = null;
      let success = false;
      try {
        result = await window.flutter_inappwebview.callHandler(data.handler, data.payload);
        success = true;
      } catch (_) {}
      event.source.postMessage({type: 'cinewords-media-reply', bridgeToken, requestId: data.requestId, success, result},
        event.origin === 'null' ? '*' : event.origin);
    } else if (!isTop && event.source === window.top && data.type === 'cinewords-media-reply') {
      const request = requests.get(data.requestId);
      if (!request) return;
      requests.delete(data.requestId);
      clearTimeout(request.timer);
      if (data.success) request.resolve(data.result); else request.reject(new Error('Bridge not ready'));
    }
  });

  function callNative(handler, payload) {
    if (isTop) return window.flutter_inappwebview.callHandler(handler, payload);
    return new Promise((resolve, reject) => {
      const requestId = frameId + '-' + (++nextRequest);
      const timer = setTimeout(() => {
        requests.delete(requestId);
        reject(new Error('Bridge response timed out'));
      }, 1500);
      requests.set(requestId, {resolve, reject, timer});
      window.top.postMessage({type: 'cinewords-media-rpc', bridgeToken, requestId, handler, payload}, '*');
    });
  }

  function identify(video) {
    if (!ids.has(video)) ids.set(video, frameId + '-' + (++nextId));
    return ids.get(video);
  }

  function selectVideo() {
    let best = null;
    let bestScore = -1;
    for (const video of document.querySelectorAll('video')) {
      const rect = video.getBoundingClientRect();
      const style = getComputedStyle(video);
      const area = rect.width * rect.height;
      if (area <= 0 || style.visibility === 'hidden' || style.display === 'none') continue;
      const score = area + (video.duration >= 60 ? 100000000 : 0);
      if (score > bestScore) { best = video; bestScore = score; }
    }
    return best;
  }

  async function play(video) {
    let timer;
    try {
      await Promise.race([
        video.play(),
        new Promise((_, reject) => {
          timer = setTimeout(() => { video.pause(); reject(new Error('Playback timed out')); }, 2000);
        })
      ]);
    } finally { clearTimeout(timer); }
  }

  async function execute(video, command) {
    if (!video.isConnected || command.mediaId !== identify(video)) return false;
    switch (command.action) {
      case 'play': await play(video); break;
      case 'pause': video.pause(); break;
      case 'togglePlay':
        if (video.paused) await play(video); else video.pause();
        break;
      case 'seek': {
        if (typeof command.time !== 'number' || !Number.isFinite(command.time)) return false;
        let target = Math.max(0, command.time);
        if (Number.isFinite(video.duration) && video.duration > 0) target = Math.min(target, video.duration);
        if (video.readyState === 0) return false;
        video.currentTime = target;
        break;
      }
      case 'getStatus': break;
      default: return false;
    }
    return true;
  }

  async function tick() {
    const bridge = window.flutter_inappwebview;
    if (pending || (isTop && (!bridge || typeof bridge.callHandler !== 'function'))) return;
    const video = selectVideo();
    const mediaId = video ? identify(video) : null;
    pending = true;
    try {
      if (previousId && previousId !== mediaId) {
        await callNative('cinewordsMediaState', {mediaId: previousId, available: false});
      }
      previousId = mediaId;
      if (!video) return;
      const rect = video.getBoundingClientRect();
      const command = await callNative('cinewordsMediaState', {
        mediaId,
        available: true,
        currentTime: Number.isFinite(video.currentTime) ? video.currentTime : 0,
        duration: Number.isFinite(video.duration) ? video.duration : 0,
        paused: video.paused || video.ended,
        ready: video.readyState > 0,
        area: rect.width * rect.height
      });
      if (!command) return;
      let success = false;
      try { success = await execute(video, command); } catch (_) {}
      await callNative('cinewordsMediaCommandResult', {id: command.id, mediaId, success});
    } catch (_) {
      // The frame may navigate or the native bridge may not yet be ready.
    } finally { pending = false; }
  }

  window.addEventListener('flutterInAppWebViewPlatformReady', tick);
  const timer = setInterval(tick, 250);
  window.addEventListener('pagehide', () => {
    clearInterval(timer);
    if (previousId) {
      try { callNative('cinewordsMediaState', {mediaId: previousId, available: false}).catch(() => {}); } catch (_) {}
    }
  }, {once: true});
  tick();
})();
''';
