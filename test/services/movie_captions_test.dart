import 'dart:async';
import 'dart:convert';

import 'package:cinewords/models/subtitle_line.dart';
import 'package:cinewords/models/video_item.dart';
import 'package:cinewords/providers/player_provider.dart';
import 'package:cinewords/screens/player/player_screen.dart';
import 'package:cinewords/utils/vtt_parser.dart';
import 'package:cinewords/widgets/player/custom_video_controls.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

const film = VideoItem(
    id: 'film',
    youtubeId: '278',
    imdbId: 'tt0111161',
    title: 'Movie',
    sourceType: 'vidapi');
const episode = VideoItem(
    id: 'episode',
    youtubeId: '1396',
    imdbId: 'tt0903747',
    seasonNumber: 2,
    episodeNumber: 3,
    title: 'Show',
    sourceType: 'vidapi');
const base = 'https://subs5.strem.io/en/download/';
const timing = '1\n00:00:01,000 --> 00:00:03,000\n';

http.Response cue(String text) =>
    http.Response.bytes(utf8.encode('$timing$text\n'), 200);
http.Response index() => http.Response(
    jsonEncode({
      'subtitles': [
        {'lang': 'eng', 'url': '${base}other', 'season': 2, 'episode': 4},
        {
          'lang': 'eng',
          'url': '${base}forced',
          'subtitleFileName': 'eng.forced.srt'
        },
        {'lang': 'eng', 'url': 'https://example.net/en/download/invalid'},
        {'lang': 'eng', 'url': '${base}bad'},
        {'lang': 'eng', 'url': '${base}bad'},
        {'lang': 'eng', 'url': '${base}en'},
        {'lang': 'rus', 'url': '${base}ru'},
      ]
    }),
    200);

void main() {
  test('one episode index, retry broken files, accept late embedded track',
      () async {
    final calls = <String>[];
    final p = PlayerProvider(captionClient: MockClient((req) async {
      calls.add(req.url.toString());
      if (req.url.host == 'opensubtitles-v3.strem.io') return index();
      if (req.url.toString() == '${base}bad') {
        return http.Response('<html/>', 200);
      }
      return cue(req.url.toString() == '${base}en' ? 'Hello' : 'Привет');
    }));
    addTearDown(p.dispose);
    final waiting = Completer<List<SubtitleLine>>();
    await p.loadVideo(episode, subtitleFallback: (_, __) => waiting.future);
    expect(
        calls,
        unorderedEquals([
          'https://opensubtitles-v3.strem.io/subtitles/series/tt0903747:2:3.json',
          '${base}bad',
          '${base}en',
          '${base}ru'
        ]));
    p.updatePosition(const Duration(seconds: 2));
    expect(p.currentEnglishLine?.text, 'Hello');
    expect(p.currentRussianLine?.text, 'Привет');
    p.acceptEmbeddedSubtitles(episode.id, 'en',
        VttParser.parse('${timing}Embedded', episode.id, 'en'));
    waiting.complete([]);
    expect(p.currentEnglishLine?.text, 'Embedded');
    p.updatePosition(const Duration(seconds: 3));
    expect(p.currentRussianLine, isNull);
    expect(p.currentEnglishLine, isNull);
  });

  test('film keeps direct English, tries the next source for missing Russian',
      () async {
    final calls = <String>[];
    final p = PlayerProvider(captionClient: MockClient((req) async {
      calls.add(req.url.toString());
      if (req.url.host == 'opensubtitles-v3.strem.io') {
        return http.Response('', 503);
      }
      return cue(req.url.host);
    }));
    addTearDown(p.dispose);
    await p.loadVideo(film.copyWith(subtitleUrl: 'https://example.org/en'));
    expect(p.englishSubs.single.text, 'example.org');
    expect(p.russianSubs.single.text, 'cache.vdrk.site');
    expect(
        calls,
        unorderedEquals([
          'https://example.org/en',
          'https://opensubtitles-v3.strem.io/subtitles/movie/tt0111161.json',
          'https://cache.vdrk.site/v2/movie/278/Russian.vtt'
        ]));
  });

  test('late episode lookup cannot download files or change a new selection',
      () async {
    final pending = Completer<http.Response>();
    var calls = 0;
    final p = PlayerProvider(captionClient: MockClient((req) async {
      calls++;
      return pending.future;
    }));
    addTearDown(p.dispose);
    final old = p.loadVideo(episode);
    await Future<void>.delayed(Duration.zero);
    await p.loadVideo(const VideoItem(
        id: 'new',
        title: 'New',
        sourceType: 'vidapi',
        youtubeId: '123',
        imdbId: 'tt0903747',
        seasonNumber: 3));
    pending.complete(index());
    await old;
    expect(calls, 1);
    expect(p.englishSubs, isEmpty);
    expect(p.russianSubs, isEmpty);
  });

  test('tries a fuller track when an unlabelled file covers only a few cues',
      () async {
    final p = PlayerProvider(captionClient: MockClient((req) async {
      if (req.url.host == 'opensubtitles-v3.strem.io') {
        return http.Response(
            jsonEncode({
              'subtitles': [
                {'lang': 'rus', 'url': '${base}short'},
                {'lang': 'rus', 'url': '${base}full'},
                {'lang': 'eng', 'url': '${base}short'},
                {'lang': 'eng', 'url': '${base}offline'},
              ]
            }),
            200);
      }
      if (req.url.path.endsWith('offline')) return http.Response('', 404);
      const sparse = '00:32:00,000 --> 00:32:02,000\nSign\n';
      if (req.url.path.endsWith('short')) return http.Response(sparse, 200);
      return http.Response('${timing}Dialogue\n\n$sparse', 200);
    }));
    addTearDown(p.dispose);
    await p.loadVideo(episode);
    expect(p.russianSubs.first.text, 'Dialogue');
    expect(p.englishSubs.single.text, 'Sign');
  });

  testWidgets('Russian captions appear over an embed without custom controls',
      (tester) async {
    final p = PlayerProvider(captionClient: MockClient((req) async {
      if (req.url.host == 'opensubtitles-v3.strem.io') return index();
      if (req.url.toString() == '${base}ru') return cue('Привет');
      return http.Response('', 404);
    }));
    addTearDown(p.dispose);
    await p.loadVideo(episode);
    final state = ValueNotifier<PlaybackSnapshot>((
      position: Duration.zero,
      duration: const Duration(minutes: 42),
      buffer: Duration.zero,
      playing: true,
      buffering: false
    ));
    addTearDown(state.dispose);
    void action() {}
    await tester.pumpWidget(ChangeNotifierProvider.value(
        value: p,
        child: MaterialApp(
            home: Scaffold(
                body: PlayerVideoSurface(
          controlsEnabled: false,
          captionsEnabled: true,
          title: 'Test',
          embedded:
              EmbeddedPlayback(state: state, toggle: action, seek: (_) {}),
          videoChild: const ColoredBox(color: Colors.black),
          isFullscreen: false,
          onSettingsTap: action,
          onWordTap: (_, __) {},
          onToggleFullscreen: action,
          onPictureInPictureTap: null,
          onBackTap: action,
        )))));
    expect(find.text('Привет'), findsNothing);
    p.updatePosition(const Duration(seconds: 2));
    await tester.pump();
    expect(p.currentRussianIndex, 0);
    expect(find.text('Привет'), findsOneWidget);
    expect(find.byType(CustomVideoControls), findsNothing);
    p.setSubtitleDisplayMode(SubtitleDisplayMode.hidden);
    await tester.pump();
    expect(find.text('Привет'), findsNothing);
  });
}
