import 'package:flutter/material.dart';

/// A floating, rounded control surface matching the YouTube player.
class MoviePlaybackPill extends StatelessWidget {
  const MoviePlaybackPill({
    super.key,
    required this.isPlaying,
    required this.onFullscreen,
    this.isFullscreen = false,
    this.onPlayPause,
    this.onSeekBack,
    this.onSeekForward,
    this.onLineStart,
  });

  final bool isPlaying;
  final bool isFullscreen;
  final VoidCallback? onPlayPause;
  final VoidCallback? onSeekBack;
  final VoidCallback? onSeekForward;
  final VoidCallback? onLineStart;
  final VoidCallback onFullscreen;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
        child: Center(
          heightFactor: 1,
          child: Material(
            elevation: 6,
            shadowColor: Colors.black.withValues(alpha: 0.25),
            color: colors.surfaceContainerHighest.withValues(alpha: 0.92),
            borderRadius: BorderRadius.circular(32),
            clipBehavior: Clip.antiAlias,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'К началу реплики',
                      color: colors.primary,
                      icon: const Icon(Icons.replay_rounded),
                      onPressed: onLineStart,
                    ),
                    IconButton(
                      tooltip: '−5 сек',
                      color: colors.onSurface,
                      icon: const Icon(Icons.replay_5_rounded),
                      onPressed: onSeekBack,
                    ),
                    IconButton.filled(
                      tooltip: isPlaying ? 'Пауза' : 'Воспроизвести',
                      iconSize: 26,
                      icon: Icon(isPlaying
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded),
                      onPressed: onPlayPause,
                    ),
                    IconButton(
                      tooltip: '+5 сек',
                      color: colors.onSurface,
                      icon: const Icon(Icons.forward_5_rounded),
                      onPressed: onSeekForward,
                    ),
                    IconButton(
                      tooltip: isFullscreen
                          ? 'Выйти из полного экрана'
                          : 'Полный экран',
                      color: colors.onSurface,
                      icon: Icon(isFullscreen
                          ? Icons.fullscreen_exit_rounded
                          : Icons.fullscreen_rounded),
                      onPressed: onFullscreen,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
