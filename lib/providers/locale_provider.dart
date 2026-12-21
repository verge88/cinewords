import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/app_strings.dart';

class LocaleProvider extends ChangeNotifier {
  static const String _languageKey = 'preferred_language';

  AppLanguage _language = AppLanguage.ru;

  LocaleProvider() {
    _loadPreferences();
  }

  AppLanguage get language => _language;

  Locale get locale => _language.locale;

  Future<void> setLanguage(AppLanguage language) async {
    if (_language == language) return;
    _language = language;
    notifyListeners();

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_languageKey, language.name);
  }

  Future<void> _loadPreferences() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_languageKey);
      if (saved == null) return;

      final language = AppLanguage.values.firstWhere(
        (value) => value.name == saved,
        orElse: () => AppLanguage.ru,
      );
      if (_language == language) return;
      _language = language;
      notifyListeners();
    } catch (_) {
      // Оставляем русский язык по умолчанию, если prefs недоступны.
    }
  }
}
