import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:flutter_animate/flutter_animate.dart';
import '../../providers/video_provider.dart';
import '../../widgets/video_card.dart';
import '../player/player_screen.dart';

class FavoritesScreen extends StatelessWidget {
  const FavoritesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final videoProvider = context.watch<VideoProvider>();
    final favorites = videoProvider.favoriteVideos;
    final cs = Theme.of(context).colorScheme;
    final en = Localizations.localeOf(context).languageCode == 'en';

    return Scaffold(
      appBar: AppBar(
        title: Text(en ? 'Favorites' : 'Избранное'),
        actions: [
          if (favorites.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Chip(
                label: Text('${favorites.length}'),
                backgroundColor: cs.surfaceContainerHigh,
                labelStyle:
                    TextStyle(color: cs.onSurface, fontWeight: FontWeight.bold),
                side: BorderSide.none,
                shape: const StadiumBorder(),
              ),
            ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => videoProvider.loadFavorites(),
        child: favorites.isEmpty
            ? _buildEmptyState(context)
            : GridView.builder(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 270,
                  mainAxisExtent: _cardHeight(context),
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                ),
                itemCount: favorites.length,
                itemBuilder: (context, index) {
                  final video = favorites[index];
                  return VideoCard(
                    video: video,
                    isCompact: true,
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => PlayerScreen(video: video),
                      ),
                    ),
                  )
                      .animate()
                      .fadeIn(delay: (index.clamp(0, 6) * 35).ms)
                      .scale(begin: const Offset(0.95, 0.95));
                },
              ),
      ),
    );
  }

  double _cardHeight(BuildContext context) {
    final available = MediaQuery.sizeOf(context).width - 32;
    final columns = (available / 282).ceil().clamp(1, 100);
    final width = (available - (columns - 1) * 12) / columns;
    return width * 9 / 16 + 46 + MediaQuery.textScalerOf(context).scale(52);
  }

  Widget _buildEmptyState(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    final en = Localizations.localeOf(context).languageCode == 'en';
    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
                child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 430),
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(
                        color: cs.surfaceContainerLow,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.favorite_border_rounded,
                        size: 42,
                        color: cs.primary,
                      ),
                    ),
                    const SizedBox(height: 32),
                    Text(
                      en ? 'No favorites yet' : 'Здесь будут ваши видео',
                      style: tt.headlineSmall
                          ?.copyWith(fontWeight: FontWeight.bold),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      en
                          ? 'Tap the heart on a video to save it here.'
                          : 'Нажмите на сердечко в плеере, чтобы сохранить видео для повторения.',
                      style:
                          tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 40),
                    FilledButton.icon(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.arrow_back_rounded),
                      label: Text(en ? 'Back' : 'Вернуться'),
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 24, vertical: 16),
                      ),
                    ),
                  ],
                ),
              ),
            ))),
      ],
    );
  }
}
