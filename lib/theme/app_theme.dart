import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class AppTheme {
  static const Color defaultSeedColor = Color(0xFF6750A4);

  static final ShapeBorder expressiveSmall = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(16),
  );

  static final ShapeBorder expressiveMedium = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(24),
  );

  static final ShapeBorder expressiveLarge = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(32),
  );

  static ThemeData lightTheme({
    ColorScheme? dynamicScheme,
    Color seedColor = defaultSeedColor,
  }) {
    final colorScheme = dynamicScheme ??
        ColorScheme.fromSeed(
          seedColor: seedColor,
          brightness: Brightness.light,
          dynamicSchemeVariant: DynamicSchemeVariant.expressive,
        );

    return _buildTheme(colorScheme, Brightness.light);
  }

  static ThemeData darkTheme({
    ColorScheme? dynamicScheme,
    Color seedColor = defaultSeedColor,
  }) {
    final colorScheme = dynamicScheme ??
        ColorScheme.fromSeed(
          seedColor: seedColor,
          brightness: Brightness.dark,
          dynamicSchemeVariant: DynamicSchemeVariant.expressive,
        );

    return _buildTheme(colorScheme, Brightness.dark);
  }

  static ThemeData monochromeTheme() {
    const colorScheme = ColorScheme(
      brightness: Brightness.dark,
      primary: Colors.white,
      onPrimary: Colors.black,
      primaryContainer: Color(0xFF262626),
      onPrimaryContainer: Colors.white,
      secondary: Color(0xFFE4E4E4),
      onSecondary: Colors.black,
      secondaryContainer: Color(0xFF303030),
      onSecondaryContainer: Colors.white,
      tertiary: Color(0xFFC8C8C8),
      onTertiary: Colors.black,
      tertiaryContainer: Color(0xFF383838),
      onTertiaryContainer: Colors.white,
      error: Color(0xFFF0F0F0),
      onError: Color(0xFF141414),
      errorContainer: Color(0xFF353535),
      onErrorContainer: Color(0xFFFAFAFA),
      surface: Color(0xFF0A0A0A),
      onSurface: Color(0xFFF2F2F2),
      surfaceContainerLowest: Color(0xFF050505),
      surfaceContainerLow: Color(0xFF151515),
      surfaceContainer: Color(0xFF1C1C1C),
      surfaceContainerHigh: Color(0xFF242424),
      surfaceContainerHighest: Color(0xFF2A2A2A),
      onSurfaceVariant: Color(0xFFB3B3B3),
      outline: Color(0xFF8A8A8A),
      outlineVariant: Color(0xFF393939),
      inverseSurface: Color(0xFFE6E6E6),
      onInverseSurface: Color(0xFF202020),
      inversePrimary: Color(0xFF5D5D5D),
      surfaceTint: Colors.white,
      shadow: Colors.black,
      scrim: Colors.black,
    );

    return _buildTheme(colorScheme, Brightness.dark);
  }

  static ThemeData _buildTheme(ColorScheme colorScheme, Brightness brightness) {
    final baseTextTheme = brightness == Brightness.light
        ? ThemeData.light().textTheme
        : ThemeData.dark().textTheme;

    final baseTypography = baseTextTheme.apply(
      bodyColor: colorScheme.onSurface,
      displayColor: colorScheme.onSurface,
    );

    final textTheme = baseTypography
        .copyWith(
          displayLarge: TextStyle(
            fontSize: 57,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.25,
            color: colorScheme.onSurface,
          ),
          displayMedium: TextStyle(
            fontSize: 45,
            letterSpacing: -1.0,
            fontWeight: FontWeight.w700,
            color: colorScheme.onSurface,
          ),
          displaySmall: TextStyle(
            fontSize: 36,
            letterSpacing: -1.0,
            fontWeight: FontWeight.w700,
            color: colorScheme.onSurface,
          ),
          headlineLarge: TextStyle(
            fontSize: 32,
            letterSpacing: -1.0,
            fontWeight: FontWeight.w800,
            color: colorScheme.onSurface,
          ),
          headlineMedium: TextStyle(
            fontSize: 28,
            letterSpacing: -0.55,
            fontWeight: FontWeight.w700,
            color: colorScheme.onSurface,
          ),
          headlineSmall: TextStyle(
            fontSize: 24,
            letterSpacing: -0.55,
            fontWeight: FontWeight.w700,
            color: colorScheme.onSurface,
          ),
          titleLarge: TextStyle(
            fontSize: 22,
            letterSpacing: -0.55,
            fontWeight: FontWeight.w700,
            color: colorScheme.onSurface,
          ),
          titleMedium: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: colorScheme.onSurface,
          ),
          titleSmall: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: colorScheme.onSurface,
          ),
          labelLarge: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.1,
            color: colorScheme.onSurface,
          ),
          bodyLarge: baseTypography.bodyLarge?.copyWith(height: 1.48),
          bodyMedium: baseTypography.bodyMedium?.copyWith(height: 1.45),
        )
        .apply(fontFamily: 'Manrope');

    final overlayStyle = brightness == Brightness.dark
        ? SystemUiOverlayStyle.light
        : SystemUiOverlayStyle.dark;

    return ThemeData(
      useMaterial3: true,
      fontFamily: 'Manrope',
      brightness: brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: colorScheme.surface,
      textTheme: textTheme,
      dividerTheme: DividerThemeData(
          color: colorScheme.outlineVariant, thickness: 0.6, space: 1),
      listTileTheme: const ListTileThemeData(
          horizontalTitleGap: 14, minVerticalPadding: 12),
      searchBarTheme: SearchBarThemeData(
        backgroundColor: WidgetStatePropertyAll(colorScheme.surfaceContainer),
        elevation: const WidgetStatePropertyAll(0),
        shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
        constraints: const BoxConstraints(minHeight: 50, maxHeight: 50),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        margin: EdgeInsets.zero,
        color: colorScheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(
            color: colorScheme.outlineVariant.withValues(alpha: 0.45),
          ),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
          textStyle: textTheme.labelLarge?.copyWith(
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 15),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
          side: BorderSide(color: colorScheme.outlineVariant),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colorScheme.surfaceContainerHigh,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide(
            color: colorScheme.outlineVariant.withValues(alpha: 0.45),
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide(color: colorScheme.primary, width: 2),
        ),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 18, vertical: 17),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: colorScheme.surfaceContainerLow,
        selectedColor: colorScheme.secondaryContainer,
        labelStyle:
            textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w600),
        side: BorderSide(
          color: colorScheme.outlineVariant.withValues(alpha: 0.45),
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 68,
        elevation: 0,
        backgroundColor: colorScheme.surfaceContainer,
        indicatorColor: colorScheme.secondaryContainer,
        indicatorShape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
        ),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          return TextStyle(
            fontSize: 11,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w700
                : FontWeight.w500,
            color: states.contains(WidgetState.selected)
                ? colorScheme.onSecondaryContainer
                : colorScheme.onSurfaceVariant,
          );
        }),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        showDragHandle: true,
        backgroundColor: colorScheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: colorScheme.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(28),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: colorScheme.inverseSurface,
        contentTextStyle: TextStyle(color: colorScheme.onInverseSurface),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
      ),
      appBarTheme: AppBarTheme(
        centerTitle: false,
        titleTextStyle: textTheme.titleLarge
            ?.copyWith(fontSize: 20, fontWeight: FontWeight.w800),
        toolbarHeight: 64,
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: colorScheme.surface.withValues(alpha: 0.76),
        foregroundColor: colorScheme.onSurface,
        surfaceTintColor: Colors.transparent,
        systemOverlayStyle: overlayStyle.copyWith(
          statusBarColor: Colors.transparent,
          systemNavigationBarColor: colorScheme.surface,
          statusBarIconBrightness: brightness == Brightness.dark
              ? Brightness.light
              : Brightness.dark,
          systemNavigationBarIconBrightness: brightness == Brightness.dark
              ? Brightness.light
              : Brightness.dark,
        ),
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        },
      ),
    );
  }
}
