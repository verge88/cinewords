import 'dart:convert';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:cinewords/screens/catalog/searxng_video_tab.dart';
import 'package:cinewords/services/open_video_service.dart';
import 'package:cinewords/models/searx_video.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response json(Object data) => http.Response(jsonEncode(data), 200);

void main() {
  testWidgets('a late response cannot overwrite a newer video search',
      (tester) async {
    final old = Completer<http.Response>();
    http.Response clip(String title) => json({
          'collection': {
            'items': [
              {
                'data': [
                  {'title': title, 'nasa_id': title}
                ]
              }
            ]
          }
        });
    await http.runWithClient(() async {
      await tester.pumpWidget(
          const MaterialApp(home: Scaffold(body: SearxngVideoTab())));
      await tester.pump();
      await tester.enterText(find.byType(EditableText), 'moon');
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      old.complete(clip('Old result'));
      await tester.pump();
      expect(find.text('New result'), findsOneWidget);
      expect(find.text('Old result'), findsNothing);
      await tester.tap(find.byTooltip('Источник видео'));
      await tester.pumpAndSettle();
      expect(find.text('Wikimedia Commons'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
        () => MockClient((r) async {
              if (r.url.host != 'images-api.nasa.gov') {
                return http.Response('', 503);
              }
              if (r.url.queryParameters['q'] == 'trailer') return old.future;
              return clip('New result');
            }));
  });

  test('Commons returns only videos and follows the server offset', () async {
    final offsets = <String?>[];
    await http.runWithClient(() async {
      final service = OpenVideoService(source: VideoSource.commons);
      addTearDown(service.dispose);
      final first = await service.searchVideos('moon');
      expect(first.hasMore, true);
      final item = await service.resolve(first.videos.single);
      expect(item!.sourceType, 'direct');
      expect(item.videoUrl, 'https://upload.wikimedia.org/moon.webm');
      expect((await service.searchVideos('moon', page: 2)).hasMore, false);
    },
        () => MockClient((r) async {
              offsets.add(r.url.queryParameters['gsroffset']);
              return json({
                if (offsets.length == 1) 'continue': {'gsroffset': 8},
                'query': {
                  'pages': [
                    {
                      'title': 'File:Moon',
                      'imageinfo': [
                        {
                          'url': 'https://upload.wikimedia.org/moon.webm',
                          'mime': 'video/webm'
                        }
                      ]
                    },
                    {
                      'title': 'File:Photo',
                      'imageinfo': [
                        {
                          'url': 'https://upload.wikimedia.org/photo.jpg',
                          'mime': 'image/jpeg'
                        }
                      ]
                    },
                  ]
                }
              });
            }));
    expect(offsets, ['0', '8']);
  });

  test('NASA resolves the MP4 only when selected', () async {
    final paths = <String>[];
    await http.runWithClient(() async {
      final service = OpenVideoService(source: VideoSource.nasa);
      addTearDown(service.dispose);
      final page = await service.searchVideos('moon');
      expect(paths, ['/search']);
      final item = await service.resolve(page.videos.single);
      expect(item!.videoUrl, 'https://images-assets.nasa.gov/moon~medium.mp4');
      expect(item.sourceType, 'direct');
    },
        () => MockClient((r) async {
              paths.add(r.url.path);
              return json({
                'collection': {
                  'items': r.url.path == '/search'
                      ? [
                          {
                            'data': [
                              {'title': 'Moon', 'nasa_id': 'moon'}
                            ]
                          }
                        ]
                      : [
                          {'href': 'http://images-assets.nasa.gov/moon.jpg'},
                          {
                            'href':
                                'http://images-assets.nasa.gov/moon~medium.mp4'
                          }
                        ]
                }
              });
            }));
    expect(paths, ['/search', '/asset/moon']);
  });

  test(
      'Archive results survive unavailable sources, deduplicate and play with captions',
      () async {
    await http.runWithClient(() async {
      final service = OpenVideoService();
      addTearDown(service.dispose);
      final page = await service.searchVideos('moon');
      expect(page.videos.single.engine, 'Internet Archive');
      final item = await service.resolve(page.videos.single);
      expect(item!.videoUrl, 'https://archive.org/download/moon/clip.mp4');
      expect(item.subtitleUrl, endsWith('/en.vtt'));
    },
        () => MockClient((r) async {
              if (r.url.host != 'archive.org') return http.Response('', 503);
              if (r.url.path.startsWith('/metadata/')) {
                return json({
                  'files': [
                    {'name': 'clip.mp4', 'size': '1300'},
                    {'name': 'en.vtt'}
                  ]
                });
              }
              final row = {'identifier': 'moon', 'title': 'Moon'};
              return json({
                'response': {
                  'docs': [row, row],
                  'numFound': 2
                }
              });
            }));
  });

  test('YouTube keeps the app player route', () {
    const video =
        SearxVideo(title: 'Demo', url: 'https://youtu.be/abcd1234567');
    expect(video.toVideoItem().sourceType, 'youtube');
    expect(video.toVideoItem().youtubeId, 'abcd1234567');
  });
}
