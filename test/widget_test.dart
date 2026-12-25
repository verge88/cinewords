import 'package:cinewords/screens/splash_screen.dart';
import 'package:cinewords/widgets/cinewords_mark.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Startup displays the mark and loading indicator',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: SplashScreen()));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(CineWordsMark), findsOneWidget);
    expect(tester.widget<CineWordsMark>(find.byType(CineWordsMark)).size, 128);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    double? arc() => tester
        .widget<CircularProgressIndicator>(
            find.byType(CircularProgressIndicator))
        .value;
    final before = arc();

    final logoPulse = find.byKey(const ValueKey('splash-logo-pulse'));
    final scaleBefore =
        tester.widget<Transform>(logoPulse).transform.getMaxScaleOnAxis();
    await tester.pump(const Duration(milliseconds: 300));
    final scaleAfter =
        tester.widget<Transform>(logoPulse).transform.getMaxScaleOnAxis();
    expect(scaleAfter, isNot(scaleBefore));
    expect(arc(), isNot(before));
    await tester.pump(const Duration(milliseconds: 900));
    expect(arc(), closeTo(0.16, 0.001));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Reduced motion keeps the original mark static', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: true),
        child: SplashScreen(),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.byType(CineWordsMark), findsOneWidget);
    final logo = find.byKey(const ValueKey('splash-logo-pulse'));
    expect(tester.widget<Transform>(logo).transform.getMaxScaleOnAxis(), 1);
    expect(tester.binding.transientCallbackCount, 0);
  });
}
