import 'dart:convert';
import 'dart:math';

import 'package:cinewords/services/youtube_data_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('random video feed uses the regional chart instead of a fixed query',
      () async {
    final requests = <http.Request>[];

    await http.runWithClient(() async {
      final service = YouTubeDataService();
      try {
        final videos = await service.getRandomVideos(
          maxResults: 100,
          random: Random(1),
        );

        expect(videos.map((video) => video.youtubeId).toSet(),
            {'video1', 'video2', 'video3'});
      } finally {
        service.dispose();
      }
    },
        () => MockClient((request) async {
              requests.add(request);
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
    final query = requests.single.url.queryParameters;
    expect(query['chart'], 'mostPopular');
    expect(query.containsKey('q'), isFalse);
    expect(query.containsKey('videoCategoryId'), isFalse);
    expect(query['maxResults'], '50');
  });
}
