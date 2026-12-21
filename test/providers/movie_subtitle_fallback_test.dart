import 'dart:async';
import 'package:cinewords/utils/vtt_parser.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cinewords/models/subtitle_line.dart';
import 'package:cinewords/models/video_item.dart';
import 'package:cinewords/providers/player_provider.dart';
import 'package:cinewords/services/embedded_subtitle_bridge.dart';
import 'package:cinewords/services/subdl_service.dart';

const video = VideoItem(
    id: 'kp_tv_1_s2_e3',
    youtubeId: '123',
    title: 'Episode',
    sourceType: 'vidapi',
    seasonNumber: 2,
    episodeNumber: 3);
String srt(String text) => '1\n00:00:01,000 --> 00:00:03,000\n$text\n';
List<SubtitleLine> lines(String text, String language,
        {String id = 'kp_tv_1_s2_e3'}) =>
    [
      SubtitleLine(
          id: '$id-$language',
          videoId: id,
          language: language,
          startMs: 1000,
          endMs: 3000,
          text: text,
          sequenceIndex: 0),
    ];
Future<void> tick() => Future<void>.delayed(Duration.zero);

class _Subtitles extends SubdlService {
  _Subtitles(this.responses, {this.calls});
  final Map<String, String?> responses;
  final List<String>? calls;
  @override
  Future<String?> fetchSubtitle(
      {int? tmdbId,
      String? imdbId,
      required String language,
      int? seasonNumber,
      int? episodeNumber}) async {
    expect(seasonNumber, 2);
    expect(episodeNumber, 3);
    calls?.add('subdl-$language');
    return responses[language];
  }
}

PlayerProvider provider(
  Map<String, String?> responses, {
  List<String>? calls,
  List<List<SubtitleLine>>? saved,
  Future<List<SubtitleLine>> Function(List<SubtitleLine>)? translate,
}) =>
    PlayerProvider(
        subtitleService: _Subtitles(responses, calls: calls),
        movieSubtitleCache: (_, __) async => [],
        saveMovieSubtitles: (value) async {
          saved?.add(value);
        },
        translateMovieSubtitles: translate ?? (_) async => []);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('SRT numbering is separate from numbers spoken in dialogue', () {
    final parsed = VttParser.parse(
        '1\r\n00:00:01,000 --> 00:00:03,000\r\nRoom 42\r\n\r\n2\r\n00:00:04,000 --> 00:00:05,000\r\n1984',
        'film',
        'en');
    expect(parsed.map((e) => e.text), ['Room 42', '1984']);
    final cached = [
      for (final text in ['Room 42 2', 'Yes 3', 'Hi 4', '1984'])
        lines(text, 'en').single
    ];
    expect(VttParser.repairCached(cached).map((e) => e.text),
        ['Room 42', 'Yes', 'Hi', '1984']);
  });

  test('extra opening credit, split dialogue and joined translation', () async {
    final p = provider({});
    addTearDown(p.dispose);
    await p.loadVideo(video, subtitleFallback: (_, __) async => []);
    await tick();
    SubtitleLine cue(int start, int end, String text, int index,
            [String language = 'ru']) =>
        SubtitleLine(
            id: '$index',
            videoId: video.id,
            language: language,
            startMs: start,
            endMs: end,
            text: text,
            sequenceIndex: index);
    p.acceptEmbeddedSubtitles(video.id, 'ru', [
      cue(0, 800, 'Титры', 0),
      cue(950, 2000, 'Добрый', 1),
      cue(2000, 3100, 'день', 2),
      cue(3100, 6000, 'Где вы?', 3)
    ]);
    expect(p.translationFor(cue(1000, 3000, 'Hello', 0, 'en')), 'Добрый день');
    expect(p.translationFor(cue(3000, 4500, 'Where', 1, 'en')), 'Где вы?');
    expect(p.translationFor(cue(4500, 6000, 'are you?', 2, 'en')), 'Где вы?');
    expect(p.translationFor(cue(8000, 9000, '...', 3, 'en')), isNull);
  });

  test('latest start wins across overlaps, exact boundaries, gaps and seeks',
      () async {
    final p = provider({});
    addTearDown(p.dispose);
    await p.loadVideo(video, subtitleFallback: (_, __) async => []);
    await tick();
    final cues = [
      for (final (i, start) in [0, 900, 1100, 1200, 3000].indexed)
        SubtitleLine(
            id: 'cue$i',
            videoId: video.id,
            language: 'en',
            text: 'line $i',
            sequenceIndex: i,
            startMs: start,
            endMs: start + (i == 0 ? 1800 : 1000))
    ];
    p.updatePosition(const Duration(milliseconds: 500));
    p.acceptEmbeddedSubtitles(video.id, 'en', cues);
    expect(p.currentEnglishIndex, 0);
    for (final (ms, index) in <(int, int?)>[
      (899, 0),
      (900, 1),
      (1250, 3),
      (2200, null),
      (3000, 4),
      (900, 1),
      (1100, 2),
      (1199, 2),
      (1200, 3),
      (0, 0)
    ]) {
      p.updatePosition(Duration(milliseconds: ms));
      expect(p.currentEnglishIndex, index, reason: 'time $ms');
    }
  });

  test('track replacement invalidates translations and preserves first match',
      () async {
    final player = provider({});
    addTearDown(player.dispose);
    await player.loadVideo(video, subtitleFallback: (_, __) async => []);
    await tick();
    final en = lines('hello', 'en').single;
    player.acceptEmbeddedSubtitles(video.id, 'en', [en]);
    player.acceptEmbeddedSubtitles(video.id, 'ru', [
      ...lines('first', 'ru'),
      ...lines('second', 'ru'),
    ]);
    expect(player.translationFor(en), 'first');
    player.acceptEmbeddedSubtitles(video.id, 'ru', lines('updated', 'ru'));
    expect(player.translationFor(en), 'updated');
    SubtitleLine other(int start) => SubtitleLine(
        id: 'other',
        videoId: video.id,
        language: 'en',
        startMs: start,
        endMs: start + 100,
        text: 'other',
        sequenceIndex: 42,
        translation: 'original');
    expect(player.translationFor(other(3000)), 'original');
    expect(player.translationFor(other(3001)), 'original');
    player.updatePosition(const Duration(seconds: 2));
    expect(player.currentEnglishIndex, 0);
    player.updatePosition(const Duration(seconds: 4));
    expect(player.currentEnglishIndex, isNull);
    player.prepareVideo(video);
    expect(player.translationFor(en), isNull);
  });

  test('repeated playback events only notify on changes', () {
    final player = provider({});
    addTearDown(player.dispose);
    var events = 0;
    player.addListener(() => events++);
    for (var i = 0; i < 10; i++) {
      player.setPlaying(true);
      player.setPlaybackSpeed(1.25);
      player.setSubtitleScale(1.1);
    }
    expect(events, 3);
  });

  test(
      'SubDL success never downloads fallback captions or permits replacing them',
      () async {
    final p =
        provider({'en': srt('SubDL English'), 'ru': srt('SubDL Russian')});
    var calls = 0;
    await p.loadVideo(video, subtitleFallback: (_, __) async {
      calls++;
      return [];
    });
    await tick();
    expect(calls, 0);
    p.acceptEmbeddedSubtitles(video.id, 'en', lines('Wrong overwrite', 'en'));
    expect(p.englishSubs.single.text, 'SubDL English');
    expect(p.russianSubs.single.text, 'SubDL Russian');
    p.dispose();
  });

  test('missing SubDL tracks fall back separately for English and Russian',
      () async {
    final calls = <String>[];
    final p = provider({}, calls: calls);
    await p.loadVideo(video, subtitleFallback: (_, language) async {
      calls.add('embed-$language');
      return lines('Embedded $language', language);
    });
    await tick();
    expect(calls, ['subdl-en', 'embed-en', 'subdl-ru', 'embed-ru']);
    expect(p.englishSubs.single.text, 'Embedded en');
    expect(p.russianSubs.single.text, 'Embedded ru');
    expect(p.subtitleError, isNull);
    p.dispose();
  });

  test('actual bridge delivers full episode captions and caches them once',
      () async {
    final saved = <List<SubtitleLine>>[];
    final p = provider({'ru': srt('Native Russian')}, saved: saved);
    final bridge = EmbeddedSubtitleBridge(
        onSubtitles: (id, lang, value, complete) =>
            p.acceptEmbeddedSubtitles(id, lang, value, complete: complete));
    bridge.reset(video.id);
    final loading = p.loadVideo(video, subtitleFallback: bridge.load);
    await tick();
    expect(p.isWaitingForEmbeddedSubtitles, isTrue);
    final ticket = bridge
        .request({'mediaId': 'film', 'fingerprint': 'episode-3'})!['ticket'];
    bridge.accept({
      'mediaId': 'film',
      'ticket': ticket,
      'language': 'en',
      'content': srt('VidSrc English')
    });
    await loading;
    await tick();
    expect(p.englishSubs.single.text, 'VidSrc English');
    expect(p.englishSubs.single.videoId, video.id);
    expect(saved.where((track) => track.first.language == 'en').length, 1);
    expect(p.isLoadingSubs, isFalse);
    p.updatePosition(const Duration(seconds: 2));
    expect(p.currentEnglishLine?.text, 'VidSrc English');
    bridge.reset(null);
    p.dispose();
  });

  test(
      'captions discovered after the bounded wait still populate replicas automatically',
      () async {
    final p = provider({'ru': srt('Russian')});
    final bridge = EmbeddedSubtitleBridge(
        timeout: const Duration(milliseconds: 1),
        onSubtitles: (id, lang, value, complete) =>
            p.acceptEmbeddedSubtitles(id, lang, value, complete: complete));
    bridge.reset(video.id);
    await p.loadVideo(video, subtitleFallback: bridge.load);
    await tick();
    expect(p.englishSubs, isEmpty);
    expect(p.subtitleError, isNotNull);
    final ticket = bridge
        .request({'mediaId': 'film', 'fingerprint': 'episode-3'})!['ticket'];
    bridge.accept({
      'mediaId': 'film',
      'ticket': ticket,
      'language': 'en',
      'content': srt('Late captions')
    });
    expect(p.englishSubs.single.text, 'Late captions');
    expect(p.subtitleError, isNull);
    bridge.reset(null);
    p.dispose();
  });

  test('partial streaming captions are not cached as a complete episode',
      () async {
    final saved = <List<SubtitleLine>>[];
    final p = provider({'ru': srt('Russian')}, saved: saved);
    final bridge = EmbeddedSubtitleBridge(
        onSubtitles: (id, lang, value, complete) =>
            p.acceptEmbeddedSubtitles(id, lang, value, complete: complete));
    bridge.reset(video.id);
    final loading = p.loadVideo(video, subtitleFallback: bridge.load);
    await tick();
    final ticket = bridge
        .request({'mediaId': 'film', 'fingerprint': 'episode-3'})!['ticket'];
    bridge.accept({
      'mediaId': 'film',
      'ticket': ticket,
      'language': 'en',
      'cues': [
        {'startMs': 1000, 'endMs': 3000, 'text': 'First buffered segment'},
      ]
    });
    await loading;
    await tick();
    expect(p.englishSubs.single.text, 'First buffered segment');
    expect(saved.where((track) => track.first.language == 'en'), isEmpty);
    bridge.reset(null);
    p.dispose();
  });

  test('actual Russian captions win over a translation completing afterwards',
      () async {
    final translation = Completer<List<SubtitleLine>>();
    final p =
        provider({'en': srt('English')}, translate: (_) => translation.future);
    await p.loadVideo(video, subtitleFallback: (_, __) async => []);
    await tick();
    expect(p.isAutoTranslating, isTrue);
    p.acceptEmbeddedSubtitles(video.id, 'ru', lines('Native Russian', 'ru'),
        complete: true);
    translation.complete(lines('Automatic translation', 'ru'));
    await tick();
    expect(p.russianSubs.single.text, 'Native Russian');
    expect(p.isAutoTranslating, isFalse);
    p.dispose();
  });

  test('late caption import cannot attach to another episode', () async {
    final p = provider({'ru': srt('Russian')});
    await p.loadVideo(video, subtitleFallback: (_, __) async => []);
    await tick();
    const next = VideoItem(
        id: 'kp_tv_1_s2_e4',
        youtubeId: '123',
        title: 'Next',
        sourceType: 'vidapi');
    p.prepareVideo(next);
    p.acceptEmbeddedSubtitles(video.id, 'en', lines('Old episode', 'en'));
    expect(p.currentVideo?.id, next.id);
    expect(p.englishSubs, isEmpty);
    p.dispose();
  });
}
