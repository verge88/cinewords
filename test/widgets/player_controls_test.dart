import 'package:cinewords/widgets/player/custom_video_controls.dart';
import 'package:cinewords/widgets/player/native_tracks.dart';
import 'package:media_kit/media_kit.dart' show Tracks, VideoTrack, AudioTrack;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('track choices exclude artwork and synthetic entries', () {
    const tracks = Tracks(video: [
      VideoTrack('1', null, null, h: 720),
      VideoTrack('2', null, null, h: 1080),
      VideoTrack('3', null, null, h: 480, albumart: true),
    ], audio: [
      AudioTrack('auto', null, null),
      AudioTrack('2', null, 'en')
    ]);
    expect(videoLevels(tracks).keys, ['720p', '1080p']);
    expect(audioTracks(tracks).single.language, 'en');
  });

  for (final size in [
    const Size(220, 108),
    const Size(360, 360),
    const Size(1280, 260),
    const Size(260, 720)
  ]) {
    testWidgets('glass toolbar fits $size with every action', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final state = ValueNotifier<PlaybackSnapshot>((
        playing: false,
        buffering: false,
        position: const Duration(hours: 1),
        duration: const Duration(hours: 12),
        buffer: Duration.zero
      ));
      addTearDown(state.dispose);
      void action() {}
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: CustomVideoControls(
        title: 'A very long movie title with episode and season',
        isFullscreen: true,
        embedded: EmbeddedPlayback(state: state, toggle: action, seek: (_) {}),
        onBackTap: action,
        onSettingsTap: action,
        onToggleFullscreen: action,
        onSpeed: (_) {},
        onPrevious: action,
        onNext: action,
        onSourceTap: action,
        onMute: action,
        onPictureInPictureTap: action,
        videoScale: 2,
        qualities: const ['1080p', '720p'],
        onQualityChanged: (_) {},
      ))));
      expect(tester.takeException(), isNull);
      expect(find.byType(BackdropFilter), findsAtLeastNWidgets(3));
      expect(find.byType(Slider), findsOneWidget);
      expect(find.byTooltip('Качество Авто'), findsOneWidget);
      expect(tester.getRect(find.byTooltip('Настройки')).bottom,
          lessThanOrEqualTo(tester.getRect(find.byType(Slider)).top));
      await tester.pumpWidget(const SizedBox());
    });
  }
  testWidgets('HQ stays available before levels arrive', (tester) async {
    final state = ValueNotifier<PlaybackSnapshot>((
      position: Duration.zero,
      duration: Duration.zero,
      buffer: Duration.zero,
      playing: false,
      buffering: false
    ));
    addTearDown(state.dispose);
    final embedded =
        EmbeddedPlayback(state: state, toggle: () {}, seek: (_) {});
    String? selected;
    Widget build(List<String> levels) => MaterialApp(
        home: Scaffold(
            body: CustomVideoControls(
                title: 'Stream',
                isFullscreen: false,
                embedded: embedded,
                onBackTap: () {},
                onToggleFullscreen: () {},
                onSettingsTap: () {},
                qualities: levels,
                onQualityChanged: (q) => selected = q)));
    await tester.pumpWidget(build([]));
    await tester.tap(find.text('HQ'));
    await tester.pumpAndSettle();
    expect(find.text('Источник не передал варианты качества.'), findsOneWidget);
    expect(find.text('Авто'), findsNothing);
    await tester.pumpWidget(build(['720p', '360p']));
    await tester.pumpAndSettle();
    await tester.tap(find.text('720p'));
    expect(selected, '720p');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('quality can be changed from the compact control panel',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final state = ValueNotifier<PlaybackSnapshot>((
      position: Duration.zero,
      duration: const Duration(minutes: 5),
      buffer: Duration.zero,
      playing: false,
      buffering: false,
    ));
    addTearDown(state.dispose);
    String? selectedQuality;

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: CustomVideoControls(
          title: 'Vertical video',
          isFullscreen: false,
          embedded: EmbeddedPlayback(
            state: state,
            toggle: () {},
            seek: (_) {},
          ),
          onBackTap: () {},
          onToggleFullscreen: () {},
          onSettingsTap: () {},
          qualities: const ['1080p', '720p'],
          selectedQuality: '720p',
          onQualityChanged: (quality) => selectedQuality = quality,
        ),
      ),
    ));

    await tester.tap(find.byTooltip('Качество 720p'));
    await tester.pumpAndSettle();
    expect(find.text('1080p'), findsOneWidget);
    await tester.tap(find.text('1080p'));
    expect(selectedQuality, '1080p');
    await tester.pumpWidget(const SizedBox());
  });

  for (final size in [
    const Size(320, 180),
    const Size(568, 320),
    const Size(844, 390),
    const Size(390, 844)
  ]) {
    testWidgets('Playback controls and lock at $size', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final state = ValueNotifier<PlaybackSnapshot>((
        position: const Duration(minutes: 12, seconds: 18),
        duration: const Duration(hours: 1, minutes: 48, seconds: 20),
        buffer: const Duration(minutes: 31),
        playing: true,
        buffering: false
      ));
      addTearDown(state.dispose);
      Duration? target;
      double? speed;
      var actions = 0;
      final full = size.height > 200;
      await tester.pumpWidget(MaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(
              body: CustomVideoControls(
                  title: 'Достать ножи · Сезон 2 · Серия 5',
                  isFullscreen: full,
                  embedded: EmbeddedPlayback(
                      state: state,
                      toggle: () => actions++,
                      seek: (v) => target = v),
                  onBackTap: () {},
                  onToggleFullscreen: () {},
                  onSettingsTap: () {},
                  onSourceTap: () {},
                  onMute: () {},
                  onPrevious: () {},
                  onNext: () {},
                  qualities: const ['1080p', '720p'],
                  onSpeed: (s) => speed = s))));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('12:18'), findsOneWidget);
      await tester.tap(find.text('1:48:20'));
      await tester.pump();
      expect(find.text('−1:36:02'), findsOneWidget);
      await tester.tap(find.byTooltip('Вперёд на 10 с'));
      await tester.pump();
      expect(target, const Duration(minutes: 12, seconds: 28));
      await tester.tap(find.byTooltip('Пауза'));
      expect(actions, 1);
      await tester.tap(find.byTooltip('Скорость'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('1.5×'));
      await tester.pumpAndSettle();
      expect(speed, 1.5);
      if (full) {
        await tester.tap(find.byTooltip('Заблокировать касания'));
        await tester.pump();
        expect(find.byType(Slider), findsNothing);
        await tester.pump(const Duration(seconds: 4));
        expect(find.byTooltip('Разблокировать касания'), findsNothing);
        await tester.tapAt(size.center(Offset.zero));
        await tester.pump();
        await tester.tap(find.byTooltip('Разблокировать касания'));
        await tester.pumpAndSettle();
        expect(find.byType(Slider), findsOneWidget);
        expect(actions, 1);
      }
      await tester.pumpWidget(const SizedBox());
      expect(tester.takeException(), isNull);
    });
  }
}
