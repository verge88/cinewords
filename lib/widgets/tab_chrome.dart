import 'dart:ui';

import 'package:flutter/material.dart';
import 'cinewords_mark.dart';

class BottomNavigationScope extends InheritedWidget {
  const BottomNavigationScope({
    super.key,
    required this.isVisible,
    required super.child,
  });

  final bool isVisible;

  static bool visibleOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<BottomNavigationScope>()
          ?.isVisible ??
      false;

  @override
  bool updateShouldNotify(BottomNavigationScope oldWidget) =>
      isVisible != oldWidget.isVisible;
}

class FrostedHeader extends StatelessWidget {
  const FrostedHeader({super.key, this.child});

  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final surface = Theme.of(context).colorScheme.surface;
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: surface.withValues(alpha: 0.74),
            border: Border(
              bottom: BorderSide(
                color: Theme.of(context)
                    .colorScheme
                    .outlineVariant
                    .withValues(alpha: 0.28),
              ),
            ),
          ),
          child: child ?? const SizedBox.expand(),
        ),
      ),
    );
  }
}

class TabHeading extends StatelessWidget {
  const TabHeading(this.title, {super.key});
  final String title;
  @override
  Widget build(BuildContext context) => Semantics(
      header: true,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text(title,
            style: Theme.of(context)
                .textTheme
                .headlineMedium
                ?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -1.1)),
      ));
}

class TabNavigation extends StatelessWidget {
  static const double mobileBarContentHeight = 72;

  const TabNavigation(
      {super.key,
      required this.index,
      required this.onChanged,
      this.vertical = false,
      this.visible = true});
  final int index;
  final ValueChanged<int> onChanged;
  final bool vertical;
  final bool visible;

  static const items = [
    ('Главная', 'Home', Icons.home_outlined, Icons.home_rounded),
    (
      'Видео',
      'Videos',
      Icons.smart_display_outlined,
      Icons.smart_display_rounded
    ),
    ('Фильмы', 'Movies', Icons.movie_outlined, Icons.movie_rounded),
    ('Слова', 'Words', Icons.bookmarks_outlined, Icons.bookmarks_rounded),
    ('Профиль', 'Profile', Icons.person_outline_rounded, Icons.person_rounded),
  ];

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final en = Localizations.localeOf(context).languageCode == 'en';
    final tabs = [
      for (final (i, item) in items.indexed)
        Semantics(
            selected: index == i,
            button: true,
            child: InkWell(
                onTap: () => onChanged(i),
                borderRadius: BorderRadius.circular(18),
                child: SizedBox(
                    height: 68,
                    child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          AnimatedContainer(
                              duration: const Duration(milliseconds: 180),
                              curve: Curves.easeOut,
                              width: 48,
                              height: 32,
                              decoration: BoxDecoration(
                                  color: index == i
                                      ? cs.onSurface
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(16)),
                              child: Icon(index == i ? item.$4 : item.$3,
                                  color: index == i
                                      ? cs.surface
                                      : cs.onSurfaceVariant,
                                  size: 22)),
                          const SizedBox(height: 4),
                          Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 2),
                              child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(en ? item.$2 : item.$1,
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelSmall
                                          ?.copyWith(
                                              fontWeight: index == i
                                                  ? FontWeight.w800
                                                  : FontWeight.w500,
                                              color: index == i
                                                  ? cs.onSurface
                                                  : cs.onSurfaceVariant)))),
                        ]))))
    ];
    if (vertical) {
      return DecoratedBox(
        decoration: BoxDecoration(
          color: cs.surfaceContainerLow,
          border: Border(
            right: BorderSide(color: cs.outlineVariant, width: 0.6),
          ),
        ),
        child: SafeArea(
          top: true,
          child: SizedBox(
            width: 96,
            child: ListView(
              padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 6),
              children: [
                const Center(child: CineWordsMark(size: 46)),
                const SizedBox(height: 22),
                ...tabs,
              ],
            ),
          ),
        ),
      );
    }

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 220),
      reverseDuration: const Duration(milliseconds: 180),
      transitionBuilder: (child, animation) {
        final slide = Tween<Offset>(
          begin: const Offset(0, 0.24),
          end: Offset.zero,
        ).animate(
            CurvedAnimation(parent: animation, curve: Curves.easeOutCubic));
        return SizeTransition(
          sizeFactor: animation,
          axisAlignment: 1,
          child: FadeTransition(
            opacity: animation,
            child: SlideTransition(position: slide, child: child),
          ),
        );
      },
      child: visible
          ? SafeArea(
              key: const ValueKey('visible-bottom-tabs'),
              top: false,
              minimum: const EdgeInsets.fromLTRB(14, 8, 14, 8),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(32),
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
                  child: Container(
                    decoration: BoxDecoration(
                      color: cs.surface.withValues(alpha: 0.76),
                      borderRadius: BorderRadius.circular(32),
                      border: Border.all(
                        color: cs.outlineVariant.withValues(alpha: 0.42),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: cs.shadow.withValues(alpha: 0.10),
                          blurRadius: 22,
                          offset: const Offset(0, 5),
                        ),
                      ],
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 4, vertical: 2),
                      child: Row(
                        children: [
                          for (final tab in tabs) Expanded(child: tab),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            )
          : const SizedBox.shrink(key: ValueKey('hidden-bottom-tabs')),
    );
  }
}

class TabSwitch<T> extends StatelessWidget {
  const TabSwitch(
      {super.key,
      required this.options,
      required this.selected,
      required this.onChanged});
  final Map<T, String> options;
  final T selected;
  final ValueChanged<T> onChanged;
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Material(
        color: cs.surfaceContainer,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
            padding: const EdgeInsets.all(4),
            child: Row(children: [
              for (final option in options.entries)
                Expanded(
                    child: Semantics(
                        selected: selected == option.key,
                        button: true,
                        child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () => onChanged(option.key),
                            child: AnimatedContainer(
                                duration: const Duration(milliseconds: 160),
                                decoration: BoxDecoration(
                                    color: option.key == selected
                                        ? cs.onSurface
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(12)),
                                height: 40,
                                alignment: Alignment.center,
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 8),
                                child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(option.value,
                                        style: Theme.of(context)
                                            .textTheme
                                            .labelLarge
                                            ?.copyWith(
                                                color: option.key == selected
                                                    ? cs.surface
                                                    : cs.onSurfaceVariant,
                                                fontWeight:
                                                    FontWeight.w700))))))),
            ])));
  }
}
