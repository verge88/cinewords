import 'dart:async';
import 'dart:convert';
import 'package:cinewords/models/video_item.dart';
import 'package:cinewords/providers/player_provider.dart';
import 'package:cinewords/services/source_captions.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response cue(String text) => http.Response.bytes(
    utf8.encode('WEBVTT\n\n00:00:01.000 --> 00:00:03.000\n$text\n'), 200);
void main() {
  test('only fetches source tracks and syncs both languages without cache',
      () async {
    final calls = <String>[];
    final p = PlayerProvider(captionClient: MockClient((req) async {
      calls.add(req.url.toString());
      return cue(req.url.path == '/en' ? 'Hello' : 'Привет');
    }), movieSubtitleCache: (_, lang) async {
      calls.add('cache');
      return [];
    }, saveMovieSubtitles: (_) async {
      calls.add('save');
    }, translateMovieSubtitles: (_) async {
      calls.add('translate');
      return [];
    });
    addTearDown(p.dispose);
    await p.loadVideo(const VideoItem(
        id: 'v',
        title: 'Movie',
        youtubeId: '',
        sourceType: 'vidapi',
        subtitleUrl: 'https://media.example/en',
        subtitleUrlRu: 'https://media.example/ru'));
    p.updatePosition(const Duration(seconds: 2));
    expect(p.currentEnglishLine?.text, 'Hello');
    expect(p.currentRussianLine?.text, 'Привет');
    expect(
        calls,
        unorderedEquals(
            ['https://media.example/en', 'https://media.example/ru']));
  });
  test('stale responses cannot overwrite a new episode', () async {
    final pending = Completer<http.Response>();
    final p =
        PlayerProvider(captionClient: MockClient((req) => pending.future));
    addTearDown(p.dispose);
    final old = p.loadVideo(const VideoItem(
        id: 'old',
        title: 'Old',
        youtubeId: '',
        sourceType: 'direct',
        subtitleUrl: 'https://media.example/en'));
    await p.loadVideo(const VideoItem(
        id: 'new', title: 'New', youtubeId: '', sourceType: 'direct'));
    pending.complete(cue('old'));
    await old;
    expect(p.englishSubs, isEmpty);
    expect(p.isLoadingSubs, isFalse);
  });
  test('PeerTube and Dailymotion fetch their own caption lists and files',
      () async {
    final api = SourceCaptions(MockClient((req) async {
      if (req.url.path == '/api/v1/videos/abc/captions')
        return http.Response(
            '{"data":[{"language":{"id":"en"},"captionPath":"/en.vtt"}]}', 200);
      if (req.url.path == '/video/xyz/subtitles')
        return http.Response(
            '{"list":[{"language":"ru","url":"https://cdn.example/ru.srt"}]}',
            200);
      return cue(req.url.host);
    }));
    expect(
        (await api.tracks(
                Uri.parse('https://peer.example/videos/embed/abc')))['en']!
            .single
            .text,
        'peer.example');
    expect(
        (await api.tracks(Uri.parse(
                'https://www.dailymotion.com/embed/video/xyz')))['ru']!
            .single
            .text,
        'cdn.example');
  });
}
