import 'dart:async';

import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:cinewords/services/movie_stream_service.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:cinewords/models/series_episode.dart';
import 'package:cinewords/providers/player_provider.dart';
import 'package:cinewords/widgets/player/movie_playback_pill.dart';
import 'package:cinewords/widgets/player/current_replica_panel.dart';
import 'package:cinewords/screens/player/player_screen.dart';
import 'package:cinewords/widgets/player/custom_video_controls.dart';
import 'package:cinewords/widgets/player/player_settings_sheet.dart';
import 'package:cinewords/providers/movie_player_preference.dart';
import 'package:cinewords/screens/profile/profile_screen.dart';
import 'package:cinewords/screens/catalog/movie_detail_screen.dart';
import 'package:cinewords/screens/catalog/movie_player_screen.dart';
import 'package:cinewords/models/movie.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const film = Movie(
    id: 5,
    title: 'Film',
    overview: '',
    posterUrl: '',
    backdropUrl: '',
    releaseDate: '',
    voteAverage: 8,
    imdbId: 'tt1234');

class _Platform extends InAppWebViewPlatform {
  @override
  PlatformInAppWebViewWidget createPlatformInAppWebViewWidget(
          PlatformInAppWebViewWidgetCreationParams params) =>
      _Video(params);
}

class _Video extends PlatformInAppWebViewWidget {
  _Video(super.params) : super.implementation();
  @override
  Widget build(BuildContext context) => const SizedBox.expand();
  @override
  T controllerFromPlatform<T>(PlatformInAppWebViewController controller) =>
      throw UnimplementedError();
  @override
  void dispose() {}
}

class _Player extends PlayerProvider {
  int loads = 0;
  @override
  Future<void> loadVideo(video,
      {MovieSubtitleFallback? subtitleFallback, bool cacheOnly = false}) async {
    loads++;
  }
}

class _Routes extends NavigatorObserver {
  late Route<dynamic> last;
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    last = route;
  }
}

void main() {
  setUpAll(() {
    InAppWebViewPlatform.instance = _Platform();
  });
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
      'shared PlayerScreen controls drive the embedded film and its timeline',
      (tester) async {
    final provider = _Player();
    final state = ValueNotifier<PlaybackSnapshot>((
      playing: false,
      buffering: false,
      position: const Duration(seconds: 60),
      duration: const Duration(hours: 2),
      buffer: const Duration(minutes: 2)
    ));
    int toggles = 0;
    Duration? seek;
    final playback = EmbeddedPlayback(
        state: state, toggle: () => toggles++, seek: (target) => seek = target);
    await tester.pumpWidget(ChangeNotifierProvider<PlayerProvider>.value(
        value: provider,
        child: MaterialApp(
            home: Scaffold(
                body: Builder(
                    builder: (context) => SizedBox(
                        width: 320,
                        height: 180,
                        child: PlayerVideoSurface(
                            title: 'Film',
                            embedded: playback,
                            videoChild: const ColoredBox(color: Colors.black),
                            isFullscreen: false,
                            onBackTap: () {},
                            onPictureInPictureTap: null,
                            onToggleFullscreen: () {},
                            onWordTap: (_, __) {},
                            onSettingsTap: () => showModalBottomSheet<void>(
                                context: context,
                                builder: (_) =>
                                    const PlayerSettingsSheet()))))))));
    await tester.pump();
    expect(find.byType(CustomVideoControls), findsOneWidget);
    expect(find.text('01:00'), findsOneWidget);
    await tester.tap(find.byTooltip('Играть'));
    expect(toggles, 1);
    await tester.drag(find.byType(Slider), const Offset(70, 0));
    await tester.pump();
    expect(seek!.inSeconds, greaterThan(60));
    await tester.tap(find.byTooltip('Субтитры'));
    await tester.pump();
    expect(provider.onVideoSubtitlesEnabled, isFalse);
    await tester.tap(find.byTooltip('Настройки'));
    await tester.pumpAndSettle();
    expect(find.byType(PlayerSettingsSheet), findsOneWidget);
    expect(find.text('Скорость'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
    provider.dispose();
  });

  test('native episode uses season and episode without film captions',
      () async {
    Uri? request;
    final stream = await http.runWithClient(
        () =>
            MovieStreamService.fetchStream(tmdbId: 123, season: 2, episode: 5),
        () => MockClient((r) async {
              if (r.url.path.endsWith('/providers')) {
                return http.Response('{"data":["example"]}', 200);
              }
              request = r.url;
              return http.Response(
                  '{"data":{"sources":[{"url":"https://example.org/episode.mp4","quality":"English"}]}}',
                  200);
            }));
    expect(request?.queryParameters, containsPair('season', '2'));
    expect(request?.queryParameters, containsPair('episode', '5'));
    expect(stream?.url, 'https://example.org/episode.mp4');
    expect(stream?.subtitles, isEmpty);
  });

  testWidgets('CineWords requests a direct stream before opening the fallback',
      (tester) async {
    final player = _Player();
    const direct = Movie(
        id: 3,
        tmdbId: 123,
        title: 'Film',
        overview: '',
        posterUrl: '',
        backdropUrl: '',
        releaseDate: '',
        voteAverage: 8);
    final requests = <Uri>[];
    await http.runWithClient(() async {
      await tester.pumpWidget(ChangeNotifierProvider<PlayerProvider>.value(
          value: player,
          child: const MaterialApp(home: MoviePlayerScreen(movie: direct))));
      expect(find.byType(InAppWebView), findsNothing);
      expect(player.loads, 0);
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 150));
      }
      await tester.pump();
      expect(find.byType(InAppWebView), findsOneWidget);
      expect(find.text('Запускаем фильм'), findsOneWidget);
      expect(find.byType(MoviePlaybackPill), findsOneWidget);
      expect(player.loads, 1);
      String html() => tester
          .widget<InAppWebView>(find.byType(InAppWebView))
          .platform
          .params
          .initialData!
          .data;
      expect(html(), contains('bingeapi.st/embed/movie/123'));
      await tester.pump(const Duration(seconds: 10));
      await tester.pump();
      expect(html(), contains('vidlink.pro/movie/123'));
      expect(html(), contains('autoplay=true'));
      await tester.pump(const Duration(seconds: 10));
      await tester.pump();
      expect(html(), contains('multiembed.mov/directstream.php?video_id=123'));
      expect(html(), contains('tmdb=1'));
      await tester.pump(const Duration(seconds: 10));
      await tester.pump();
      expect(html(), contains('vidsrc.sh/embed/movie/123'));
      await tester.pump(const Duration(seconds: 10));
      await tester.pump();
      expect(find.text('Запускаем фильм'), findsNothing);
      expect(find.text('Источник загружается дольше обычного'), findsNothing);
      expect(find.byType(MoviePlaybackPill), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
        () => MockClient((r) async {
              requests.add(r.url);
              await Future<void>.delayed(const Duration(milliseconds: 100));
              return http.Response('{"data":[]}', 200);
            }));
    expect(requests.first.path, '/api/providers');
    expect(requests.last.host, 'streamdata.vaplayer.ru');
    expect(requests.last.queryParameters['type'], 'movie');
    player.dispose();
  });

  testWidgets(
      'CineWords is default, source setting persists and can be reverted',
      (tester) async {
    final preference = MoviePlayerPreference();
    await preference.load();
    expect(preference.useSource, isFalse);
    await tester.pumpWidget(ChangeNotifierProvider.value(
        value: preference,
        child: const MaterialApp(home: Scaffold(body: MoviePlayerSetting()))));
    await tester.tap(find.text('CineWords'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Source player'));
    await tester.pumpAndSettle();
    final restored = MoviePlayerPreference();
    await restored.load();
    expect(restored.useSource, isTrue);
    await tester.tap(find.text('Source player'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('CineWords'));
    await tester.pumpAndSettle();
    await restored.load();
    expect(restored.useSource, isFalse);
  });

  testWidgets('one early tap uses the TMDB id from pending details',
      (tester) async {
    final details = Completer<Movie>();
    final routes = _Routes();
    await tester.pumpWidget(MaterialApp(
        navigatorObservers: [routes],
        home: MovieDetailScreen(
            movie: film, loadDetails: (_) => details.future)));
    await tester.tap(find.byKey(const ValueKey('watch')));
    await tester.pump();
    expect(routes.last.isFirst, isTrue);
    details.complete(const Movie(
        id: 5,
        tmdbId: 123,
        title: 'Film',
        overview: '',
        posterUrl: '',
        backdropUrl: '',
        releaseDate: '',
        voteAverage: 8));
    await tester.idle();
    final route = routes.last as MaterialPageRoute;
    final screen = route.builder(tester.element(find.byType(MovieDetailScreen)))
        as MoviePlayerScreen;
    expect(screen.movie.tmdbId, 123);
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();
  });

  testWidgets('an IMDb id supplied only by details enables Watch',
      (tester) async {
    final movie = Movie.fromKinopoisk({'id': film.id, 'name': 'Film'});
    await tester.pumpWidget(MaterialApp(
        home: MovieDetailScreen(movie: movie, loadDetails: (_) async => film)));
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<ElevatedButton>(find.byKey(const ValueKey('watch')))
            .onPressed,
        isNotNull);
    expect(find.text('Просмотр пока недоступен'), findsNothing);
  });

  for (final source in [false, true]) {
    testWidgets(
        'S02E05 uses selected controls, survives rotation and fullscreen: $source',
        (tester) async {
      const series = Movie(
          id: 7,
          title: 'Show',
          overview: '',
          posterUrl: '',
          backdropUrl: '',
          releaseDate: '',
          voteAverage: 8,
          imdbId: 'tt1234',
          isSeries: true);
      final player = _Player();
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      await http.runWithClient(() async {
        await tester.pumpWidget(ChangeNotifierProvider<PlayerProvider>.value(
            value: player,
            child: MaterialApp(
                home: MoviePlayerScreen(
                    movie: series,
                    useSource: source,
                    episode: const EpisodeSelection(season: 2, episode: 5)))));
        await tester.pump();
        await tester.pump();
      }, () => MockClient((r) async => http.Response('{}', 200)));
      final web = find.byType(InAppWebView);
      final state = tester.state(web);
      final params = tester.widget<InAppWebView>(web).platform.params;
      expect(params.initialData!.data, contains('/embed/tv/tt1234/2/5'));
      expect(find.byType(PlayerVideoSurface),
          source ? findsNothing : findsOneWidget);
      expect(params.initialData!.data.contains('autoplay=1'), !source);
      expect(params.initialUserScripts?.length ?? 0, source ? 0 : 2);
      expect(player.loads, source ? 0 : 1);
      expect(find.byType(MoviePlaybackPill),
          source ? findsNothing : findsOneWidget);
      expect(find.byType(CurrentReplicaPanel),
          source ? findsNothing : findsOneWidget);
      if (!source) {
        final cue = find.byType(CurrentReplicaPanel);
        expect(tester.getTopLeft(cue).dy,
            tester.getBottomLeft(find.byType(PlayerVideoSurface)).dy);
        final pill = find.byType(MoviePlaybackPill);
        expect(tester.getBottomLeft(pill).dy, 632);
        expect(find.descendant(of: pill, matching: find.byType(Slider)),
            findsOneWidget);
        expect(find.textContaining('Ожидание реплики'), findsNothing);
      }
      tester.view.physicalSize = const Size(640, 320);
      await tester.pump();
      if (!source) {
        final cue = find.byType(CurrentReplicaPanel);
        expect(tester.getTopLeft(cue).dy,
            tester.getBottomLeft(find.byType(PlayerVideoSurface)).dy);
        await tester.tap(find.byIcon(Icons.fullscreen_rounded));
        await tester.pump();
        expect(find.byIcon(Icons.fullscreen_exit_rounded), findsOneWidget);
        expect(find.byType(CurrentReplicaPanel), findsNothing);
        await tester.tap(find.byIcon(Icons.fullscreen_exit_rounded));
        await tester.pump();
      }
      expect(tester.state(web), same(state));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      player.dispose();
    });
    testWidgets('single watch button honours settings, source=$source',
        (tester) async {
      final preference = MoviePlayerPreference();
      await preference.setUseSource(source);
      final routes = _Routes();
      await tester.pumpWidget(ChangeNotifierProvider.value(
          value: preference,
          child: MaterialApp(
              navigatorObservers: [routes],
              home: MovieDetailScreen(
                  movie: film, loadDetails: (_) async => film))));
      await tester.pumpAndSettle();
      {
        expect(find.text('Плеер источника'), findsNothing);
        expect(find.text('CineWords · с репликами'), findsNothing);
        const label = 'Смотреть';
        await tester.ensureVisible(find.text(label));
        await tester.pumpAndSettle();
        await tester.tap(find.text(label));
        final nav = tester.state<NavigatorState>(find.byType(Navigator));
        final route = routes.last as MaterialPageRoute;
        final player =
            route.builder(tester.element(find.byType(MovieDetailScreen)))
                as MoviePlayerScreen;
        expect(player.useSource, source);
        nav.pop();
        await tester.pumpAndSettle();
        expect(preference.useSource, source);
      }
    });
  }
}
