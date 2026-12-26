import 'dart:ui' show ImageFilter;
import 'package:flutter/material.dart';

class PlayerGlass extends StatelessWidget {
  const PlayerGlass(
      {super.key,
      required this.child,
      this.radius = 24,
      this.onVideo = false,
      this.blur = true});

  final Widget child;
  final double radius;
  final bool onVideo;
  final bool blur;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final corners = BorderRadius.circular(radius);
    final surface = Material(
      color: onVideo
          ? const Color(0x600D1119)
          : colors.surfaceContainerHigh.withValues(alpha: blur ? .68 : .96),
      shape: RoundedRectangleBorder(
        borderRadius: corners,
        side: BorderSide(
            color: (onVideo ? Colors.white : colors.onSurface)
                .withValues(alpha: onVideo ? .20 : .14)),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
    return ClipRRect(
      borderRadius: corners,
      child: blur
          ? BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
              child: surface,
            )
          : surface,
    );
  }
}
