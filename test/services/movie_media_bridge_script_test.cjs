const { readFileSync } = require('node:fs');
const vm = require('node:vm');
const assert = require('node:assert/strict');

const dart = readFileSync('lib/services/movie_media_bridge.dart', 'utf8');
const script = dart.split("const movieMediaBridgeScript = r'''")[1].split("''';")[0];

async function run(host, nested = false, scenario = '') {
  let now = 10000;
  let overlay = true, autoplay = true, starts = 0;
  const styles = new Set();
  const attributes = new Set();
  const root = {
    contains: v => v === film,
    setAttribute: name => attributes.add(name),
    removeAttribute: name => attributes.delete(name),
  };
  const film = {
    controls:true, muted:false, closest:()=>root,
    setAttribute:root.setAttribute,removeAttribute:root.removeAttribute,
    duration: 7200, currentTime: 120, paused: true, ended: false,
    readyState: 4, isConnected: true,
    getBoundingClientRect: () => ({width: 640, height: 360}),
    buffered: {length:1,start:()=>110,end:()=>180},
    async play() {
      starts++;
      if (scenario === 'metadata' && !this.readyState) throw {name: 'AbortError'};
      if (scenario === 'blocked' && !this.muted) throw {name: 'NotAllowedError'};
      if (scenario === 'placeholder' && !posterClicks) throw {name: 'AbortError'};
      if (scenario === 'unavailable') throw {name: 'NotSupportedError'};
      this.paused = false;
    },
    pause() { this.paused = true; },
  };
  const ad = {...film, duration: 15};
  if (scenario) film.currentTime = 0;
  if (scenario === 'metadata') {
    film.readyState = 0;
    film.src = 'blob:movie';
  }
  let videos = nested && scenario !== 'placeholder' ? [] : [ad, film];
  let posterClicks=0;
  const poster={isConnected:true,closest:()=>null,
    getBoundingClientRect:()=>({width:64,height:64}),
    click(){
      posterClicks++;
      if (scenario !== 'late' || posterClicks > 1) videos=[ad,film];
    }};
  let tick;
  let nextCommand;
  const states = [];
  const results = [];
  const listeners = {};
  const window = {
    location: {origin: `https://${host}`,hostname:host},
    addEventListener(name, fn) { listeners[name] = fn; },
    flutter_inappwebview: {async callHandler(name, data) {
      if (name === 'cinewordsStartRequested') return autoplay;
      if (name === 'cinewordsSubtitleRequest') return {ticket: 'captions', languages: ['en']};
      if (name === 'cinewordsSubtitleData') return data.ticket === 'captions';
      if (name === 'cinewordsMediaCommandResult') { results.push(data); return; }
      states.push(data);
      const command = nextCommand;
      nextCommand = null;
      return {overlay,autoplay,command:command ? {...command, mediaId: data.mediaId} : null};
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
    Date: {now: () => now},
    document: {querySelectorAll: selector => selector === 'video' ? videos : [poster],
      querySelector:selector=>selector.includes('#pl_but')?poster:null,
      documentElement:{appendChild(style){style.isConnected=true;styles.add(style)}},
      createElement:()=>({remove(){styles.delete(this)}})},
    getComputedStyle: () => ({visibility: 'visible', display: 'block'}),
    setInterval(fn) { tick = fn; return 1; },
    clearInterval() {},
    setTimeout, clearTimeout,
  });
  await new Promise(resolve => setImmediate(resolve));
  if (scenario) {
    if (scenario === 'placeholder') assert.equal(posterClicks, 0);
    for (let i=0; i<10; i++) {
      now += 1600;
      if (scenario === 'metadata' && i === 6) film.readyState = 3;
      await tick();
    }
    assert.equal(states.at(-1).cleanFrame,true,scenario);
    assert.equal(film.paused,scenario === 'unavailable');
    assert.equal(film.muted,scenario === 'blocked');
    const attempts = {late: 1, unavailable: 4, metadata: 5, blocked: 2, placeholder: 2};
    assert.equal(starts,attempts[scenario]);
    assert.equal(posterClicks,scenario === 'late' ? 2 : scenario === 'placeholder' ? 1 : 0);
    film.pause();
    now += 3000;
    await tick();
    assert.equal(film.paused,true,'do not restart after pause');
    return;
  }
  if(nested){
    assert.equal(posterClicks,1);
    now += 510;
    await tick();
    assert.equal(posterClicks,1);
  }
  const captions = await window.__cinewordsSubtitleHost.callNative('cinewordsSubtitleRequest', {});
  assert.equal(captions.ticket, 'captions', 'subtitle requests relay through nested frames');
  assert.equal(await window.__cinewordsSubtitleHost.callNative('cinewordsSubtitleData', {ticket: 'captions'}), true);
  assert.equal(states.at(-1).duration, 7200, 'prefers movie over advert');
  async function command(action, parameters = {}) {
    nextCommand = {id: results.length + 1, action, ...parameters};
    await tick();
    return results.at(-1);
  }
  assert.equal(starts,1);
  assert.equal(states.at(-1).cleanFrame,false);
  assert.equal(states.at(-1).buffered,180);
  assert.equal(film.paused, false);
  await tick();
  assert.equal(states.at(-1).cleanFrame,true);
  assert.equal(film.controls,false);
  assert.equal(ad.controls,true);
  film.videoWidth = 720;
  film.videoHeight = 1280;
  window.hls = {media:film, levels:[{height:360},{height:720}],
    nextLevel:-1,autoLevelEnabled:true};
  await tick();
  assert.equal(states.at(-1).videoHeight,1280);
  assert.deepEqual([...states.at(-1).qualities],['360p','720p']);
  assert.equal((await command('quality',{value:'720p'})).success,true);
  assert.equal(window.hls.nextLevel,1);
  assert.equal((await command('quality',{value:'4K'})).success,false);
  assert.equal((await command('quality',{value:null})).success,true);
  assert.equal(window.hls.nextLevel,-1);
  window.hls.media=ad;
  assert.equal((await command('quality',{value:'360p'})).success,false);
  let current=0;
  window.jwplayer = () => ({
    getContainer:()=>root, getQualityLevels:()=>[{label:'Auto'},{label:'HD'}],
    getCurrentQuality:()=>current,setCurrentQuality:i=>current=i,
  });
  assert.equal((await command('quality',{value:'HD'})).success,true);
  await tick();
  assert.equal(states.at(-1).quality,'HD');
  delete window.jwplayer;
  delete window.hls;
  root.id = 'main';
  const savedTime = film.currentTime;
  const levels = [360,720,720].map(height=>({height,enabled:true}));
  window.videojs = {getPlayer:id => id === 'main' && ({
    el:()=>root,qualityLevels:()=>levels
  })};
  assert.equal((await command('quality',{value:'720p'})).success,true);
  assert.deepEqual(levels.map(v=>v.enabled),[false,true,true]);
  await tick();
  assert.equal(states.at(-1).quality,'720p');
  await command('quality',{value:null});
  assert.ok(levels.every(v=>v.enabled));
  delete window.videojs;
  root.qualities = [{height:480},{height:1080}];
  root.qualities.autoSelect=()=>{root.qualities.auto=true};
  assert.equal((await command('quality',{value:'1080p'})).success,true);
  assert.equal(root.qualities[1].selected,true);
  await command('quality',{value:null});
  await tick();
  assert.equal(states.at(-1).autoSelected,true);
  root.qualities.readonly=true;
  assert.equal((await command('quality',{value:'480p'})).success,false);
  delete root.qualities;
  const variants = [
    {height:480,language:'en',audioId:1,active:true},
    {height:720,language:'fr',audioId:2},
    {height:1080,language:'en',audioId:1}
  ];
  let auto=true;
  window.shakaPlayer={
    getMediaElement:()=>film, getVariantTracks:()=>variants,
    getConfiguration:()=>({abr:{enabled:auto}}),
    configure:(key,value)=>{assert.equal(key,'abr.enabled');auto=value;},
    selectVariantTrack:target=>variants.forEach(v=>v.active=v===target)
  };
  assert.equal((await command('quality',{value:'720p'})).success,false);
  assert.equal((await command('quality',{value:'1080p'})).success,true);
  await tick();
  assert.equal(states.at(-1).quality,'1080p');
  assert.equal(auto,false);
  await command('quality',{value:null});
  assert.equal(auto,true);
  delete window.shakaPlayer;
  window.jwplayer=()=>({getContainer:()=>root,
    getQualityLevels:()=>[{height:360},{height:720}],
    getCurrentQuality:()=>0,setCurrentQuality:()=>{}});
  await tick();
  assert.equal(states.at(-1).qualityAuto,false);
  assert.equal((await command('quality',{value:null})).success,false);
  delete window.jwplayer;
  assert.equal(film.currentTime,savedTime);
  assert.equal(styles.size,1);
  assert.equal(attributes.has('data-cw-video'),true);
  assert.equal((await command('mute',{muted:true})).success,true);
  assert.equal(film.muted,true);
  assert.equal(states.at(-1).paused, false);
  assert.equal((await command('pause')).success, true);
  await tick();
  assert.equal(starts,1,'never auto-resume a paused movie');
  autoplay=false;
  assert.equal(film.paused, true);
  assert.equal(film.controls,false);
  overlay=false;
  await tick();
  assert.equal(film.controls,true);
  assert.equal(attributes.size,0);
  assert.equal(styles.size,0);
  assert.equal(film.currentTime,120);
  overlay=true;
  assert.equal((await command('seek', {time: 125})).success, true);
  assert.equal(film.currentTime, 125);
  assert.equal((await command('speed', {rate: 0.75})).success, true);
  await tick();
  assert.equal(states.at(-1).speed, 0.75);
  assert.equal((await command('speed', {rate: 12})).success, false);
  assert.equal(film.playbackRate, 0.75);
  await command('seek', {time: -5});
  assert.equal(film.currentTime, 0);
  await command('seek', {time: 99999});
  assert.equal(film.currentTime, 7200);
  film.play = async () => { throw new Error('browser rejected playback'); };
  assert.equal((await command('play')).success, false);
  film.readyState = 0;
  assert.equal((await command('seek', {time: 5})).success, false);
  assert.equal(film.currentTime, 7200);
  film.isConnected = false;
  videos = [];
  await tick();
  assert.equal(states.at(-1).available, false, 'reports removed video');
  assert.equal(styles.size,0);
  assert.equal(film.controls,true);
}

(async () => {
  for (const host of ['vidspark.to', 'vidsrc.to', 'vidsrc.link', 'vidsrc.sh']) {
    await run(host);
    await run(host, true);
  }
  await run('vidsrc.sh', true, 'late');
  await run('cloudnestra.com', true, 'placeholder');
  await run('vidsrc.sh', false, 'blocked');
  await run('vidsrc.sh', false, 'unavailable');
  await run('vidsrc.sh', false, 'metadata');
  console.log('PASS: poster retry, placeholder, muted fallback, bounded attempts, pause, four origins and media controls');
})().catch(error => { console.error(error); process.exitCode = 1; });
