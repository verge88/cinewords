import 'package:cinewords/widgets/player/player_video_layout.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('square, 4:3 and cinema ratios follow the actual frame', () {
    for (final ratio in [1.0, 4 / 3, 2.39]) {
      expect(
          playerVideoViewportHeight(
              availableWidth: 360, availableHeight: 780, aspectRatio: ratio),
          closeTo(360 / ratio, .001));
    }
  });
  test('portrait videos use contain even when another fit is preferred', () {
    expect(playerVideoFit(BoxFit.cover, 9 / 16), BoxFit.contain);
    expect(playerVideoFit(BoxFit.fill, 9 / 16), BoxFit.contain);
    expect(playerVideoFit(BoxFit.cover, 16 / 9), BoxFit.cover);
  });

  test('portrait video gets a taller viewport without changing its aspect', () {
    final height = playerVideoViewportHeight(
      availableWidth: 390,
      availableHeight: 700,
      aspectRatio: 9 / 16,
    );

    expect(height, 546);
    expect(390 / height, greaterThan(9 / 16));
  });

  test('landscape video keeps the existing 16:9 viewport sizing', () {
    final height = playerVideoViewportHeight(
      availableWidth: 390,
      availableHeight: 700,
      aspectRatio: 16 / 9,
    );

    expect(height, closeTo(390 * 9 / 16, 0.001));
  });

  test('compact layouts use all available video height', () {
    expect(
      playerVideoViewportHeight(
        availableWidth: 640,
        availableHeight: 320,
        aspectRatio: 9 / 16,
      ),
      320,
    );
  });
}
