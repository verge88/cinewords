const assert = require('node:assert/strict');
const vm = require('node:vm');
const fs = require('node:fs');
const source = fs.readFileSync('lib/widgets/youtube_player_widget.dart','utf8');
const scriptFor = (start, play) => source.split('<script>')[1].split('</script>')[0]
  .replace('${jsonEncode(id)}', '"qqQzU-q8S2o"')
  .replace('$youtubeAppOrigin', 'https://com.example.cinewords')
  .replace('${initialPosition.inMilliseconds / 1000}', String(start))
  .replace('${controls ? 1 : 0}', '1')
  .replaceAll('${autoPlay ? 1 : 0}', play ? '1' : '0');
let config, tick, stopped = false, position = 12.5;
const calls = [];
const context = {
  window: {addEventListener(){}, flutter_inappwebview:{callHandler(...args){calls.push(args)}}},
  setInterval(fn,ms){assert.ok(ms <= 100);tick=fn;return 1},clearInterval(){stopped=true},
  YT:{Player:function(id,options){
    config=options;
    return {getDuration:()=>60,getPlayerState:()=>1,getCurrentTime:()=>position};
  }}
};
vm.runInNewContext(scriptFor(0,true),context);
context.onYouTubeIframeAPIReady();
assert.equal(config.videoId,'qqQzU-q8S2o');
assert.equal(config.playerVars.controls,1);
config.events.onReady();
assert.deepEqual(calls.at(-1),['ytState',12.5,60,1]);
tick();
assert.equal(calls.length, 1, 'unchanged time does not wake the UI');
position=0;
tick();
assert.deepEqual(calls.at(-1),['ytState',0,60,1]);
config.events.onError({data:150});
assert.deepEqual(calls.at(-1),['ytError',150]);
assert.equal(stopped,true);
for (const play of [false,true]) {
  const actions = [];
  const handoff = {...context, YT:{Player:function(id,options){
    config=options;
    return {
      seekTo: (time,allowSeek) => actions.push([time,allowSeek]),
      playVideo: () => actions.push('play'),
      pauseVideo: () => actions.push('pause'),
    };
  }}};
  vm.runInNewContext(scriptFor(42.375,play),handoff);
  handoff.onYouTubeIframeAPIReady();
  config.events.onReady();
  assert.equal(config.playerVars.autoplay,Number(play));
  assert.deepEqual(actions,[[42.375,true],play?'play':'pause']);
}
console.log('PASS: player ready, position, seek to zero, embed denial, paused and playing handoff');
