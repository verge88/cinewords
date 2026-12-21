const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const script = fs.readFileSync('web/youtube_player.html','utf8').split('<script>')[1].split('</script>')[0];
let opts, tick, position = 12.5;
const calls = [], commands = [], listeners = {};
const parent = {postMessage(raw, origin) { calls.push([JSON.parse(raw), origin]); }};
const origin = 'https://verge88.github.io';
const context = {
  URLSearchParams, location: {origin,search:'?id=qqQzU-q8S2o&autoplay=1&start=12.5&controls=1'},
  parent, window: {addEventListener(name,fn){listeners[name]=fn}},
  setInterval(fn,ms){assert.ok(ms<=150);tick=fn;return 1},
  clearInterval(){},
  YT: {Player:function(_,options){
    opts=options;
    return {getCurrentTime:()=>position,getDuration:()=>60,getPlayerState:()=>1,
      playVideo:()=>commands.push('play'),pauseVideo:()=>commands.push('pause'),
      seekTo:(t,s)=>commands.push([t,s]),setPlaybackRate:r=>commands.push(r)};
  }}
};
vm.runInNewContext(script,context);
context.onYouTubeIframeAPIReady();
assert.equal(opts.playerVars.origin,origin);
assert.equal(opts.videoId,'qqQzU-q8S2o');
assert.equal(opts.playerVars.autoplay,1);
opts.events.onReady();
assert.deepEqual(calls.at(-1),[{channel:'cinewords-youtube',type:'state',position:12.5,duration:60,state:1},origin]);
tick(); assert.equal(calls.length,1);
position=0; tick(); assert.equal(calls.at(-1)[0].position,0);
function message(action, value, from=origin, source=parent){
  listeners.message({origin:from,source,data:JSON.stringify({channel:'cinewords-youtube',action,value})});
}
message('pause',null,'https://evil.example');
message('pause',null,origin,{});
message('seek',-1); assert.equal(commands.length,0);
message('seek',20); message('pause'); message('play'); message('rate',1.25);
assert.deepEqual(commands,[[20,true],'pause','play',1.25]);
opts.events.onError({data:150}); assert.equal(calls.at(-1)[0].code,150);
message('play'); assert.equal(commands.length,4);
console.log('PASS: browser origin, playback state, seek, pause, rate, error, and untrusted message rejection');
