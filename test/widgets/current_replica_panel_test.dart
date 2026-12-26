import 'dart:convert';

import 'package:cinewords/models/video_item.dart';
import 'package:cinewords/providers/player_provider.dart';
import 'package:cinewords/widgets/dual_subtitles_widget.dart';
import 'package:cinewords/widgets/player/current_replica_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

void main() {
  testWidgets(
      'cue panel stays the same size, supports both languages and word taps',
      (tester) async {
    final p = PlayerProvider(captionClient: MockClient((req) async {
      final russian = req.url.path == '/ru';
      final first = russian ? 'Привет!' : 'Hello world';
      final second =
          russian ? 'Пока!' : List.filled(50, 'Long dialogue').join(' ');
      return http.Response.bytes(
          utf8.encode(
              '1\n00:00:01,000 --> 00:00:03,000\n$first\n\n2\n00:00:04,000 --> 00:00:06,000\n$second\n'),
          200);
    }));
    addTearDown(p.dispose);
    await p.loadVideo(const VideoItem(
        id: 'v',
        title: 'V',
        sourceType: 'direct',
        youtubeId: '',
        subtitleUrl: 'https://example.test/en',
        subtitleUrlRu: 'https://example.test/ru'));
    String? tapped;
    await tester.pumpWidget(ChangeNotifierProvider.value(
        value: p,
        child: MaterialApp(
            home: Scaffold(
                body: Column(children: [
          const SizedBox(height: 180),
          SizedBox(
              height: 96,
              child:
                  CurrentReplicaPanel(onWordTap: (word, _) => tapped = word)),
          const Expanded(child: SizedBox.expand(key: ValueKey('transcript'))),
        ])))));
    final cue = find.byType(CurrentReplicaPanel);
    final list = find.byKey(const ValueKey('transcript'));
    final rect = tester.getRect(list);
    expect(find.byType(TappableSubtitleText), findsNothing);
    p.updatePosition(const Duration(seconds: 2));
    await tester.pump();
    expect(find.byType(TappableSubtitleText), findsOneWidget);
    expect(find.text('Привет!'), findsOneWidget);
    final text = find
        .descendant(
            of: find.byType(TappableSubtitleText),
            matching: find.byType(RichText))
        .first;
    await tester.tapAt(tester.getTopLeft(text) + const Offset(12, 10));
    await tester.pump();
    expect(tapped, 'Hello');
    p.setSubtitleDisplayMode(SubtitleDisplayMode.russian);
    await tester.pump();
    expect(find.byType(TappableSubtitleText), findsNothing);
    expect(find.text('Привет!'), findsOneWidget);
    p.setSubtitleDisplayMode(SubtitleDisplayMode.both);
    p.updatePosition(const Duration(seconds: 5));
    await tester.pump();
    expect(find.byType(TappableSubtitleText), findsOneWidget);
    expect(tester.getRect(list), rect);
    expect(tester.getSize(cue).height, 96);
    p.updatePosition(const Duration(seconds: 6));
    await tester.pump();
    expect(find.byType(TappableSubtitleText), findsNothing);
    expect(tester.getRect(list), rect);
    expect(tester.takeException(), isNull);
  });
}
