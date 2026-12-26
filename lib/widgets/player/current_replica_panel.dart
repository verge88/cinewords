import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/subtitle_line.dart';
import '../../providers/player_provider.dart';
import '../dual_subtitles_widget.dart' show TappableSubtitleText;

/// Fixed-height cue viewport. The video clock only rebuilds this panel when
/// the displayed text changes, and long cues can be scrolled independently.
class CurrentReplicaPanel extends StatelessWidget {
  const CurrentReplicaPanel({
    super.key,
    required this.onWordTap,
    this.hasPlaybackPosition = true,
    this.dark = false,
  });

  final void Function(String, SubtitleLine) onWordTap;
  final bool hasPlaybackPosition;
  final bool dark;

  @override
  Widget build(BuildContext context) => Selector<PlayerProvider,
          (SubtitleLine?, SubtitleLine?, bool, bool, double)>(
        selector: (_, p) => (
          hasPlaybackPosition && (p.showEnglishSubtitles || p.showTranslation)
              ? p.currentEnglishLine
              : null,
          hasPlaybackPosition && p.showTranslation
              ? p.currentRussianLine
              : null,
          p.showEnglishSubtitles,
          p.showTranslation,
          p.subtitleScale
        ),
        builder: (context, state, _) {
          final (en, ru, showEn, showRu, scale) = state;
          final translation = showRu ? ru?.text ?? en?.translation : null;
          final cs = Theme.of(context).colorScheme;
          final primary = dark ? Colors.white : cs.onSurface;
          final secondary = dark ? Colors.white70 : cs.onSurfaceVariant;
          final accent = dark ? Colors.white70 : cs.primary;
          final hasEnglish = showEn && en != null;
          final hasRussian = translation != null && translation.isNotEmpty;

          return RepaintBoundary(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: dark ? const Color(0xff191919) : cs.surfaceContainerLow,
                border: Border(
                  top: BorderSide(color: secondary.withValues(alpha: .18)),
                  bottom: BorderSide(color: secondary.withValues(alpha: .18)),
                ),
              ),
              child: Semantics(
                label: 'Текущая реплика',
                child: Center(
                  child: SingleChildScrollView(
                    key: ValueKey((en, ru, showEn, showRu)),
                    primary: false,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    child: SizedBox(
                      width: double.infinity,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (hasEnglish)
                            TappableSubtitleText(
                              line: en,
                              style: TextStyle(
                                  color: primary,
                                  fontSize: 16 * scale,
                                  fontWeight: FontWeight.w600,
                                  height: 1.3),
                              onWordTap: onWordTap,
                              accentColor: accent,
                            ),
                          if (hasEnglish && hasRussian)
                            const SizedBox(height: 4),
                          if (hasRussian)
                            Text(translation,
                                style: TextStyle(
                                    color: secondary,
                                    fontSize: 14,
                                    height: 1.3)),
                          if (!hasEnglish && !hasRussian)
                            Text('…',
                                style: TextStyle(
                                    color: secondary.withValues(alpha: .5))),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      );
}
