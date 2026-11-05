import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/video_item.dart';
import '../providers/video_provider.dart';

class VideoCard extends StatelessWidget {
  final VideoItem video;
  final VoidCallback onTap;
  final bool isCompact;

  const VideoCard({
    super.key,
    required this.video,
    required this.onTap,
    this.isCompact = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final tt = theme.textTheme;
    final difficultyTone = _DifficultyTone.from(video.difficulty, cs);

    return Material(
      color: cs.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(
          color: cs.outlineVariant.withValues(alpha: 0.45),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 16 / 9,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _Thumbnail(video: video),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.transparent,
                          cs.scrim.withValues(alpha: 0.24),
                        ],
                        stops: const [0.55, 1],
                      ),
                    ),
                  ),
                  Positioned(
                    left: 10,
                    top: 10,
                    child: _Badge(
                      background: difficultyTone.background,
                      foreground: difficultyTone.foreground,
                      label: video.difficultyLabel,
                    ),
                  ),
                  if (video.formattedDuration.isNotEmpty)
                    Positioned(
                      right: 10,
                      bottom: 10,
                      child: _Badge(
                        background: cs.inverseSurface.withValues(alpha: 0.88),
                        foreground: cs.onInverseSurface,
                        label: video.formattedDuration,
                      ),
                    ),
                  Positioned(
                    right: 6,
                    top: 6,
                    child: Consumer<VideoProvider>(
                      builder: (context, provider, _) {
                        final isFavorite = provider.isFavorite(video.id);
                        return IconButton(
                          tooltip: isFavorite
                              ? 'Убрать из избранного'
                              : 'Добавить в избранное',
                          onPressed: () => provider.toggleFavorite(video),
                          icon: Icon(
                            isFavorite
                                ? Icons.favorite_rounded
                                : Icons.favorite_outline_rounded,
                          ),
                          color: isFavorite ? cs.error : cs.onInverseSurface,
                          style: IconButton.styleFrom(
                            backgroundColor:
                                cs.inverseSurface.withValues(alpha: 0.84),
                            minimumSize: const Size(40, 40),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: EdgeInsets.all(isCompact ? 11 : 15),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    video.title,
                    style: (isCompact ? tt.titleSmall : tt.titleMedium)
                        ?.copyWith(
                      color: cs.onSurface,
                      fontWeight: FontWeight.w700,
                      height: 1.22,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      if (video.channelName != null &&
                          video.channelName!.trim().isNotEmpty) ...[
                        Icon(
                          Icons.person_outline_rounded,
                          size: isCompact ? 12 : 14,
                          color: cs.onSurfaceVariant,
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            video.channelName!,
                            style: tt.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
                              fontSize: isCompact ? 10 : null,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (!isCompact) const SizedBox(width: 12),
                      ],
                      if (!isCompact) ...[
                        Icon(
                          Icons.translate_rounded,
                          size: 14,
                          color: cs.onSurfaceVariant,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          '${video.totalUniqueWords} слов',
                          style: tt.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Thumbnail extends StatelessWidget {
  const _Thumbnail({required this.video});

  final VideoItem video;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final url = video.thumbnailUrl;

    if (url == null || url.isEmpty) {
      return ColoredBox(
        color: cs.surfaceContainerHighest,
        child: Center(
          child: Icon(
            Icons.movie_outlined,
            size: 46,
            color: cs.onSurfaceVariant,
          ),
        ),
      );
    }

    return CachedNetworkImage(
      imageUrl: url,
      fit: BoxFit.cover,
      placeholder: (_, __) => ColoredBox(
        color: cs.surfaceContainerHighest,
        child: Center(
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: cs.primary,
          ),
        ),
      ),
      errorWidget: (_, __, ___) => ColoredBox(
        color: cs.surfaceContainerHighest,
        child: Center(
          child: Icon(
            Icons.broken_image_outlined,
            size: 44,
            color: cs.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({
    required this.background,
    required this.foreground,
    required this.label,
  });

  final Color background;
  final Color foreground;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: foreground,
              fontWeight: FontWeight.w800,
            ),
      ),
    );
  }
}

@immutable
class _DifficultyTone {
  const _DifficultyTone({
    required this.background,
    required this.foreground,
  });

  final Color background;
  final Color foreground;

  factory _DifficultyTone.from(String difficulty, ColorScheme cs) {
    return switch (difficulty) {
      'beginner' => _DifficultyTone(
          background: cs.secondaryContainer,
          foreground: cs.onSecondaryContainer,
        ),
      'elementary' => _DifficultyTone(
          background: cs.tertiaryContainer,
          foreground: cs.onTertiaryContainer,
        ),
      'upper_intermediate' => _DifficultyTone(
          background: cs.surfaceContainerHighest,
          foreground: cs.primary,
        ),
      'advanced' => _DifficultyTone(
          background: cs.errorContainer,
          foreground: cs.onErrorContainer,
        ),
      _ => _DifficultyTone(
          background: cs.primaryContainer,
          foreground: cs.onPrimaryContainer,
        ),
    };
  }
}
