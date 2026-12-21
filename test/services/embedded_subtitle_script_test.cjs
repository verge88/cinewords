const {readFileSync} = require('node:fs');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const dart = readFileSync('lib/services/embedded_subtitle_script.dart', 'utf8');
const script = dart.split("const embeddedSubtitleScript = r'''")[1].split("''';")[0];
const srt = text => `1\n00:00:01,000 --> 00:00:03,000\n${text}\n`;
const flush = () => new Promise(resolve => setImmediate(resolve));

function setup({tracks = [], textTracks = [], jwplayer, duration = 7200, download, languages = ['en', 'ru']} = {}) {
  let tick;
  const listeners = {};
  const data = [];
  const fetches = [];
  const video = {duration, currentSrc: 'https://stream.test/film.m3u8', isConnected: true,
    textTracks, querySelectorAll: () => tracks};
  const native = {ticket: 'context-1', languages};
  const window = {
    location: {href: 'https://player.test/embed/tv/1/2/3'},
    addEventListener: (name, callback) => { listeners[name] = callback; }, jwplayer,
    __cinewordsSubtitleHost: {selectVideo: () => video, identify: () => 'film',
      async callNative(name, payload) {
        if (name === 'cinewordsSubtitleRequest') return native.languages.length ? {...native} : null;
        data.push(payload);
        return payload.ticket === native.ticket;
      }},
  };
  vm.runInNewContext(script, {window, URL, AbortController, setTimeout, clearTimeout,
    setInterval: callback => { tick = callback; return 1; }, clearInterval() {},
    async fetch(url, options) {
      fetches.push({url, options});
      return download ? download(url) : {ok: true, headers: {get: () => null}, text: async () => srt(url)};
    },
  });
  return {data, fetches, native, video, window, listeners, tick: async () => { await flush(); await tick(); await flush(); }};
}

(async () => {
  {
    const state = setup({tracks: [{src: '/en.vtt', srclang: 'en-US', kind: 'subtitles'}], languages: []});
    await flush();
    assert.equal(state.fetches.length, 0, 'no subtitle downloads while SubDL is still authoritative');
    state.native.languages = ['en'];
    await state.tick();
    assert.equal(state.fetches.length, 1);
    assert.equal(state.fetches[0].options.credentials, 'same-origin');
    assert.equal(state.fetches[0].url, 'https://player.test/en.vtt');
    assert.equal(state.data[0].language, 'en');
    await state.tick();
    assert.equal(state.fetches.length, 1, 'completed files are not fetched repeatedly');
  }
  {
    const state = setup({jwplayer: () => ({
      getPlaylistItem: () => ({tracks: [{file: '/ru.srt', label: 'Русский', kind: 'captions'}]}),
      getCaptionsList: () => [{id: '/en.vtt', label: 'English'}, {id: 2, label: 'Off'}],
    })});
    await state.tick();
    assert.deepEqual(state.data.map(d => d.language).sort(), ['en', 'ru']);
    assert.ok(state.data.every(d => typeof d.content === 'string'));
  }
  {
    const english = {kind: 'subtitles', language: 'eng', mode: 'disabled', cues: [
      {startTime: 1, endTime: 3, text: 'Hello'}]};
    const russian = {kind: 'captions', language: 'ru', mode: 'showing', cues: [
      {startTime: 1, endTime: 3, text: 'Привет'}]};
    const state = setup({textTracks: [english, russian]});
    await state.tick();
    assert.equal(english.mode, 'hidden', 'disabled caption loads without displaying it');
    assert.equal(russian.mode, 'showing', 'viewer caption choice is preserved');
    assert.equal(state.data[0].cues[0].startMs, 1000);
    const count = state.data.length;
    await state.tick();
    assert.equal(state.data.length, count, 'identical cues are not resent');
    english.cues.push({startTime: 5, endTime: 8, text: 'More dialogue'});
    await state.tick();
    assert.equal(state.data.at(-1).cues.length, 2, 'streamed cues are updated as they arrive');
    state.listeners.pagehide();
    assert.equal(english.mode, 'disabled', 'temporary hidden tracks are restored on exit');
    assert.equal(russian.mode, 'showing');
  }
  {
    const state = setup({tracks: [{src: '/blocked.vtt', srclang: 'en', kind: 'subtitles'}],
      textTracks: [{kind: 'subtitles', language: 'en', mode: 'showing', cues: [
        {startTime: 2, endTime: 4, text: 'Readable browser cues'}]}],
      download: async () => { throw new Error('CORS blocked'); }});
    await state.tick();
    assert.equal(state.data[0].cues[0].text, 'Readable browser cues');
  }
  {
    const state = setup({duration: 15, tracks: [{src: '/ad.vtt', srclang: 'en'}]});
    await state.tick();
    assert.equal(state.data.length, 0, 'short advertising clips are ignored');
    assert.equal(state.fetches.length, 0);
  }
  {
    let resolveFile;
    const state = setup({tracks: [{src: '/old.vtt', srclang: 'en'}],
      download: () => new Promise(resolve => { resolveFile = resolve; })});
    await flush();
    state.video.currentSrc = 'https://stream.test/next-episode.m3u8';
    resolveFile({ok: true, headers: {get: () => null}, text: async () => srt('Old episode')});
    await flush();
    assert.equal(state.data.length, 0, 'navigation during fetch discards the old episode');
  }
  console.log('PASS: SubDL priority, DOM and JW captions, language matching, hidden-track loading, streamed cues, CORS fallback, deduplication, ads and navigation');
})().catch(error => {console.error(error); process.exitCode = 1;});
