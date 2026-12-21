import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../models/user_progress.dart';

class DailyDial extends StatelessWidget {
  const DailyDial({super.key, required this.progress, this.loading = false});
  final UserProgress progress;
  final bool loading;
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final ink = cs.surface;
    final value = progress.dailyProgressPercent.clamp(0.0, 1.0);
    final percent = loading ? '—' : '${(value * 100).round()}%';
    Widget metric(IconData icon, int number, String label) =>
        Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, color: ink, size: 18),
          const SizedBox(width: 6),
          Flexible(
              child: Text('${loading ? '—' : number} $label',
                  style: tt.labelMedium
                      ?.copyWith(color: ink, fontWeight: FontWeight.w600))),
        ]);
    return DecoratedBox(
        decoration: BoxDecoration(
            color: cs.onSurface, borderRadius: BorderRadius.circular(26)),
        child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      Text('ЦЕЛЬ НА СЕГОДНЯ',
                          style: tt.labelSmall?.copyWith(
                              color: ink.withValues(alpha: 0.72),
                              letterSpacing: 1.35,
                              fontWeight: FontWeight.w800)),
                      const SizedBox(height: 10),
                      FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text.rich(TextSpan(children: [
                            TextSpan(
                                text:
                                    loading ? '—' : '${progress.todayMinutes}',
                                style: tt.displayMedium?.copyWith(
                                    height: 1,
                                    color: ink,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -2)),
                            TextSpan(
                                text: ' / ${progress.dailyGoalMinutes} мин',
                                style: tt.titleMedium?.copyWith(
                                    color: ink.withValues(alpha: 0.7))),
                          ]))),
                      const SizedBox(height: 8),
                      Text(
                          loading
                              ? 'Загружаем…'
                              : value >= 1
                                  ? 'Цель выполнена'
                                  : progress.todayMinutes == 0
                                      ? 'Начните с видео'
                                      : 'Осталось ${progress.dailyGoalMinutes - progress.todayMinutes} мин',
                          style: tt.bodySmall?.copyWith(color: ink)),
                    ])),
                const SizedBox(width: 8),
                SizedBox.square(
                    dimension:
                        MediaQuery.sizeOf(context).width < 360 ? 86 : 110,
                    child: RepaintBoundary(
                        child: TweenAnimationBuilder<double>(
                            tween: Tween(begin: 0, end: value),
                            duration: const Duration(milliseconds: 500),
                            builder: (_, v, child) => CustomPaint(
                                painter: _Dial(v, ink), child: child),
                            child: Center(
                                child: FractionallySizedBox(
                                    widthFactor: .62,
                                    child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Text(percent,
                                            style: tt.headlineSmall?.copyWith(
                                                color: ink,
                                                fontWeight: FontWeight.w900,
                                                letterSpacing: -1)))))))),
              ]),
              Padding(
                  padding: const EdgeInsets.symmetric(vertical: 15),
                  child: Divider(color: ink.withValues(alpha: 0.16))),
              Wrap(spacing: 24, runSpacing: 10, children: [
                metric(Icons.local_fire_department_outlined,
                    progress.streakDays, 'дн. подряд'),
                metric(Icons.bookmark_border_rounded,
                    progress.totalWordsLearned, 'слов изучено'),
              ]),
            ])));
  }
}

class _Dial extends CustomPainter {
  const _Dial(this.value, this.color);
  final double value;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final r = size.shortestSide / 2;
    final paint = Paint()
      ..strokeWidth = r * .046
      ..strokeCap = StrokeCap.round;
    canvas.translate(size.width / 2, size.height / 2);
    for (var i = 0; i < 60; i++) {
      paint.color = i < value * 60 ? color : color.withValues(alpha: .17);
      canvas.drawLine(
          Offset(0, -r + 2), Offset(0, -r * (i % 5 == 0 ? 0.72 : 0.81)), paint);
      canvas.rotate(math.pi / 30);
    }
  }

  @override
  bool shouldRepaint(_Dial old) => old.value != value || old.color != color;
}
