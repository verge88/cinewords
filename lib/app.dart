import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:dynamic_color/dynamic_color.dart';
import 'package:provider/provider.dart';
import 'l10n/app_strings.dart';
import 'theme/app_theme.dart';
import 'providers/auth_provider.dart';
import 'providers/locale_provider.dart';
import 'providers/theme_provider.dart';
import 'screens/splash_screen.dart';
import 'screens/auth/login_screen.dart';
import 'screens/home/home_screen.dart';

class CineWordsApp extends StatelessWidget {
  const CineWordsApp({super.key});

  static final _monochrome = AppTheme.monochromeTheme();

  @override
  Widget build(BuildContext context) {
    final themeProvider = context.watch<ThemeProvider>();
    final localeProvider = context.watch<LocaleProvider>();

    return DynamicColorBuilder(
      builder: (ColorScheme? lightDynamic, ColorScheme? darkDynamic) {
        return MaterialApp(
          title: 'CineWords',
          debugShowCheckedModeBanner: false,
          locale: localeProvider.locale,
          supportedLocales:
              AppLanguage.values.map((language) => language.locale).toList(),
          localizationsDelegates: const [
            AppStrings.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          theme: themeProvider.isMonochrome
              ? _monochrome
              : AppTheme.lightTheme(dynamicScheme: lightDynamic),
          darkTheme: themeProvider.isMonochrome
              ? _monochrome
              : AppTheme.darkTheme(dynamicScheme: darkDynamic),
          themeMode: themeProvider.flutterThemeMode,
          home: Selector<AuthProvider, (bool, bool)>(
            selector: (_, auth) => (auth.isLoading, auth.isAuthenticated),
            builder: (context, state, _) {
              if (state.$1) return const SplashScreen();
              if (state.$2) return const HomeScreen();
              return const LoginScreen();
            },
          ),
        );
      },
    );
  }
}
