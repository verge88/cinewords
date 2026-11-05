import 'package:cinewords/widgets/player/movie_playback_pill.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
      'rounded controls fit a narrow screen and invoke playback actions',
      (tester) async {
    var play = 0;
    var seek = 0;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Align(
      alignment: Alignment.bottomCenter,
      child: SizedBox(
          width: 220,
          child: MoviePlaybackPill(
            isPlaying: false,
            onPlayPause: () => play++,
            onSeekBack: () => seek--,
            onSeekForward: () => seek++,
            onFullscreen: () {},
          )),
    ))));
    final material = tester.widget<Material>(find
        .descendant(
            of: find.byType(MoviePlaybackPill), matching: find.byType(Material))
        .first);
    expect(material.borderRadius, BorderRadius.circular(32));
    await tester.tap(find.byIcon(Icons.play_arrow_rounded));
    await tester.tap(find.byIcon(Icons.replay_5_rounded));
    expect(play, 1);
    expect(seek, -1);
    expect(tester.takeException(), isNull);
  });
}
