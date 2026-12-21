/// Runs inside each player frame, where subtitle requests retain the browser's
/// normal cookies, origin and CORS behaviour. Nothing is fetched by guessing a
/// provider API or by forwarding credentials to Dart.
const embeddedSubtitleScript = r'''
(() => {
  if (window.__cinewordsSubtitleBridgeInstalled) return;
  window.__cinewordsSubtitleBridgeInstalled = true;
  let pending = false;
  let stopped = false;
  let currentFingerprint = '';
  let contextTicket = null;
  const files = new Map();
  const sent = new Map();
  const hidden = new Map();
  const snapshots = new WeakMap();

  function language(value) {
    const text = String(value || '').trim().toLowerCase();
    if (/^(en|eng)([-_\s(\[]|$)|english|англ/.test(text)) return 'en';
    if (/^(ru|rus)([-_\s(\[]|$)|russian|русск/.test(text)) return 'ru';
    return null;
  }

  function restoreTracks() {
    for (const [track, mode] of hidden) {
      try { if (track.mode === 'hidden') track.mode = mode; } catch (_) {}
    }
    hidden.clear();
  }

  function trackLanguage(track) {
    return language(track.language || track.srclang || track.lang) || language(track.label || track.name);
  }

  function fileTracks(video) {
    const tracks = [];
    try {
      for (const track of video.querySelectorAll('track')) {
        if (track.kind && !['subtitles', 'captions'].includes(track.kind)) continue;
        tracks.push({url: track.src, language: track.srclang, label: track.label});
      }
    } catch (_) {}
    try {
      if (typeof window.jwplayer === 'function') {
        const player = window.jwplayer();
        const playlist = player.getPlaylistItem?.();
        for (const track of [...(playlist?.tracks || []), ...(player.getCaptionsList?.() || [])]) {
          if (track.kind && !['subtitles', 'captions'].includes(track.kind)) continue;
          tracks.push({url: track.file || (typeof track.id === 'string' ? track.id : ''),
            language: track.srclang || track.language || track.lang, label: track.label});
        }
      }
    } catch (_) {}
    return tracks.sort((a, b) => Number(/forced/i.test(a.label || '')) - Number(/forced/i.test(b.label || '')));
  }

  async function subtitleFile(url) {
    try {
      const uri = new URL(url, window.location.href);
      if (!['https:', 'http:', 'blob:', 'data:'].includes(uri.protocol)) return null;
      if (uri.protocol === 'data:' && !uri.href.startsWith('data:text/')) return null;
      const previous = files.get(uri.href);
      if (previous?.text) return previous.text;
      if (previous && (previous.attempts >= 3 || Date.now() - previous.at < 10000)) return null;
      const state = {attempts: (previous?.attempts || 0) + 1, at: Date.now()};
      files.set(uri.href, state);
      const abort = new AbortController();
      const timer = setTimeout(() => abort.abort(), 8000);
      try {
        const response = await fetch(uri.href, {credentials: 'same-origin', signal: abort.signal});
        if (!response.ok || Number(response.headers.get('content-length')) > 2097152) return null;
        const text = await response.text();
        if (text.length > 2097152 || !/(?:(?:\d\d):)?\d\d:\d\d[.,]\d\d\d\s+-->/.test(text)) return null;
        state.text = text;
        return text;
      } finally { clearTimeout(timer); }
    } catch (_) { return null; }
  }

  async function tick() {
    const host = window.__cinewordsSubtitleHost;
    if (pending || stopped || !host) return;
    const video = host.selectVideo();
    if (!video || !Number.isFinite(video.duration) || video.duration < 60) return;
    const mediaId = host.identify(video);
    const fingerprint = window.location.href + '|' + (video.currentSrc || '') + '|' + mediaId;
    if (fingerprint !== currentFingerprint) {
      restoreTracks(); files.clear(); sent.clear();
      currentFingerprint = fingerprint;
    }
    pending = true;
    try {
      const request = await host.callNative('cinewordsSubtitleRequest', {mediaId, fingerprint, duration: video.duration});
      if (!request?.ticket || !Array.isArray(request.languages)) return;
      if (contextTicket !== request.ticket) {
        if (contextTicket !== null) { files.clear(); restoreTracks(); }
        sent.clear();
        contextTicket = request.ticket;
      }
      const stillCurrent = () => !stopped && video.isConnected &&
        fingerprint === window.location.href + '|' + (video.currentSrc || '') + '|' + host.identify(video);
      for (const lang of request.languages.filter(value => ['en', 'ru'].includes(value))) {
        let full = false;
        for (const track of fileTracks(video).filter(track => trackLanguage(track) === lang && track.url)) {
          const key = lang + ':file:' + track.url;
          if (sent.get(key)) { full = true; break; }
          const text = await subtitleFile(track.url);
          if (!stillCurrent()) return;
          if (text && await host.callNative('cinewordsSubtitleData', {
            ticket: request.ticket, mediaId, language: lang, content: text
          })) { sent.set(key, true); full = true; break; }
        }
        if (full) continue;
        for (const track of Array.from(video.textTracks || []).filter(track =>
          ['subtitles', 'captions'].includes(track.kind) && trackLanguage(track) === lang)) {
          try {
            if (track.mode === 'disabled' && !hidden.has(track)) {
              hidden.set(track, track.mode);
              track.mode = 'hidden';
            }
            const list = track.cues;
            if (!list?.length) continue;
            const key = lang + ':cues:' + (track.label || track.language);
            // Static tracks can contain thousands of lines. Avoid serializing
            // the entire movie each second. Recheck edits periodically.
            const prev = snapshots.get(track);
            const first = list[0], last = list[list.length - 1];
            if (sent.has(key) && prev && prev.length === list.length &&
                prev.first === first && prev.last === last &&
                prev.end === last.endTime && prev.text === last.text &&
                Date.now() - prev.at < 10000) break;
            snapshots.set(track, {length: list.length, first, last,
              end: last.endTime, text: last.text, at: Date.now()});
            const cues = Array.from(list).slice(0, 20000).map(cue => ({
              startMs: Math.round(cue.startTime * 1000), endMs: Math.round(cue.endTime * 1000), text: cue.text
            }));
            if (!cues.length || !stillCurrent()) continue;
            const signature = JSON.stringify(cues);
            if (sent.get(key) === signature) break;
            if (signature.length <= 2097152 && await host.callNative('cinewordsSubtitleData', {
              ticket: request.ticket, mediaId, language: lang, cues
            })) { sent.set(key, signature); break; } else { snapshots.delete(track); }
          } catch (_) {}
        }
      }
    } catch (_) {
      // The native bridge may not yet be ready, or a player frame navigated.
    } finally { pending = false; }
  }

  const timer = setInterval(tick, 1000);
  window.addEventListener('flutterInAppWebViewPlatformReady', tick);
  window.addEventListener('pagehide', () => { stopped = true; clearInterval(timer); restoreTracks(); }, {once: true});
  tick();
})();
''';
