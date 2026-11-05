import 'package:cinewords/models/subtitle_line.dart';
import 'package:cinewords/widgets/dual_subtitles_widget.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('dictionary targets preserve contractions and compound words',
      (tester) async {
    const line = SubtitleLine(
      id: '1', videoId: 'video', language: 'en', startMs: 0, endMs: 1000,
      sequenceIndex: 0, text: '“Don’t” re-enter café — 42!',
    );
    final selected = <String>[];
    await tester.pumpWidget(MaterialApp(home: Scaffold(
      body: TappableSubtitleText(
        line: line, style: const TextStyle(fontSize: 18),
        accentColor: Colors.blue,
        onWordTap: (word, cue) {
          expect(cue, same(line));
          selected.add(word);
        },
      ),
    )));
    final rich = tester.widget<RichText>(find.descendant(
      of: find.byType(TappableSubtitleText), matching: find.byType(RichText),
    ));
    expect(rich.text.toPlainText(), line.text);
    final words = <TextSpan>[];
    void visit(InlineSpan span) {
      if (span is TextSpan) {
        if (span.recognizer != null) words.add(span);
        for (final child in span.children ?? <InlineSpan>[]) { visit(child); }
      }
    }
    visit(rich.text);
    expect(words.map((span) => span.text), ['Don’t', 're-enter', 'café']);
    for (final word in words) {
      (word.recognizer! as TapGestureRecognizer).onTapUp!(TapUpDetails(kind: PointerDeviceKind.touch));
    }
    expect(selected, ['Don’t', 're-enter', 'café']);
    await tester.pumpWidget(const SizedBox());
    expect(tester.takeException(), isNull);
  });
}
