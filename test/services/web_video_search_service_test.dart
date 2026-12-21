import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:cinewords/models/searx_video.dart';
import 'package:cinewords/services/web_video_search_service.dart';

void main() {
  test('PeerTube index uses pagination and official same-host embed', () async {
    final service = WebVideoSearchService(MockClient((request) async {
      expect(request.url.host, 'sepiasearch.org');
      expect(request.url.queryParameters['start'], '12');
      return http.Response(
          jsonEncode({
            'total': 24,
            'data': [
              {
                'name': 'Clip',
                'url': 'https://video.example/videos/watch/abc',
                'embedPath': '/videos/embed/abc',
                'duration': 90
              },
              {
                'name': 'Invalid',
                'url': 'https://video.example/videos/watch/abc',
                'embedPath': '//other.example/player'
              },
            ]
          }),
          200);
    }));
    final page = await service.peerTube('test', 2);
    expect(page.videos.single.embedUri?.host, 'video.example');
    expect(page.videos.single.length, const Duration(seconds: 90));
  });

  test('Dailymotion provides official player and filters disabled embed',
      () async {
    final service = WebVideoSearchService(MockClient((request) async {
      expect(request.url.host, 'api.dailymotion.com');
      return http.Response(
          jsonEncode({
            'has_more': true,
            'list': [
              {'id': 'x123', 'title': 'Clip', 'allow_embed': true},
              {'id': 'x456', 'title': 'Unavailable', 'allow_embed': false},
            ]
          }),
          200);
    }));
    final page = await service.dailymotion('test', 1);
    expect(page.hasMore, true);
    expect(page.videos.single.embedUri?.path, '/embed/video/x123');
  });

  test('links support direct media, recognized players, and safe fallback', () {
    expect(
        WebVideoSearchService.fromLink('https://example.com/a.mp4?x=1')
            ?.directUrl,
        isNotNull);
    expect(
        WebVideoSearchService.fromLink('https://vimeo.com/123')?.embedUri?.host,
        'player.vimeo.com');
    expect(
        WebVideoSearchService.fromLink('https://rutube.ru/video/abc/')
            ?.embedUri
            ?.path,
        '/play/embed/abc');
    expect(
        WebVideoSearchService.fromLink('https://example.com/article')?.embedUri,
        isNull);
    expect(WebVideoSearchService.fromLink('javascript:alert(1)'), isNull);
    expect(
        WebVideoSearchService.fromLink(
                'https://notyoutube.com/watch?v=abcdefghijk')
            ?.youtubeId,
        isNull);
    expect(
        const SearxVideo(
                title: 'x',
                url: 'https://example.com/a',
                iframeSrc: 'https://other.example/embed/abc')
            .embedUri,
        isNull);
  });
}
