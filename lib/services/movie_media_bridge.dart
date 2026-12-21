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
  bool ownsMedia(dynamic id) => _mediaId != null && id == _mediaId;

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
    if (command == null) return null;
    if (command.delivered) {
      // Some engines apply the setting asynchronously. Only a fresh report
      // from the same media element can confirm the requested mode.
      if (command.accepted &&
          raw['qualities'] is List &&
          (raw['qualities'] as List).isNotEmpty &&
          raw.containsKey('quality') &&
          raw['quality'] == command.payload['value'] &&
          (raw['quality'] != null || raw['autoSelected'] == true)) {
        _finish(command, true);
      }
      return null;
    }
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
    if (command.payload['action'] == 'quality' && raw['success'] == true) {
      command.accepted = true;
    } else {
      _finish(command, raw['success'] == true);
    }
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
  bool accepted = false;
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
      if (!['cinewordsStartRequested','cinewordsMediaState', 'cinewordsMediaCommandResult', 'cinewordsSubtitleRequest', 'cinewordsSubtitleData'].includes(data.handler)) return;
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
        new Promise((resolve, reject) => {
          timer = setTimeout(() => {
            if (!video.paused) return resolve();
            reject(new Error('Playback timed out'));
          }, 2000);
        })
      ]);
    } finally { clearTimeout(timer); }
  }

  // Only bind an exposed player instance to its own media element.
  function vidstackControl(video) {
    const owner = video.closest('media-player');
    const list = owner?.qualities;
    if (!list || list.readonly || !owner.contains(video) ||
        typeof list.autoSelect !== 'function') return;
    const levels = Array.from(list);
    if (levels.length < 2) return;
    return {levels, auto:-1, index:list.auto ? -1 : levels.findIndex(l => l.selected),
      select(i) {
        if (i === -1) list.autoSelect();
        else levels[i].selected = true;
      }};
  }

  function videojsControl(video) {
    const root = video.closest('.video-js');
    const player = root?.id && window.videojs?.getPlayer?.(root.id);
    if (!player || !player.el()?.contains(video)) return;
    const list = player.qualityLevels?.();
    if (!list || list.length < 2) return;
    const levels = Array.from(list);
    if (!levels.every(l => l.height > 0 && typeof l.enabled === 'boolean')) return;
    const enabled = levels.filter(l => l.enabled);
    const index = enabled.length && enabled.every(l => l.height === enabled[0].height)
      ? levels.indexOf(enabled[0]) : -1;
    return {levels, auto:-1, index,
      select(i) {
        // Enable the target before disabling other renditions. Keep variants
        // with the same resolution available for bitrate adaptation.
        const wanted = level => i === -1 || level.height === levels[i].height;
        for (const level of levels) if (wanted(level)) level.enabled = true;
        for (const level of levels) if (!wanted(level)) level.enabled = false;
      }};
  }

  function shakaControl(video) {
    const player = [video.ui?.getControls?.()?.getPlayer?.(),
      window.shakaPlayer, window.player].find(p => p?.getMediaElement?.() === video);
    if (!player || typeof player.configure !== 'function' ||
        typeof player.selectVariantTrack !== 'function') return;
    const variants = player.getVariantTracks();
    const current = variants.find(v => v.active);
    if (!current) return;
    const levels = variants.filter(v => v.height > 0 &&
      v.language === current.language && v.audioId === current.audioId);
    if (levels.length < 2) return;
    const auto = player.getConfiguration().abr.enabled;
    return {levels, auto:-1, index:auto ? -1 : levels.indexOf(current),
      select(i) {
        if (player.configure('abr.enabled', i === -1) === false) return false;
        try {
          if (i !== -1) player.selectVariantTrack(levels[i], true);
        } catch (error) {
          player.configure('abr.enabled', auto);
          throw error;
        }
      }};
  }

  function hlsControl(video) {
      const hls = [video.hls, window.hls, window.hlsInstance].find(
        h => h && h.media === video && Array.isArray(h.levels) && 'nextLevel' in h);
      if (hls && hls.levels.length > 1) {
        return {levels:hls.levels, auto:-1,
          index:hls.autoLevelEnabled ? -1 : hls.manualLevel ?? hls.currentLevel,
          select:i => { hls.nextLevel = i; }};
      }
  }
  function jwControl(video) {
      if (typeof window.jwplayer === 'function') {
        const player = window.jwplayer(video.closest('.jwplayer')?.id);
        if (!player?.getContainer?.()?.contains(video) ||
            typeof player.setCurrentQuality !== 'function') return null;
        const levels = player.getQualityLevels();
        const auto = levels.findIndex(l => /^(auto|авто)/i.test(l.label));
        if (levels.length > 1) return {levels, auto:auto >= 0 ? auto : undefined, index:player.getCurrentQuality(),
          select:i => player.setCurrentQuality(i)};
      }
  }
  function qualityOptions(video) {
    for (const detect of [vidstackControl, videojsControl, shakaControl, jwControl, hlsControl]) {
      try {
        const control = detect(video);
        if (!control) continue;
        const labels = new Map();
        let selected = null;
        control.levels.slice(0,32).forEach((level,i) => {
          if (!level || i === control.auto) return;
          const label = level.height > 0 ? level.height+'p' : String(level.label || '').trim();
          if (!label || label.length > 24) return;
          if (!labels.has(label)) labels.set(label,i);
          if (i === control.index) selected = label;
        });
        if (labels.size >= (control.auto === undefined ? 2 : 1)) return {control, labels, selected};
      } catch (_) { /* A plugin may not have initialized yet. */ }
    }
    return {};
  }
  async function execute(video, command) {
    if (!video.isConnected || command.mediaId !== identify(video)) return false;
    switch (command.action) {
      case 'quality': {
        const {control, labels} = qualityOptions(video);
        if (!control) return false;
        const index = command.value === null ? control.auto : labels.get(command.value);
        if (index === undefined) return false;
        return control.select(index) !== false;
      }
      case 'play': await play(video); break;
      case 'pause': video.pause(); break;
      case 'mute':
        if (typeof command.muted !== 'boolean') return false;
        video.muted = command.muted;
        return video.muted === command.muted;
      case 'togglePlay':
        if (video.paused) await play(video); else video.pause();
        break;
      case 'speed':
        if (!Number.isFinite(command.rate) || command.rate < 0.25 || command.rate > 2) return false;
        video.playbackRate = command.rate;
        return video.playbackRate === command.rate;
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

  // Keep the original media element, its stream and its text tracks intact.
  // Scope the stylesheet to the active player in this frame only.
  let overlay = null;
  function restoreUI() {
    if (!overlay) return;
    const {video,root,style,controls} = overlay;
    overlay = null;
    style.remove();
    root.removeAttribute('data-cw-player');
    video.removeAttribute('data-cw-video');
    video.controls = controls;
  }
  function setOverlay(video, enabled) {
    if (overlay && (!enabled || overlay.video !== video ||
        !overlay.root.contains(video) || !overlay.style.isConnected)) restoreUI();
    if (!enabled || !video || !video.isConnected) return;
    if (!overlay) {
      const root = video.closest('.jwplayer,.video-js,.plyr,.shaka-video-container,.artplayer-app,.dplayer,.clappr-player,[data-player],[data-vjs-player],#player,.player,.video-player,media-player') || video.parentElement;
      if (!root || !document.documentElement) return;
      const style = document.createElement('style');
      style.textContent = `
        video[data-cw-video] {
          position:fixed!important; inset:0!important; width:100%!important; height:100%!important;
          max-width:none!important; max-height:none!important; object-fit:contain!important;
          background:black!important; z-index:2147483647!important; pointer-events:none!important
        }
        video[data-cw-video]::-webkit-media-controls,
        video[data-cw-video]::-webkit-media-controls-enclosure,
        video[data-cw-video]::-webkit-media-controls-panel {display:none!important}
        video[data-cw-video]::cue {color:transparent!important;background:transparent!important}
        [data-cw-player] :is(.jw-controls,.jw-controls-backdrop,.jw-title,.jw-logo,.jw-captions,
          .vjs-control-bar,.vjs-big-play-button,.vjs-text-track-display,.vjs-poster,
          .plyr__controls,.plyr__control--overlaid,.plyr__captions,.plyr__poster,
          .shaka-controls-container,.shaka-text-container,.art-controls,.art-bottom,.art-mask,.art-subtitle,
          .dplayer-controller,.dplayer-controller-mask,.dplayer-subtitle,.media-control,
          .vds-controls,.vds-captions,media-controls,media-captions,.player-controls,.video-controls,
          .control-bar,.controls,.big-play-button,.play-button,.control-overlay) {
          visibility:hidden!important;opacity:0!important;pointer-events:none!important
        }
      `;
      overlay = {video,root,style,controls:video.controls};
      root.setAttribute('data-cw-player','');
      video.setAttribute('data-cw-video','');
      (document.head || document.documentElement).appendChild(style);
    }
    if (video.controls) video.controls = false;
  }

  // Retry only before the first frame. A user pause must always win.
  const starts = new WeakMap();
  let posterAttempts = 0, nextPosterAt = 0, autoplayRequested = true;
  function hasResource(video) {
    return video && (video.readyState || video.currentSrc || video.src || video.srcObject);
  }
  async function startPoster(video) {
    // A provider can mount the poster before wiring its click listener, or
    // attach a placeholder video before initializing its streaming engine.
    if (isTop || posterAttempts >= 3 || Date.now() < nextPosterAt ||
        !document.querySelector || Date.now() - installedAt > 30000) return;
    const known = /^(?:[a-z0-9-]+\.)*(?:vidsrc\.(?:sh|to|link|stream|xyz)|vidspark\.to|cloudnestra\.com)$/i.test(window.location.hostname);
    const selector =
      'button.vjs-big-play-button,button.plyr__control--overlaid[data-plyr="play"],' +
      '.jwplayer .jw-display-icon-display[role="button"],#player button[aria-label="Play"],' +
      '#player button[data-action="play"],#player .play-button,button#play-button,' +
      '#player .play-btn,.artplayer-app .art-state,.dplayer .dplayer-play-icon,' +
      '.shaka-video-container .shaka-play-button,media-player media-play-button,#pl_but,' +
      '#player #play,#player #play_button,#player #play-btn,#player button[title="Play"]';
    // On a separate stream host only accept the provider's specific poster.
    const buttons = document.querySelectorAll(known ? selector : '#pl_but_outer #pl_but');
    const playButton = Array.from(buttons).find(button => {
      if (button.disabled || button.closest('a,form,[data-ad],.ad,.ads,[aria-disabled="true"]')) return false;
      const box = button.getBoundingClientRect();
      return box.width >= 18 && box.height >= 18;
    });
    if (!playButton) return;
    if (!await callNative('cinewordsStartRequested', {mediaId: video ? identify(video) : null}) ||
        !playButton.isConnected) return;
    const current = selectVideo();
    if (video ? current !== video || !video.paused || video.ended || video.currentTime > 0
              : hasResource(current)) return;
    posterAttempts++;
    nextPosterAt = Date.now() + 2500;
    playButton.click();
  }
  async function autoStart(video) {
    const src = video.currentSrc || video.src;
    if (!src && !video.srcObject && !video.readyState) return;
    if (video.duration > 0 && video.duration < 60) return;
    const resource = src || video.srcObject || video;
    let start = starts.get(video);
    if (start?.resource !== resource) {
      start = {resource, attempts: 0, next: 0, done: false, silent: false};
      starts.set(video, start);
    }
    if (start.done || video.ended) return;
    if (!video.paused) {
      if (video.readyState >= 2) start.done = true;
      return;
    }
    if (Date.now() < start.next) return;
    if (start.attempts >= 4) {
      // Metadata may arrive after all attempts against an empty stream.
      if (start.triedReady || video.readyState < 2) return;
      start.attempts = 0;
    }
    if (start.attempts && !start.silent && !video.currentTime) {
      await startPoster(video);
      if (!video.isConnected || !video.paused || video.ended) return;
    }
    start.attempts++;
    start.triedReady = video.readyState >= 2;
    start.next = Date.now() + 1500;
    const failed = error => {
      if (error?.name === 'NotAllowedError' && !video.muted) {
        start.silent = true;
        start.next = 0;
      }
    };
    try {
      if (start.silent) video.muted = true;
      Promise.resolve(video.play()).then(() => {
        if (video.readyState >= 2) start.done = true;
      }, failed);
    } catch (error) { failed(error); }
  }
  let selected = null, selectedArea = 0, lastScan = 0;
  async function tick() {
    const bridge = window.flutter_inappwebview;
    if (pending || (isTop && (!bridge || typeof bridge.callHandler !== 'function'))) return;
    const now = Date.now();
    // Sample the clock without re-scanning the DOM on every tick.
    if ((selected && !selected.isConnected) || now - lastScan >= 500 || !lastScan) {
      selected = selectVideo();
      if (!hasResource(selected) && !previousId && !isTop) {
        pending = true;
        try {
          await startPoster();
        } catch (_) {} finally { pending = false; }
      }
      lastScan = now;
      if (selected) {
        const rect = selected.getBoundingClientRect();
        selectedArea = rect.width * rect.height;
      }
    }
    const video = hasResource(selected) ? selected : null;
    const mediaId = video ? identify(video) : null;
    pending = true;
    try {
      if (previousId && previousId !== mediaId) {
        restoreUI();
        await callNative('cinewordsMediaState', {mediaId: previousId, available: false});
      }
      previousId = mediaId;
      if (!video) return;
      const start = starts.get(video);
      const exhausted = start?.attempts >= 4 && start.triedReady && now >= start.next;
      const options = qualityOptions(video);
      const reply = await callNative('cinewordsMediaState', {
        qualities: options.labels ? [...options.labels.keys()] : [],
        qualityAuto: options.control?.auto !== undefined,
        autoSelected: options.control?.auto !== undefined && options.control.index === options.control.auto,
        quality: options.selected ?? null,
        videoWidth: video.videoWidth,
        videoHeight: video.videoHeight,
        mediaId,
        available: true,
        currentTime: Number.isFinite(video.currentTime) ? video.currentTime : 0,
        duration: Number.isFinite(video.duration) ? video.duration : 0,
        paused: video.paused || video.ended,
        muted: video.muted,
        cleanFrame: overlay?.video === video && overlay.style.isConnected && !video.controls &&
          video.readyState >= 2 && !(video.duration > 0 && video.duration < 60) &&
          (!video.paused || !autoplayRequested || start?.done || exhausted),
        buffered: bufferedUntil(video),
        buffering: !video.paused && video.readyState < 3,
        speed: video.playbackRate,
        ready: video.readyState > 0,
        area: selectedArea
      });
      try { setOverlay(video, reply?.overlay === true); } catch (_) { restoreUI(); }
      const command = reply?.command;
      autoplayRequested = reply?.autoplay === true;
      if (autoplayRequested && !command && video.isConnected) await autoStart(video);
      if (!command) return;
      let success = false;
      try { success = await execute(video, command); } catch (_) {}
      await callNative('cinewordsMediaCommandResult', {id: command.id, mediaId, success});
    } catch (_) {
      // The frame may navigate or the native bridge may not yet be ready.
    } finally { pending = false; }
  }

  function bufferedUntil(video) {
    const ranges = video.buffered;
    for (let i = 0; i < (ranges?.length || 0); i++) {
      if (ranges.start(i) <= video.currentTime && ranges.end(i) >= video.currentTime)
        return ranges.end(i);
    }
    return 0;
  }

  window.__cinewordsSubtitleHost = {callNative, selectVideo, identify};
  const installedAt = Date.now();
  window.addEventListener('flutterInAppWebViewPlatformReady', tick);
  const timer = setInterval(tick, 100);
  window.addEventListener('pagehide', () => {
    restoreUI();
    clearInterval(timer);
    if (previousId) {
      try { callNative('cinewordsMediaState', {mediaId: previousId, available: false}).catch(() => {}); } catch (_) {}
    }
  }, {once: true});
  tick();
})();
''';
