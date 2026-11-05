import 'package:flutter/material.dart';

import '../models/user_progress.dart';

class StatsBento extends StatelessWidget {
  final UserProgress progress;
  final int newCount;
  final int learningCount;

  const StatsBento({
    super.key,
    required this.progress,
    required this.newCount,
    required this.learningCount,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: BentoTile(
                icon: Icons.bolt_rounded,
                label: 'Сегодня слов',
                value: '${progress.todayWords}',
                accent: cs.primary,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: BentoTile(
                icon: Icons.history_toggle_off_rounded,
                label: 'К повтору',
                value: '${progress.wordsToReview}',
                accent: cs.tertiary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: BentoTile(
                icon: Icons.school_rounded,
                label: 'Изучено',
                value: '${progress.totalWordsLearned}',
                accent: cs.secondary,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: BentoTile(
                icon: Icons.psychology_rounded,
                label: 'В процессе',
                value: '${learningCount + newCount}',
                accent: cs.primary,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class BentoTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final Color accent;

  const BentoTile({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: cs.outlineVariant.withValues(alpha: 0.45),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: accent, size: 20),
          ),
          const SizedBox(height: 10),
          Text(
            value,
            style: theme.textTheme.headlineSmall?.copyWith(
              color: cs.onSurface,
              fontWeight: FontWeight.w800,
              height: 1,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(
              color: cs.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
