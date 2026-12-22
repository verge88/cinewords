// media_kit creates an Hls instance per open, but does not expose it in Dart.
// Associate only the current instance with its own local video element.
(() => {
  const sources = new WeakMap();
  const installed = new WeakSet();
  function install() {
    const proto = window.Hls?.prototype;
    if (!proto || installed.has(proto) || typeof proto.attachMedia !== 'function') return;
    const attach = proto.attachMedia;
    proto.attachMedia = function(video) {
      const result = attach.apply(this, arguments);
      if (video) sources.set(video, this);
      return result;
    };
    installed.add(proto);
  }
  document.addEventListener('load', event => {
    if (event.target.tagName === 'SCRIPT') install();
  }, true);
  install();

  function active(id) {
    const element = window['$com.alexmercerind.media_kit.instances']?.[id];
    const hls = sources.get(element);
    return hls && hls.media === element ? hls : null;
  }
  function options(hls) {
    const map = new Map();
    for (const [index, level] of hls.levels.entries()) {
      const label = level.height > 0 ? level.height + 'p' :
        level.bitrate > 0 ? Math.round(level.bitrate / 1000) + ' kbps' : '';
      if (label) map.set(label, index);
    }
    return map;
  }
  window.cineQualityLevels = id => {
    const hls = active(id);
    return hls ? [...options(hls).keys()].join('|') : '';
  };
  window.cineQualitySelect = (id, label) => {
    const hls = active(id);
    if (!hls) return false;
    const index = label === '' ? -1 : options(hls).get(label);
    if (index === undefined) return false;
    hls.nextLevel = index;
    return true;
  };
})();
