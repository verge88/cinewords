import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../providers/theme_provider.dart';

/// Языки интерфейса, доступные в приложении.
enum AppLanguage { ru, en }

extension AppLanguageX on AppLanguage {
  Locale get locale => Locale(name);

  /// Название языка на нём самом — показывается в списке выбора.
  String get nativeName => switch (this) {
        AppLanguage.ru => 'Русский',
        AppLanguage.en => 'English',
      };
}

/// Строки интерфейса. Чтобы добавить новый язык, реализуйте [AppStrings]
/// и добавьте его в [_AppStringsDelegate.load].
abstract class AppStrings {
  const AppStrings();

  static AppStrings of(BuildContext context) =>
      Localizations.of<AppStrings>(context, AppStrings)!;

  static const LocalizationsDelegate<AppStrings> delegate =
      _AppStringsDelegate();

  String get appTitle;

  String get cancel;
  String get save;
  String get done;

  String get profileTitle;
  String get defaultUserName;
  String get statisticsTitle;
  String get dailyGoalTitle;
  String get settingsTitle;
  String get nativeLanguage;
  String get nativeLanguageValue;
  String get interfaceLanguage;
  String get favorites;
  String get savedVideos;
  String get appearanceMode;
  String get colorScheme;
  String get colorSchemeDisabledMonochrome;
  String get signOutTitle;
  String get signOutMessage;
  String get signOut;

  String get minutesShort;
  String get minutesLong;

  String minutesPerDay(int minutes);
  String wordsAddedToday(int count);
  String wordsReviewedToday(int count);
  String dailyGoalSubtitle(int minutes);

  String themeModeLabel(AppThemeMode mode);
  String paletteLabel(AppColorPalette palette);
  String paletteDescription(AppColorPalette palette);

  String languageName(AppLanguage language);
}

class _AppStringsDelegate extends LocalizationsDelegate<AppStrings> {
  const _AppStringsDelegate();

  @override
  bool isSupported(Locale locale) =>
      AppLanguage.values.any((language) => language.name == locale.languageCode);

  @override
  Future<AppStrings> load(Locale locale) => SynchronousFuture(
        locale.languageCode == AppLanguage.en.name
            ? const AppStringsEn()
            : const AppStringsRu(),
      );

  @override
  bool shouldReload(_AppStringsDelegate old) => false;
}

class AppStringsRu extends AppStrings {
  const AppStringsRu();

  @override
  String get appTitle => 'CineWords';

  @override
  String get cancel => 'Отмена';
  @override
  String get save => 'Сохранить';
  @override
  String get done => 'Готово';

  @override
  String get profileTitle => 'Профиль';
  @override
  String get defaultUserName => 'Пользователь CineWords';
  @override
  String get statisticsTitle => 'Статистика';
  @override
  String get dailyGoalTitle => 'Цель дня';
  @override
  String get settingsTitle => 'Настройки';
  @override
  String get nativeLanguage => 'Родной язык';
  @override
  String get nativeLanguageValue => 'Русский';
  @override
  String get interfaceLanguage => 'Язык интерфейса';
  @override
  String get favorites => 'Избранное';
  @override
  String get savedVideos => 'Сохранённые видео';
  @override
  String get appearanceMode => 'Режим оформления';
  @override
  String get colorScheme => 'Цветовая схема';
  @override
  String get colorSchemeDisabledMonochrome =>
      'Не используется в чёрно-белом режиме';
  @override
  String get signOutTitle => 'Выйти из аккаунта?';
  @override
  String get signOutMessage => 'Для продолжения потребуется войти снова.';
  @override
  String get signOut => 'Выйти';

  @override
  String get minutesShort => 'мин';
  @override
  String get minutesLong => 'минут';

  @override
  String minutesPerDay(int minutes) => '$minutes минут в день';
  @override
  String wordsAddedToday(int count) => '$count слов добавлено сегодня';
  @override
  String wordsReviewedToday(int count) => '$count слов повторено сегодня';
  @override
  String dailyGoalSubtitle(int minutes) => '$minutes минут';

  @override
  String themeModeLabel(AppThemeMode mode) => switch (mode) {
        AppThemeMode.system => 'Как в системе',
        AppThemeMode.light => 'Светлая',
        AppThemeMode.dark => 'Тёмная',
        AppThemeMode.monochrome => 'Чёрно-белая',
      };

  @override
  String paletteLabel(AppColorPalette palette) => switch (palette) {
        AppColorPalette.systemDynamic => 'Цвета системы',
        AppColorPalette.violet => 'Violet',
        AppColorPalette.ocean => 'Ocean',
        AppColorPalette.forest => 'Forest',
        AppColorPalette.sunset => 'Sunset',
      };

  @override
  String paletteDescription(AppColorPalette palette) => switch (palette) {
        AppColorPalette.systemDynamic =>
          'Dynamic Color на Android, Violet на остальных устройствах',
        AppColorPalette.violet => 'Фиолетовая палитра CineWords',
        AppColorPalette.ocean => 'Холодная синяя палитра',
        AppColorPalette.forest => 'Спокойная зелёная палитра',
        AppColorPalette.sunset => 'Тёплая терракотовая палитра',
      };

  @override
  String languageName(AppLanguage language) => language.nativeName;
}

class AppStringsEn extends AppStrings {
  const AppStringsEn();

  @override
  String get appTitle => 'CineWords';

  @override
  String get cancel => 'Cancel';
  @override
  String get save => 'Save';
  @override
  String get done => 'Done';

  @override
  String get profileTitle => 'Profile';
  @override
  String get defaultUserName => 'CineWords user';
  @override
  String get statisticsTitle => 'Statistics';
  @override
  String get dailyGoalTitle => 'Daily goal';
  @override
  String get settingsTitle => 'Settings';
  @override
  String get nativeLanguage => 'Native language';
  @override
  String get nativeLanguageValue => 'Русский';
  @override
  String get interfaceLanguage => 'Interface language';
  @override
  String get favorites => 'Favorites';
  @override
  String get savedVideos => 'Saved videos';
  @override
  String get appearanceMode => 'Appearance';
  @override
  String get colorScheme => 'Color scheme';
  @override
  String get colorSchemeDisabledMonochrome =>
      'Not used in monochrome mode';
  @override
  String get signOutTitle => 'Sign out?';
  @override
  String get signOutMessage => 'You will need to sign in again to continue.';
  @override
  String get signOut => 'Sign out';

  @override
  String get minutesShort => 'min';
  @override
  String get minutesLong => 'minutes';

  @override
  String minutesPerDay(int minutes) => '$minutes minutes per day';
  @override
  String wordsAddedToday(int count) => '$count words added today';
  @override
  String wordsReviewedToday(int count) => '$count words reviewed today';
  @override
  String dailyGoalSubtitle(int minutes) => '$minutes minutes';

  @override
  String themeModeLabel(AppThemeMode mode) => switch (mode) {
        AppThemeMode.system => 'System',
        AppThemeMode.light => 'Light',
        AppThemeMode.dark => 'Dark',
        AppThemeMode.monochrome => 'Monochrome',
      };

  @override
  String paletteLabel(AppColorPalette palette) => switch (palette) {
        AppColorPalette.systemDynamic => 'System colors',
        AppColorPalette.violet => 'Violet',
        AppColorPalette.ocean => 'Ocean',
        AppColorPalette.forest => 'Forest',
        AppColorPalette.sunset => 'Sunset',
      };

  @override
  String paletteDescription(AppColorPalette palette) => switch (palette) {
        AppColorPalette.systemDynamic =>
          'Dynamic Color on Android, Violet on other devices',
        AppColorPalette.violet => 'Violet palette of CineWords',
        AppColorPalette.ocean => 'Cool blue palette',
        AppColorPalette.forest => 'Calm green palette',
        AppColorPalette.sunset => 'Warm terracotta palette',
      };

  @override
  String languageName(AppLanguage language) => language.nativeName;
}
