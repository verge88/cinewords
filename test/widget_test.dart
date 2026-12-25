import 'package:cinewords/screens/splash_screen.dart';
import 'package:cinewords/widgets/cinewords_mark.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const track = ValueKey('splash-loading-track');
  const segment = ValueKey('splash-loading-segment');
  const position = ValueKey('splash-loading-position');
  for (final brightness in Brightness.values) {
    testWidgets('Startup line animates under the logo in $brightness',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData(brightness: brightness),
        home: const SplashScreen(),
      ));
      final logo = find.byType(CineWordsMark);
      expect(tester.widget<CineWordsMark>(logo).size, 128);
      expect(tester.getRect(find.byKey(track)).top,
          greaterThan(tester.getRect(logo).bottom));
      expect(tester.getSize(find.byKey(track)), const Size(100, 3));
      final line = tester.widget<Container>(find.byKey(segment));
      final decoration = line.decoration! as BoxDecoration;
      expect(decoration.color,
          brightness == Brightness.dark ? Colors.white : Colors.black);
      expect(decoration.borderRadius, BorderRadius.circular(99));
      final initial = tester.getCenter(find.byKey(segment)).dx;
      await tester.pump(const Duration(milliseconds: 550));
      expect(tester.getCenter(find.byKey(segment)).dx, greaterThan(initial));
      await tester.pump(const Duration(milliseconds: 550));
      final right = tester.getCenter(find.byKey(segment)).dx;
      await tester.pump(const Duration(milliseconds: 550));
      expect(tester.getCenter(find.byKey(segment)).dx, lessThan(right));
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('Reduced motion keeps the loading line centered', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: true),
        child: SplashScreen(),
      ),
    ));
    await tester.pumpAndSettle();
    expect(
        tester.widget<Align>(find.byKey(position)).alignment, Alignment.center);
    expect(tester.binding.transientCallbackCount, 0);
  });
}
