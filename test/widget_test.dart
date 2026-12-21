import 'package:cinewords/screens/splash_screen.dart';
import 'package:cinewords/widgets/cinewords_mark.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Startup displays the mark and loading indicator', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: SplashScreen()));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(CineWordsMark), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });
}
