import 'package:flutter/foundation.dart'
    show LicenseRegistry, LicenseEntryWithLineBreaks;
import 'package:cinewords/services/video_catalog_runner.dart';
import 'package:cinewords/services/video_catalog_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'config/supabase_config.dart';
import 'providers/auth_provider.dart';
import 'providers/locale_provider.dart';
import 'providers/player_provider.dart';
import 'providers/movie_player_preference.dart';
import 'providers/theme_provider.dart';
import 'providers/video_provider.dart';
import 'providers/vocabulary_provider.dart';
import 'screens/splash_screen.dart';
import 'theme/app_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const _BootstrapApp());
}

class _BootstrapApp extends StatefulWidget {
  const _BootstrapApp();

  @override
  State<_BootstrapApp> createState() => _BootstrapAppState();
}

class _BootstrapAppState extends State<_BootstrapApp> {
  late Future<Widget> _initialization;
  final _themeProvider = ThemeProvider();

  @override
  void initState() {
    super.initState();
    _initialization = _initialize();
  }

  Future<Widget> _initialize() async {
    await WidgetsBinding.instance.endOfFrame;
    // Start services in parallel. Some embedders don't report frame timings.
    final minimumSplash = WidgetsBinding.instance.waitUntilFirstFrameRasterized
        .timeout(const Duration(milliseconds: 350), onTimeout: () {})
        .then((_) => Future<void>.delayed(const Duration(milliseconds: 1200)));

    LicenseRegistry.addLicense(() async* {
      yield LicenseEntryWithLineBreaks(
        const ['Manrope'],
        await rootBundle.loadString('assets/fonts/OFL.txt'),
      );
    });
    MediaKit.ensureInitialized();
    final systemUi = SystemChrome.setEnabledSystemUIMode(
      SystemUiMode.edgeToEdge,
    );
    await SupabaseConfig.initialize();
    await systemUi;

    final moviePlayer = MoviePlayerPreference();
    await moviePlayer.load();
    await minimumSplash;

    return MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: moviePlayer),
        ChangeNotifierProvider.value(value: _themeProvider),
        ChangeNotifierProvider(create: (_) => LocaleProvider()),
        ChangeNotifierProvider(create: (_) => AuthProvider()),
        ChangeNotifierProvider(create: (_) => VideoProvider()),
        ChangeNotifierProvider(create: (_) => PlayerProvider()),
        ChangeNotifierProvider(create: (_) => VocabularyProvider()),
      ],
      child: const CineWordsApp(),
    );
  }

  @override
  void dispose() {
    _themeProvider.dispose();
    super.dispose();
  }

  void _retry() {
    setState(() {
      _initialization = _initialize();
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Widget>(
      future: _initialization,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return MaterialApp(
            theme: AppTheme.monochromeTheme(),
            home: Scaffold(
              body: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('Не удалось запустить приложение'),
                      const SizedBox(height: 8),
                      Text(
                        snapshot.error.toString(),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: _retry,
                        child: const Text('Повторить'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }

        return AnimatedSwitcher(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 260),
          switchOutCurve: Curves.easeInOut,
          layoutBuilder: (current, previous) => Stack(
            alignment: Alignment.center,
            fit: StackFit.expand,
            children: [
              if (current != null) current,
              for (final splash in previous)
                IgnorePointer(child: ExcludeSemantics(child: splash)),
            ],
          ),
          transitionBuilder: (child, animation) => child is ListenableBuilder
              ? FadeTransition(opacity: animation, child: child)
              : child,
          child: snapshot.data ??
              ListenableBuilder(
                listenable: _themeProvider,
                builder: (_, __) => MaterialApp(
                  debugShowCheckedModeBanner: false,
                  theme: _themeProvider.isMonochrome
                      ? AppTheme.monochromeTheme()
                      : AppTheme.lightTheme(),
                  darkTheme: _themeProvider.isMonochrome
                      ? AppTheme.monochromeTheme()
                      : AppTheme.darkTheme(),
                  themeMode: _themeProvider.flutterThemeMode,
                  home: const SplashScreen(),
                ),
              ),
        );
      },
    );
  }
}

Future<void> populateDatabase() async {
  final runner = CatalogRunner(Supabase.instance.client);
  await runner.run();
  runner.dispose();
}

Future<void> addSingleVideo(String youtubeUrl) async {
  final service = VideoCatalogService(
    supabaseClient: Supabase.instance.client,
  );

  final result = await service.addVideoById(
    youtubeVideoId: youtubeUrl,
    languages: const ['en', 'ru'],
  );

  debugPrint('Result: ${result.status}, subtitles: ${result.subtitleCount}');
  service.dispose();
}

Future<void> customSearch() async {
  final service = VideoCatalogService(
    supabaseClient: Supabase.instance.client,
    requestDelayMs: 2500,
    targetLanguages: const ['en', 'es'],
  );

  final results = await service.searchAndPopulate(
    query: 'cooking tutorial easy recipes',
    maxResults: 20,
    requireCaptions: true,
    onProgress: (current, total, title) {
      debugPrint('Processing $current/$total: $title');
    },
  );

  final saved = results.where((result) => result.status == 'ready').length;
  debugPrint('Saved $saved videos');
  service.dispose();
}
