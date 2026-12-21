import 'dart:convert';
import 'package:cinewords/models/video_item.dart';
import 'package:cinewords/providers/player_provider.dart';
import 'package:cinewords/services/stream_service.dart';
import 'package:cinewords/widgets/youtube_player_widget.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const id = 'qqQzU-q8S2o';
  test('native playback pairs video and audio, reuses both for quality changes',
      () async {
    SharedPreferences.setMockInitialValues({});
    var requests = 0;
    final service = StreamService.testing(() => MockClient((request) async {
          if (request.method == 'HEAD')
            return http.Response('', 200, request: request);
          requests++;
          expect(request.method, 'POST');
          return http.Response(
              jsonEncode({
                'playabilityStatus': {'status': 'OK'},
                'videoDetails': {'videoId': id, 'lengthSeconds': '120'},
                'streamingData': {
                  'adaptiveFormats': [
                    for (final height in [360, 720, 1080])
                      {
                        'itag': height == 360
                            ? 134
                            : height == 720
                                ? 136
                                : 137,
                        'url': 'https://example.org/v$height',
                        'mimeType': 'video/mp4; codecs="avc1.4d401f"',
                        'width': height * 16 ~/ 9,
                        'height': height,
                        'fps': 30,
                        'qualityLabel': '${height}p',
                        'bitrate': 1000000,
                        'contentLength': '500000'
                      },
                    {
                      'itag': 140,
                      'url': 'https://example.org/audio',
                      'mimeType': 'audio/mp4; codecs="mp4a.40.2"',
                      'audioSampleRate': '44100',
                      'bitrate': 128000,
                      'contentLength': '64000'
                    }
                  ]
                }
              }),
              200,
              request: request);
        }));
    final stream = await service.resolve(id);
    expect(stream.url, 'https://example.org/v720');
    expect(stream.audioUrl, 'https://example.org/audio');
    final other = await service.resolve(id, quality: '360p');
    expect(other.url, 'https://example.org/v360');
    expect(other.audioUrl, stream.audioUrl);
    expect(requests, 1);
    service.invalidate(id);
    await service.resolve(id);
    expect(requests, 2);
  });
  test('429 stops internal retries, concurrent and subsequent lookups',
      () async {
    SharedPreferences.setMockInitialValues({});
    var requests = 0;
    final service = StreamService.testing(() => MockClient((request) async {
          requests++;
          return http.Response('limited', 429,
              headers: {'retry-after': '1800'});
        }));
    final first = service.resolve(id);
    final second = service.resolve(id);
    await Future.wait([
      for (final task in [first, second])
        expectLater(task, throwsA(isA<YouTubeLimited>()))
    ]);
    expect(service.limited, isTrue);
    await expectLater(
        service.resolve('abcdefghijk'), throwsA(isA<YouTubeLimited>()));
    expect(requests, 1);
  });
  test('iframe uses the actual ID, app origin and official controls', () {
    final html = youtubePlayerHtml(id);
    expect(html, contains('videoId:"$id"'));
    expect(html, contains('https://www.youtube.com/iframe_api'));
    expect(html, contains("origin:'https://com.example.cinewords'"));
    expect(html, contains('controls:1'));
    expect(() => youtubePlayerHtml('</script>'), throwsArgumentError);
  });
  test('limited playback only asks the cache for both tracks', () async {
    final languages = <String>[];
    final player = PlayerProvider(movieSubtitleCache: (_, lang) async {
      languages.add(lang);
      return [];
    });
    addTearDown(player.dispose);
    await player.loadVideo(
        const VideoItem(id: '', youtubeId: id, title: 'Test'),
        cacheOnly: true);
    expect(languages, ['en', 'ru']);
    expect(player.isLoadingSubs, isFalse);
    expect(player.subtitleError, contains('YouTube'));
  });
}
