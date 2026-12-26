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
    expect(material.shape, isA<RoundedRectangleBorder>());
    expect(
        find.descendant(
            of: find.byType(MoviePlaybackPill),
            matching: find.byType(BackdropFilter)),
        findsNothing);
    await tester.tap(find.byIcon(Icons.play_arrow_rounded));
    await tester.tap(find.byIcon(Icons.replay_5_rounded));
    expect(play, 1);
    expect(seek, -1);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'timeline scrubs once, changes speed and exposes captions on narrow screens',
      (tester) async {
    final timeline = ValueNotifier<MovieTimeline>((
      position: const Duration(seconds: 60),
      duration: const Duration(hours: 2),
      speed: 1.0
    ));
    addTearDown(timeline.dispose);
    final seeks = <Duration>[];
    double? rate;
    var captions = false;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Center(
                child: SizedBox(
                    width: 320,
                    child: MoviePlaybackPill(
                        isPlaying: true,
                        onFullscreen: () {},
                        timeline: timeline,
                        onSeek: seeks.add,
                        onSpeed: (value) => rate = value,
                        onCaptions: () => captions = true))))));
    expect(find.text('01:00'), findsOneWidget);
    expect(find.text('2:00:00'), findsOneWidget);
    await tester.tap(find.text('2:00:00'));
    await tester.pump();
    expect(find.text('−1:59:00'), findsOneWidget);
    await tester.drag(find.byType(Slider), const Offset(40, 0));
    await tester.pumpAndSettle();
    expect(seeks, hasLength(1));
    expect(seeks.single.inSeconds, greaterThan(60));
    await tester.tap(find.text('1×'));
    await tester.pumpAndSettle();
    await tester.tap(find.ancestor(
        of: find.text('0.75×'),
        matching: find.byWidgetPredicate((w) => w is PopupMenuItem<double>)));
    await tester.pumpAndSettle();
    expect(rate, 0.75);
    await tester.tap(find.byIcon(Icons.closed_caption_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Субтитры · EN + RU'));
    await tester.pumpAndSettle();
    expect(captions, isTrue);
    expect(tester.takeException(), isNull);
  });
}
