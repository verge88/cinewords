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
import 'providers/theme_provider.dart';
import 'providers/video_provider.dart';
import 'providers/vocabulary_provider.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  await SupabaseConfig.initialize();

  // Цвет и яркость системных иконок задаются уже активной ThemeData.
  // Здесь включаем только edge-to-edge, не фиксируя light/dark режим.
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => ThemeProvider()),
        ChangeNotifierProvider(create: (_) => LocaleProvider()),
        ChangeNotifierProvider(create: (_) => AuthProvider()),
        ChangeNotifierProvider(create: (_) => VideoProvider()),
        ChangeNotifierProvider(create: (_) => PlayerProvider()),
        ChangeNotifierProvider(create: (_) => VocabularyProvider()),
      ],
      child: const CineWordsApp(),
    ),
  );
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
