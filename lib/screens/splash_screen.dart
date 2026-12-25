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
    duration: const Duration(milliseconds: 1100),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _cycle.stop();
      _cycle.value = 0.5;
    } else if (!_cycle.isAnimating) {
      _cycle.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _cycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ink =
        theme.brightness == Brightness.dark ? Colors.white : Colors.black;

    return Scaffold(
      backgroundColor: theme.colorScheme.surface,
      body: SafeArea(
        child: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const CineWordsMark(size: 128),
                const SizedBox(height: 16),
                Semantics(
                  label: 'Загрузка',
                  child: RepaintBoundary(
                    child: Container(
                      key: const ValueKey('splash-loading-track'),
                      width: 100,
                      height: 3,
                      decoration: BoxDecoration(
                        color: ink.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: AnimatedBuilder(
                        animation: _cycle,
                        child: Container(
                          key: const ValueKey('splash-loading-segment'),
                          width: 32,
                          height: 3,
                          decoration: BoxDecoration(
                            color: ink,
                            borderRadius: BorderRadius.circular(99),
                          ),
                        ),
                        builder: (_, segment) => Align(
                          key: const ValueKey('splash-loading-position'),
                          alignment: Alignment(
                            2 * Curves.easeInOut.transform(_cycle.value) - 1,
                            0,
                          ),
                          child: segment,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
