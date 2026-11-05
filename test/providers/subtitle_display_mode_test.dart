import 'package:cinewords/providers/player_provider.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('hiding subtitles restores the selected language when enabled again', () {
    final player = PlayerProvider();
    addTearDown(player.dispose);

    player.setSubtitleDisplayMode(SubtitleDisplayMode.russian);
    expect(player.showEnglishSubtitles, isFalse);
    expect(player.showTranslation, isTrue);

    player.toggleOnVideoSubtitles();
    expect(player.subtitleDisplayMode, SubtitleDisplayMode.hidden);
    expect(player.onVideoSubtitlesEnabled, isFalse);
    expect(player.showTranslation, isFalse);

    player.toggleOnVideoSubtitles();
    expect(player.subtitleDisplayMode, SubtitleDisplayMode.russian);
    expect(player.showTranslation, isTrue);
    expect(player.showEnglishSubtitles, isFalse);
  });

  test('translation shortcut switches between English and bilingual captions', () {
    final player = PlayerProvider();
    addTearDown(player.dispose);
    player.toggleTranslation();
    expect(player.subtitleDisplayMode, SubtitleDisplayMode.english);
    expect(player.showEnglishSubtitles, isTrue);
    expect(player.showTranslation, isFalse);
    player.toggleTranslation();
    expect(player.subtitleDisplayMode, SubtitleDisplayMode.both);
    expect(player.showTranslation, isTrue);
  });
}
