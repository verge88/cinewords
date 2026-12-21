import 'package:flutter/painting.dart';

double playerVideoViewportHeight({
  required double availableWidth,
  required double availableHeight,
  double? aspectRatio,
}) {
  if (availableHeight < 380) return availableHeight;
  final ratio = aspectRatio != null && aspectRatio.isFinite && aspectRatio > 0
      ? aspectRatio
      : 16 / 9;
  return (availableWidth / ratio)
      .clamp(116.0, availableHeight * (ratio <= 1 ? .78 : .62))
      .toDouble();
}

BoxFit playerVideoFit(BoxFit preferredFit, double? aspectRatio) =>
    aspectRatio != null && aspectRatio > 0 && aspectRatio < 1
        ? BoxFit.contain
        : preferredFit;
