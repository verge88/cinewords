import 'dart:convert';

import 'package:cinewords/services/movie_stream_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response _json(Object body) => http.Response(jsonEncode(body), 200);

void main() {
  test('a broken directory does not prevent direct server playback', () async {
    final stream = await http.runWithClient(
        () => MovieStreamService.fetchStream(tmdbId: 55),
        () => MockClient((r) async {
              if (r.url.path.endsWith('/providers')) {
                return http.Response('', 503);
              }
              if (r.url.queryParameters['provider'] != 'primevids') {
                return http.Response('not json', 200);
              }
              return _json({
                'data': {
                  'sources': [
                    {
                      'url': 'https://media.test/film.mp4',
                      'quality': 720,
                      'headers': {'origin': 'https://media.test'}
                    }
                  ],
                  'captions': [null]
                }
              });
            }));
    expect(stream?.url, 'https://media.test/film.mp4');
    expect(stream?.headers['Origin'], 'https://media.test');
  });

  test('a failed first API keeps the exact episode and captions on VidApi',
      () async {
    Uri? request;
    final stream = await http.runWithClient(
        () => MovieStreamService.fetchStream(tmdbId: 55, season: 2, episode: 7),
        () => MockClient((r) async {
              if (r.url.host != 'streamdata.vaplayer.ru') {
                throw http.ClientException('offline');
              }
              request = r.url;
              return _json({
                'status_code': '200',
                'data': {
                  'season': '02',
                  'episode': 7,
                  'stream_urls': [
                    'file:///invalid',
                    'https://media.test/ep.m3u8'
                  ],
                },
                'default_subs': [
                  {'code': 'en', 'url': 'https://media.test/en.vtt'}
                ],
              });
            }));
    expect(request?.queryParameters,
        {'tmdb': '55', 'type': 'tv', 'season': '2', 'episode': '7'});
    expect(stream?.url, 'https://media.test/ep.m3u8');
    expect(stream?.subtitleFor('en')?.url, 'https://media.test/en.vtt');
    expect(stream?.subtitleFor('ru'), isNull);
  });

  test('the next native candidate is requested only after rejecting the first',
      () async {
    var secondary = 0;
    final urls = <String>[];
    await http.runWithClient(() async {
      await for (final stream in MovieStreamService.candidates(tmdbId: 55)) {
        urls.add(stream.url);
        if (urls.length == 1) expect(secondary, 0);
      }
    },
        () => MockClient((r) async {
              if (r.url.host == 'streamdata.vaplayer.ru') {
                secondary++;
                return _json({
                  'status_code': 200,
                  'data': {
                    'stream_urls': ['https://media.test/next.mp4']
                  }
                });
              }
              if (r.url.path.endsWith('/providers')) {
                return _json({
                  'data': [
                    {'name': 'demo'}
                  ]
                });
              }
              return _json({
                'sources': [
                  {'url': 'https://media.test/first.mp4'}
                ]
              });
            }));
    expect(
        urls, ['https://media.test/first.mp4', 'https://media.test/next.mp4']);
    expect(secondary, 1);
  });
}
