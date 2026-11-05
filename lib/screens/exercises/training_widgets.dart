import 'package:flutter/material.dart';
import '../../models/training_session.dart';

String trainingText(BuildContext context, String ru, String en) =>
    Localizations.localeOf(context).languageCode == 'en' ? en : ru;

String trainingModeTitle(BuildContext context, TrainingMode mode) =>
    switch (mode) {
      TrainingMode.daily =>
        trainingText(context, 'Тренировка дня', 'Daily practice'),
      TrainingMode.review =>
        trainingText(context, 'Повторение слов', 'Word review'),
      TrainingMode.mistakes =>
        trainingText(context, 'Работа над ошибками', 'Mistake review'),
      TrainingMode.listening =>
        trainingText(context, 'Аудирование', 'Listening'),
      TrainingMode.grammar => trainingText(context, 'Грамматика', 'Grammar'),
    };

class TrainingSurface extends StatelessWidget {
  const TrainingSurface(
      {super.key, required this.child, this.color, this.padding = 20});
  final Widget child;
  final Color? color;
  final double padding;

  @override
  Widget build(BuildContext context) => Container(
        padding: EdgeInsets.all(padding),
        decoration: BoxDecoration(
          color: color ?? Theme.of(context).colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(
              color: Theme.of(context)
                  .colorScheme
                  .outlineVariant
                  .withValues(alpha: .4)),
        ),
        child: child,
      );
}

class TrainingMetric extends StatelessWidget {
  const TrainingMetric(
      {super.key,
      required this.value,
      required this.label,
      required this.icon});
  final String value;
  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return TrainingSurface(
      padding: 12,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, color: theme.colorScheme.primary, size: 22),
        const SizedBox(height: 12),
        FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value, style: theme.textTheme.headlineSmall)),
        const SizedBox(height: 4),
        Text(label,
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
      ]),
    );
  }
}

class TrainingNotice extends StatelessWidget {
  const TrainingNotice({super.key, required this.message, this.action});
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) => TrainingSurface(
        color: Theme.of(context).colorScheme.errorContainer,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(message,
              style: TextStyle(
                  color: Theme.of(context).colorScheme.onErrorContainer)),
          if (action != null) ...[const SizedBox(height: 8), action!],
        ]),
      );
}
