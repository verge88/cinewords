import 'package:cinewords/widgets/cinewords_mark.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('CineWords mark renders in ${brightness.name} mode',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData(brightness: brightness),
        home: const Scaffold(body: Center(child: CineWordsMark(size: 96))),
      ));
      await tester.pumpAndSettle();
      final mark = find.byType(SvgPicture);
      expect(tester.getSize(mark), const Size.square(96));
      final picture = tester.widget<SvgPicture>(mark);
      expect(picture.semanticsLabel, 'CineWords');
      expect(
        picture.colorFilter,
        ColorFilter.mode(
          brightness == Brightness.dark
              ? Colors.white
              : const Color(0xFF141414),
          BlendMode.srcIn,
        ),
      );
      expect(find.byType(Text), findsNothing);
    });
  }
}
