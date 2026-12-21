import 'package:flutter_test/flutter_test.dart';
import 'package:cinewords/models/subtitle_line.dart';
import 'package:cinewords/models/video_item.dart';
import 'package:cinewords/services/embedded_subtitle_bridge.dart';

const video = VideoItem(
    id: 'episode-1', youtubeId: '1', title: 'Show', sourceType: 'vidapi');
const request = {'mediaId': 'film', 'fingerprint': 'player|stream|film'};
const captions = '1\n00:00:01,000 --> 00:00:03,000\nHello &amp; goodbye\n\n'
    '2\n00:00:05,000 --> 00:00:07,000\n<i>Next line</i>\n';

void main() {
  test(
      'a complete file upgrades identical buffered cues for persistent caching',
      () async {
    final completed = <bool>[];
    final bridge = EmbeddedSubtitleBridge(
        onSubtitles: (_, __, ___, complete) => completed.add(complete));
    bridge.reset(video.id);
    final result = bridge.load(video, 'en');
    final ticket = bridge.request(request)!['ticket'];
    bridge.accept({
      'ticket': ticket,
      'mediaId': 'film',
      'language': 'en',
      'cues': [
        {'startMs': 1000, 'endMs': 3000, 'text': 'Hello'},
      ]
    });
    await result;
    bridge.accept({
      'ticket': ticket,
      'mediaId': 'film',
      'language': 'en',
      'content': '1\n00:00:01,000 --> 00:00:03,000\nHello\n'
    });
    expect(completed, [false, true]);
  });
  test('no track requests are issued before the fallback is needed', () {
    final bridge = EmbeddedSubtitleBridge(onSubtitles: (_, __, ___, ____) {});
    bridge.reset(video.id);
    expect(bridge.request(request), isNull);
  });

  test(
      'SRT indices are excluded and decoded lines belong to the current episode',
      () async {
    final updates = <List<SubtitleLine>>[];
    final bridge =
        EmbeddedSubtitleBridge(onSubtitles: (_, __, lines, complete) {
      expect(complete, isTrue);
      updates.add(lines);
    });
    bridge.reset(video.id);
    final result = bridge.load(video, 'en');
    final ticket = bridge.request(request)!['ticket'];
    expect(
        bridge.accept({
          'ticket': ticket,
          'mediaId': 'film',
          'language': 'en',
          'content': captions
        }),
        isTrue);
    final lines = await result;
    expect(lines.map((l) => l.text), ['Hello & goodbye', 'Next line']);
    expect(lines.map((l) => l.startMs), [1000, 5000]);
    expect(lines.every((l) => l.videoId == video.id && l.language == 'en'),
        isTrue);
    expect(updates.length, 1);
    expect(
        bridge.accept({
          'ticket': ticket,
          'mediaId': 'film',
          'language': 'en',
          'content': captions
        }),
        isTrue);
    expect(updates.length, 1);
  });

  test('VTT comments and cue IDs do not become replica text', () async {
    final bridge = EmbeddedSubtitleBridge(onSubtitles: (_, __, ___, ____) {});
    bridge.reset(video.id);
    final result = bridge.load(video, 'en');
    final ticket = bridge.request(request)!['ticket'];
    bridge.accept({
      'ticket': ticket,
      'mediaId': 'film',
      'language': 'en',
      'content':
          'WEBVTT\n\nNOTE source metadata\nnot dialogue\n\ncue-1\n00:01.000  -->  00:03.000 align:start\n<v John>Hello</v>\n'
    });
    expect((await result).single.text, 'Hello');
  });

  test('streamed cues merge without duplicating existing dialogue', () async {
    final updates = <List<SubtitleLine>>[];
    final bridge = EmbeddedSubtitleBridge(
        onSubtitles: (_, __, lines, ____) => updates.add(lines));
    bridge.reset(video.id);
    final result = bridge.load(video, 'en');
    final ticket = bridge.request(request)!['ticket'];
    Map<String, dynamic> packet(List<Map<String, dynamic>> cues) =>
        {'ticket': ticket, 'mediaId': 'film', 'language': 'en', 'cues': cues};
    const a = {'startMs': 1000, 'endMs': 3000, 'text': 'First'};
    const b = {'startMs': 5000, 'endMs': 7000, 'text': 'Second'};
    bridge.accept(packet([a]));
    await result;
    bridge.accept(packet([a, b]));
    bridge.accept(packet([a, b]));
    expect(updates.length, 2);
    expect(updates.last.map((l) => l.text), ['First', 'Second']);
    bridge.accept({
      'ticket': ticket,
      'mediaId': 'film',
      'language': 'en',
      'content': captions
    });
    expect(updates.last.map((l) => l.text), ['Hello & goodbye', 'Next line']);
  });

  test(
      'episode and source resets invalidate old tickets and complete pending requests',
      () async {
    final bridge = EmbeddedSubtitleBridge(onSubtitles: (_, __, ___, ____) {});
    bridge.reset(video.id);
    final old = bridge.load(video, 'en');
    final ticket = bridge.request(request)!['ticket'];
    bridge.reset('episode-2');
    expect(await old, isEmpty);
    expect(
        bridge.accept({
          'ticket': ticket,
          'mediaId': 'film',
          'language': 'en',
          'content': captions
        }),
        isFalse);
    expect(await bridge.load(video, 'en'), isEmpty);
    bridge.reset(video.id);
    final fresh = bridge.load(video, 'en');
    final newTicket = bridge.request(request)!['ticket'];
    expect(newTicket, isNot(ticket));
    bridge.reset(null);
    expect(await fresh, isEmpty);
  });

  test('media changes and mismatched media IDs cannot reuse a caption ticket',
      () async {
    final bridge = EmbeddedSubtitleBridge(onSubtitles: (_, __, ___, ____) {});
    bridge.reset(video.id);
    final result = bridge.load(video, 'en');
    final ticket = bridge.request(request)!['ticket'];
    bridge
        .request({'mediaId': 'film', 'fingerprint': 'player|new-stream|film'});
    expect(
        bridge.accept({
          'ticket': ticket,
          'mediaId': 'film',
          'language': 'en',
          'content': captions
        }),
        isFalse);
    final freshTicket = bridge.request({
      'mediaId': 'film',
      'fingerprint': 'player|new-stream|film'
    })!['ticket'];
    expect(
        bridge.accept({
          'ticket': freshTicket,
          'mediaId': 'advert',
          'language': 'en',
          'content': captions
        }),
        isFalse);
    bridge.reset(null);
    await result;
  });

  test(
      'bounded waiting still permits captions discovered after playback starts',
      () async {
    var count = 0;
    final bridge = EmbeddedSubtitleBridge(
        timeout: const Duration(milliseconds: 1),
        onSubtitles: (_, __, ___, ____) => count++);
    bridge.reset(video.id);
    expect(await bridge.load(video, 'en'), isEmpty);
    final ticket = bridge.request(request)!['ticket'];
    expect(
        bridge.accept({
          'ticket': ticket,
          'mediaId': 'film',
          'language': 'en',
          'content': captions
        }),
        isTrue);
    expect(count, 1);
    expect((await bridge.load(video, 'en')).length, 2);
  });

  test('malformed, oversized and unrelated caption packets are rejected',
      () async {
    final bridge = EmbeddedSubtitleBridge(onSubtitles: (_, __, ___, ____) {});
    bridge.reset(video.id);
    final result = bridge.load(video, 'en');
    final ticket = bridge.request(request)!['ticket'];
    final base = {'ticket': ticket, 'mediaId': 'film', 'language': 'en'};
    expect(bridge.accept({...base, 'language': 'fr', 'content': captions}),
        isFalse);
    expect(
        bridge.accept({...base, 'content': '<html>Error 403</html>'}), isFalse);
    expect(bridge.accept({...base, 'content': 'a' * (2 * 1024 * 1024 + 1)}),
        isFalse);
    expect(
        bridge.accept({
          ...base,
          'cues': [
            {'startMs': -1, 'endMs': 5, 'text': 'bad'},
            {'startMs': 5, 'endMs': 3, 'text': 'bad'},
            {'startMs': double.nan, 'endMs': 6, 'text': 'bad'},
          ]
        }),
        isFalse);
    bridge.reset(null);
    await result;
  });
}
