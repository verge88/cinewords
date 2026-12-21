import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum AppThemeMode { system, light, dark, monochrome }

enum AppColorPalette { systemDynamic, violet, ocean, forest, sunset }

extension AppColorPaletteX on AppColorPalette {
  Color get seedColor => switch (this) {
        AppColorPalette.systemDynamic => const Color(0xFF6750A4),
        AppColorPalette.violet => const Color(0xFF6750A4),
        AppColorPalette.ocean => const Color(0xFF00639B),
        AppColorPalette.forest => const Color(0xFF386A20),
        AppColorPalette.sunset => const Color(0xFF9C4232),
      };
}

class ThemeProvider extends ChangeNotifier {
  static const String _themeKey = 'preferred_theme_mode';
  static const String _paletteKey = 'preferred_color_palette';

  AppThemeMode _themeMode = AppThemeMode.monochrome;
  AppColorPalette _colorPalette = AppColorPalette.systemDynamic;

  ThemeProvider() {
    _loadPreferences();
  }

  AppThemeMode get themeMode => _themeMode;
  AppColorPalette get colorPalette => _colorPalette;
  Color get seedColor => _colorPalette.seedColor;

  bool get isMonochrome => _themeMode == AppThemeMode.monochrome;

  ThemeMode get flutterThemeMode => switch (_themeMode) {
        AppThemeMode.light => ThemeMode.light,
        AppThemeMode.dark => ThemeMode.dark,
        AppThemeMode.monochrome => ThemeMode.dark,
        AppThemeMode.system => ThemeMode.system,
      };

  Future<void> setThemeMode(AppThemeMode mode) async {
    if (_themeMode == mode) return;
    _themeMode = mode;
    notifyListeners();

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_themeKey, mode.name);
  }

  Future<void> setColorPalette(AppColorPalette palette) async {
    if (_colorPalette == palette) return;
    _colorPalette = palette;
    notifyListeners();

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_paletteKey, palette.name);
  }

  Future<void> _loadPreferences() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedMode = prefs.getString(_themeKey);
      final savedPalette = prefs.getString(_paletteKey);

      final previous = (_themeMode, _colorPalette);
      if (savedMode != null) {
        _themeMode = AppThemeMode.values.firstWhere(
          (value) => value.name == savedMode,
          orElse: () => AppThemeMode.system,
        );
      }

      if (savedPalette != null) {
        _colorPalette = AppColorPalette.values.firstWhere(
          (value) => value.name == savedPalette,
          orElse: () => AppColorPalette.systemDynamic,
        );
      }

      if (previous != (_themeMode, _colorPalette)) notifyListeners();
    } catch (_) {
      // Оставляем безопасные значения по умолчанию, если prefs недоступны.
    }
  }
}
