const { readFileSync } = require('node:fs');
const vm = require('node:vm');
const assert = require('node:assert/strict');

const dart = readFileSync('lib/services/movie_media_bridge.dart', 'utf8');
const script = dart.split("const movieMediaBridgeScript = r'''")[1].split("''';")[0];

async function run(host, nested = false) {
  const film = {
    duration: 7200, currentTime: 120, paused: true, ended: false,
    readyState: 4, isConnected: true,
    getBoundingClientRect: () => ({width: 640, height: 360}),
    async play() { this.paused = false; },
    pause() { this.paused = true; },
  };
  const ad = {...film, duration: 15};
  let videos = [ad, film];
  let tick;
  let nextCommand;
  const states = [];
  const results = [];
  const listeners = {};
  const window = {
    location: {origin: `https://${host}`},
    addEventListener(name, fn) { listeners[name] = fn; },
    flutter_inappwebview: {async callHandler(name, data) {
      if (name === 'cinewordsMediaCommandResult') { results.push(data); return; }
      states.push(data);
      const command = nextCommand;
      nextCommand = null;
      return command ? {...command, mediaId: data.mediaId} : null;
    }},
  };
  let topWindow;
  if (nested) {
    const topListeners = {};
    topWindow = {
      flutter_inappwebview: window.flutter_inappwebview,
      addEventListener(name, fn) { topListeners[name] = fn; },
      postMessage(data) {
        return topListeners.message({data, source: window, origin: `https://${host}`});
      },
    };
    topWindow.top = topWindow;
    window.top = topWindow;
    delete window.flutter_inappwebview;
    window.postMessage = data => listeners.message({data, source: topWindow, origin: 'https://cinewords.local'});
    vm.runInNewContext(script, {
      window: topWindow,
      document: {querySelectorAll: () => []},
      getComputedStyle: () => ({}),
      setInterval() { return 1; }, clearInterval() {}, setTimeout, clearTimeout,
    });
  }
  vm.runInNewContext(script, {
    window,
    document: {querySelectorAll: () => videos},
    getComputedStyle: () => ({visibility: 'visible', display: 'block'}),
    setInterval(fn) { tick = fn; return 1; },
    clearInterval() {},
    setTimeout, clearTimeout,
  });
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(states.at(-1).duration, 7200, 'prefers movie over advert');
  async function command(action, parameters = {}) {
    nextCommand = {id: results.length + 1, action, ...parameters};
    await tick();
    return results.at(-1);
  }
  assert.equal((await command('togglePlay')).success, true);
  assert.equal(film.paused, false);
  await tick();
  assert.equal(states.at(-1).paused, false);
  assert.equal((await command('pause')).success, true);
  assert.equal(film.paused, true);
  assert.equal((await command('seek', {time: 125})).success, true);
  assert.equal(film.currentTime, 125);
  await command('seek', {time: -5});
  assert.equal(film.currentTime, 0);
  await command('seek', {time: 99999});
  assert.equal(film.currentTime, 7200);
  film.play = async () => { throw new Error('browser rejected playback'); };
  assert.equal((await command('play')).success, false);
  film.readyState = 0;
  assert.equal((await command('seek', {time: 5})).success, false);
  assert.equal(film.currentTime, 7200);
  videos = [];
  await tick();
  assert.equal(states.at(-1).available, false, 'reports removed video');
}

(async () => {
  for (const host of ['vidspark.to', 'vidsrc.to', 'vidsrc.link', 'vidsrc.sh']) {
    await run(host);
    await run(host, true);
  }
  console.log('PASS: all four origins, nested-frame relay, play/pause, seeking, bounds, rejected commands and removed video');
})().catch(error => { console.error(error); process.exitCode = 1; });
