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

    final en = Localizations.localeOf(context).languageCode == 'en';
    final stats = [
      (
        Icons.add_circle_outline,
        en ? 'Added today' : 'За сегодня',
        progress.todayWords
      ),
      (Icons.history_rounded, en ? 'Due' : 'К повтору', progress.wordsToReview),
      (
        Icons.check_circle_outline,
        en ? 'Mastered' : 'Изучено',
        progress.totalWordsLearned
      ),
      (
        Icons.timelapse_rounded,
        en ? 'Learning' : 'В работе',
        learningCount + newCount
      ),
    ];
    return LayoutBuilder(builder: (context, box) {
      final columns = box.maxWidth >= 550 ? 4 : 2;
      return Wrap(spacing: 10, runSpacing: 10, children: [
        for (final stat in stats)
          SizedBox(
              width: (box.maxWidth - 10 * (columns - 1)) / columns,
              child: Card(
                  child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(children: [
                              Expanded(
                                  child: Align(
                                      alignment: Alignment.centerLeft,
                                      child: FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: Text('${stat.$3}',
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .headlineMedium)))),
                              Icon(stat.$1,
                                  size: 20, color: cs.onSurfaceVariant),
                            ]),
                            const SizedBox(height: 6),
                            Text(stat.$2,
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(color: cs.onSurfaceVariant)),
                          ])))),
      ]);
    });
  }
}
