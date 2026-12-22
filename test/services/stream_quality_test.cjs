const assert = require('node:assert/strict');
let load;
global.document = {addEventListener: (type, cb) => {if (type === 'load') load = cb;}};
const players = {1:{}, 2:{}};
global.window = {'$com.alexmercerind.media_kit.instances':players};
require('../../web/stream_quality.js');
window.Hls = class {
  levels = [{height:360}, {height:720}, {height:1080}];
  nextLevel = -1;
  attachMedia(video) { this.media = video; }
};
load({target:{tagName:'SCRIPT'}});
const first = new window.Hls(), second = new window.Hls();
first.attachMedia(players[1]);
second.attachMedia(players[2]);
assert.equal(window.cineQualityLevels(1),'360p|720p|1080p');
assert.ok(window.cineQualitySelect(1,'720p'));
assert.equal(first.nextLevel,1);
assert.equal(second.nextLevel,-1);
assert.ok(!window.cineQualitySelect(1,'1440p'));
assert.equal(first.nextLevel,1);
assert.ok(window.cineQualitySelect(1,''));
assert.equal(first.nextLevel,-1);
first.media = null;
assert.equal(window.cineQualityLevels(1),'');
assert.ok(!window.cineQualitySelect(1,'720p'));
