import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../widgets/cinewords_mark.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final _cycle = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _cycle.stop();
      _cycle.value = 0;
    } else if (!_cycle.isAnimating) {
      _cycle.repeat();
    }
  }

  @override
  void dispose() {
    _cycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: colors.surface,
      body: SafeArea(
        child: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: SizedBox.square(
              dimension: 184,
              child: AnimatedBuilder(
                animation: _cycle,
                child: const RepaintBoundary(child: CineWordsMark(size: 128)),
                builder: (_, mark) {
                  final phase = _cycle.value * math.pi * 2;
                  final pulse = (1 - math.cos(phase)) / 2;
                  final arc = 0.16 + 0.34 * pulse;
                  return Stack(
                    alignment: Alignment.center,
                    children: [
                      Transform.scale(
                        key: const ValueKey('splash-logo-pulse'),
                        scale: 1 + 0.025 * pulse,
                        child: mark,
                      ),
                      SizedBox.square(
                        dimension: 160,
                        child: Semantics(
                          label: 'Загрузка',
                          child: ExcludeSemantics(
                            child: Transform.rotate(
                              // Keep the arc midpoint moving at a constant speed.
                              angle: phase - math.pi * arc,
                              child: CircularProgressIndicator(
                                value: arc,
                                strokeWidth: 2,
                                strokeCap: StrokeCap.round,
                                color: colors.primary,
                                backgroundColor:
                                    colors.primary.withValues(alpha: 0.10),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}
