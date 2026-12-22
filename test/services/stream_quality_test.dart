import 'package:cinewords/services/stream_quality.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const url = 'https://cdn.example/hls/master.m3u8?token=abc';
  test('HLS variants keep relative URLs and signed queries', () {
    expect(StreamQuality.parse('''#EXTM3U
#EXT-X-STREAM-INF:BANDWIDTH=2000000,RESOLUTION=1280x720
../720/index.m3u8?signature=123
#EXT-X-STREAM-INF:RESOLUTION=1920x1080
/high.m3u8
''', url), {
      '720p': 'https://cdn.example/720/index.m3u8?signature=123',
      '1080p': 'https://cdn.example/high.m3u8'
    });
  });
  test('do not offer video-only or non-variant playlists', () {
    expect(StreamQuality.parse('''#EXTM3U
#EXT-X-MEDIA:TYPE=AUDIO,URI="sound.m3u8"
#EXT-X-STREAM-INF:RESOLUTION=1920x1080
high.m3u8''', url), isEmpty);
    expect(StreamQuality.parse('#EXTM3U', url), isEmpty);
  });
}
