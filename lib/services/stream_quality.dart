import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:media_kit/media_kit.dart';
import 'hls_control_stub.dart'
    if (dart.library.js_interop) 'hls_control_web.dart' as hls;

/// Bind a menu to the actual playing instance. Switching HLS.js levels keeps
/// its audio groups, playhead and buffer instead of opening a video-only URL.
class StreamQuality {
  final int? handle;
  final Map<String, String> variants;
  const StreamQuality(this.variants, [this.handle]);

  bool select(String? label) {
    try {
      return handle != null && hls.select(handle!, label ?? '');
    } catch (_) {
      return false;
    }
  }

  static Future<StreamQuality> discover(Player player, String url,
      Map<String, String>? headers, bool Function() current) async {
    if (!url.toLowerCase().contains('m3u8')) return const StreamQuality({});
    if (kIsWeb) {
      try {
        final id = await player.handle;
        for (var i = 0; i < 24 && current(); i++) {
          final raw = hls.levels(id);
          if (raw.isNotEmpty) {
            return StreamQuality(
                {for (final label in raw.split('|')) label: url}, id);
          }
          await Future<void>.delayed(const Duration(milliseconds: 250));
        }
      } catch (_) {/* A browser with native HLS can still read the manifest. */}
    }
    if (!current()) return const StreamQuality({});
    try {
      final response = await http
          .get(Uri.parse(url), headers: headers)
          .timeout(const Duration(seconds: 8));
      if (response.statusCode == 200 && current()) {
        final variants = parse(response.body, url);
        if (headers != null && headers.isNotEmpty) {
          variants.removeWhere(
              (_, target) => Uri.parse(target).origin != Uri.parse(url).origin);
        }
        return StreamQuality(variants);
      }
    } catch (_) {}
    return const StreamQuality({});
  }

  static Map<String, String> parse(String text, String url) {
    final levels = <String, String>{};
    final base = Uri.parse(url);
    String? label;
    // A standalone variant referencing an external audio group loses sound.
    if (RegExp(r'#EXT-X-MEDIA:.*TYPE=AUDIO.*URI=').hasMatch(text))
      return levels;
    for (final raw in text.split('\n')) {
      final line = raw.trim();
      if (line.startsWith('#EXT-X-STREAM-INF:')) {
        final height =
            RegExp(r'RESOLUTION=\d+x(\d+)').firstMatch(line)?.group(1);
        final rate = int.tryParse(
            RegExp(r'BANDWIDTH=(\d+)').firstMatch(line)?.group(1) ?? '');
        label = height != null
            ? '${height}p'
            : rate != null
                ? '${(rate / 1000).round()} kbps'
                : null;
      } else if (label != null && line.isNotEmpty && !line.startsWith('#')) {
        final target = base.resolve(line);
        if (target.scheme == 'https' &&
            target.host.isNotEmpty &&
            target.userInfo.isEmpty) {
          levels[label] = target.toString();
        }
        label = null;
      }
    }
    return levels;
  }
}
