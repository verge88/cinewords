import 'dart:convert';
import 'dart:math';

import 'package:cinewords/services/provider_proxy_service.dart';
import 'package:cinewords/services/youtube_data_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('random video feed uses the regional chart instead of a fixed query',
      () async {
    final requests = <http.Request>[];

    await http.runWithClient(() async {
      final proxy = ProviderProxyService(
        endpoint: 'https://proxy.example/functions/v1/provider-proxy',
        anonKey: 'public-test-key',
        accessToken: () => 'test-session-token',
      );
      final service = YouTubeDataService(proxy: proxy);
      try {
        final videos = await service.getRandomVideos(
          maxResults: 100,
          random: Random(1),
        );

        expect(videos.map((video) => video.youtubeId).toSet(),
            {'video1', 'video2', 'video3'});
      } finally {
        service.dispose();
        proxy.dispose();
      }
    },
        () => MockClient((request) async {
              requests.add(request);
              expect(request.headers['authorization'],
                  'Bearer test-session-token');
              expect(request.headers['apikey'], 'public-test-key');
              return http.Response(
                jsonEncode({
                  'items': [
                    for (var i = 1; i <= 3; i++)
                      {
                        'id': 'video$i',
                        'snippet': {
                          'title': 'Video $i',
                          'description': '',
                          'channelTitle': 'Channel',
                          'thumbnails': {},
                        },
                        'contentDetails': {'duration': 'PT1M'},
                        'statistics': {},
                      }
                  ],
                }),
                200,
              );
            }));

    expect(requests, hasLength(1));
    final request = jsonDecode(requests.single.body) as Map<String, dynamic>;
    expect(request['provider'], 'youtube');
    expect(request['operation'], 'videos');
    final parameters = request['params'] as Map<String, dynamic>;
    expect(parameters['chart'], 'mostPopular');
    expect(parameters.containsKey('key'), isFalse);
    expect(parameters.containsKey('videoCategoryId'), isFalse);
    expect(parameters['maxResults'], '50');
    expect(parameters['regionCode'], isA<String>());
  });
}
