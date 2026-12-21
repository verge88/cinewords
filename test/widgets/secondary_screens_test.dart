import 'package:cinewords/screens/auth/login_screen.dart';
import 'package:cinewords/screens/exercises/tense_transformation_screen.dart';
import 'package:cinewords/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> showPhone(WidgetTester tester, Widget page) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('ru'),
      supportedLocales: const [Locale('ru')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: AppTheme.monochromeTheme(),
      home: page,
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('sign in and registration remain accessible on a small phone',
      (tester) async {
    await showPhone(tester, const LoginScreen());
    final title = find.text('С возвращением');
    expect(tester.widget<Text>(title).style?.fontFamily, 'Manrope');
    await tester.tap(find.text('Войти'));
    await tester.pumpAndSettle();
    expect(find.text('Проверьте адрес почты'), findsOneWidget);
    final register = find.text('Создать аккаунт');
    await tester.ensureVisible(register);
    await tester.pumpAndSettle();
    await tester.tap(register);
    await tester.pumpAndSettle();
    expect(find.byType(TextFormField), findsNWidgets(3));
    await tester.tap(find.byTooltip('Показать пароль'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Скрыть пароль'), findsOneWidget);
  });

  testWidgets('grammar actions remain reachable above the keyboard',
      (tester) async {
    await showPhone(tester, const TenseTransformationScreen());
    tester.view.viewInsets = const FakeViewPadding(bottom: 230);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    final check = find.text('Проверить');
    await tester.ensureVisible(check);
    await tester.pumpAndSettle();
    await tester.tap(check);
    await tester.pumpAndSettle();
    expect(find.text('Дальше'), findsOneWidget);
    expect(find.byIcon(Icons.error), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
