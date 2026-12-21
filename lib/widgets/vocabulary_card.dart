import 'package:flutter/material.dart';
import '../models/word_card.dart';

class VocabularyCard extends StatelessWidget {
  final WordCard wordCard;
  final VoidCallback onSpeak;

  const VocabularyCard(
      {super.key, required this.wordCard, required this.onSpeak});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final en = Localizations.localeOf(context).languageCode == 'en';
    final (icon, status) = switch (wordCard.status) {
      'mastered' => (
          Icons.check_circle_outline_rounded,
          en ? 'Mastered' : 'Изучено'
        ),
      'review' => (Icons.history_rounded, en ? 'Review' : 'Повтор'),
      'learning' => (Icons.timelapse_rounded, en ? 'Learning' : 'В работе'),
      _ => (Icons.fiber_new_outlined, en ? 'New' : 'Новое'),
    };
    return Card(
        margin: const EdgeInsets.only(bottom: 10),
        child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 12, 16),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    Row(children: [
                      Icon(icon, size: 16, color: cs.onSurfaceVariant),
                      const SizedBox(width: 6),
                      Flexible(
                          child: Text(
                              '$status  ·  ×${wordCard.repetitionCount}',
                              style: tt.labelSmall
                                  ?.copyWith(color: cs.onSurfaceVariant)))
                    ]),
                    const SizedBox(height: 7),
                    Text(wordCard.word,
                        style: tt.titleLarge?.copyWith(
                            fontWeight: FontWeight.w700, letterSpacing: -.5)),
                    if (wordCard.translation != null)
                      Text(wordCard.translation!,
                          style: tt.bodyLarge
                              ?.copyWith(color: cs.onSurfaceVariant)),
                    if (wordCard.contextSentence?.isNotEmpty ?? false) ...[
                      const SizedBox(height: 10),
                      Text(wordCard.contextSentence!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: tt.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant, height: 1.4)),
                    ]
                  ])),
              const SizedBox(width: 8),
              IconButton.filledTonal(
                  tooltip: en ? 'Listen' : 'Произнести',
                  onPressed: onSpeak,
                  icon: const Icon(Icons.volume_up_outlined)),
            ])));
  }
}
