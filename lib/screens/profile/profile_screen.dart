import 'package:cinewords/config/supabase_config.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:provider/provider.dart';

import '../../l10n/app_strings.dart';
import '../../models/user_progress.dart';
import '../../providers/auth_provider.dart';
import '../../providers/locale_provider.dart';
import '../../providers/theme_provider.dart';
import '../../providers/movie_player_preference.dart';
import '../../providers/vocabulary_provider.dart';
import '../../services/supabase_service.dart';
import '../../widgets/tab_chrome.dart';
import '../../widgets/stats_bento.dart';
import '../catalog/favorites_screen.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  UserProgress _progress = const UserProgress();
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadProgress();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<VocabularyProvider>().loadAll();
    });
  }

  Future<void> _loadProgress() async {
    try {
      final progress = await SupabaseService.getUserProgress();
      if (mounted) {
        setState(() {
          _progress = progress;
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final tt = theme.textTheme;
    final auth = context.watch<AuthProvider>();
    final s = AppStrings.of(context);

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            toolbarHeight: 72,
            titleSpacing: 20,
            flexibleSpace: const FrostedHeader(),
            title: TabHeading(s.profileTitle),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            sliver: SliverList(
              delegate: SliverChildListDelegate([
                Card(
                  color: cs.surface,
                  shape: const RoundedRectangleBorder(),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 34,
                          backgroundColor: cs.primary,
                          child: Text(
                            auth.displayName.isNotEmpty
                                ? auth.displayName.characters.first
                                    .toUpperCase()
                                : '?',
                            style: tt.headlineMedium?.copyWith(
                              color: cs.onPrimary,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        const SizedBox(width: 20),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                auth.displayName.isEmpty
                                    ? s.defaultUserName
                                    : auth.displayName,
                                style: tt.titleLarge?.copyWith(
                                  color: cs.onSurface,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              if (auth.user?.email?.isNotEmpty ?? false) ...[
                                const SizedBox(height: 4),
                                Text(
                                  auth.user?.email ?? '',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: tt.bodyMedium?.copyWith(
                                    color: cs.onSurface.withValues(alpha: 0.72),
                                  ),
                                ),
                              ],
                              const SizedBox(height: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: cs.onSurface.withValues(alpha: 0.10),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  auth.profile?['english_level']
                                          ?.toString()
                                          .replaceAll('_', ' ')
                                          .toUpperCase() ??
                                      '—',
                                  style: tt.labelSmall?.copyWith(
                                    color: cs.onSurface,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ).animate().fadeIn().slideY(begin: 0.1),
                const SizedBox(height: 24),
                Text(s.statisticsTitle, style: tt.titleLarge)
                    .animate(delay: 100.ms)
                    .fadeIn(),
                const SizedBox(height: 12),
                if (_isLoading)
                  const Center(child: CircularProgressIndicator())
                else
                  _ProfileStatsBento(progress: _progress)
                      .animate(delay: 200.ms)
                      .fadeIn()
                      .slideY(begin: 0.1),
                const SizedBox(height: 24),
                Card(
                    child: InkWell(
                        onTap: () => _showGoalDialog(context),
                        borderRadius: BorderRadius.circular(24),
                        child: Padding(
                            padding: const EdgeInsets.all(18),
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(children: [
                                    Expanded(
                                        child: Text(s.dailyGoalTitle,
                                            style: tt.titleMedium)),
                                    Icon(Icons.edit_outlined,
                                        size: 18, color: cs.onSurfaceVariant),
                                  ]),
                                  const SizedBox(height: 12),
                                  Text(
                                      '${_progress.todayMinutes} / ${_progress.dailyGoalMinutes} ${s.minutesShort}   ·   ${(_progress.dailyProgressPercent * 100).round()}%',
                                      style: tt.titleMedium),
                                  const SizedBox(height: 10),
                                  LinearProgressIndicator(
                                      value: _progress.dailyProgressPercent,
                                      minHeight: 7,
                                      borderRadius: BorderRadius.circular(8),
                                      backgroundColor:
                                          cs.surfaceContainerHighest),
                                  const SizedBox(height: 12),
                                  Wrap(spacing: 16, runSpacing: 6, children: [
                                    Text(
                                        s.wordsAddedToday(_progress.todayWords),
                                        style: tt.bodySmall),
                                    Text(
                                        s.wordsReviewedToday(
                                            _progress.todayReviewed),
                                        style: tt.bodySmall),
                                  ]),
                                ])))),
                const SizedBox(height: 28),
                Text(s.settingsTitle, style: tt.titleLarge)
                    .animate(delay: 400.ms)
                    .fadeIn(),
                const SizedBox(height: 12),
                Card(
                    clipBehavior: Clip.antiAlias,
                    child: Column(children: [
                      _SettingsTile(
                        icon: Icons.translate_rounded,
                        title: s.nativeLanguage,
                        subtitle: s.nativeLanguageValue,
                        onTap: () {},
                      ),
                      Consumer<LocaleProvider>(
                        builder: (context, localeProvider, _) => _SettingsTile(
                          icon: Icons.language_rounded,
                          title: s.interfaceLanguage,
                          subtitle: s.languageName(localeProvider.language),
                          onTap: () => _showLanguageDialog(context),
                        ),
                      ),
                      _SettingsTile(
                        icon: Icons.timer_outlined,
                        title: s.dailyGoalTitle,
                        subtitle:
                            s.dailyGoalSubtitle(_progress.dailyGoalMinutes),
                        onTap: () => _showGoalDialog(context),
                      ),
                      _SettingsTile(
                        icon: Icons.favorite_rounded,
                        title: s.favorites,
                        subtitle: s.savedVideos,
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (_) => const FavoritesScreen()),
                        ),
                      ),
                    ])),
                const SizedBox(height: 12),
                Card(
                    clipBehavior: Clip.antiAlias,
                    child: Column(children: [
                      const MoviePlayerSetting(),
                      Consumer<ThemeProvider>(
                        builder: (context, themeProvider, _) => _SettingsTile(
                          icon: Icons.brightness_6_outlined,
                          title: s.appearanceMode,
                          subtitle: s.themeModeLabel(themeProvider.themeMode),
                          onTap: () => _showAppearanceDialog(context),
                        ),
                      ),
                      Consumer<ThemeProvider>(
                        builder: (context, themeProvider, _) => _SettingsTile(
                          icon: Icons.palette_outlined,
                          title: s.colorScheme,
                          subtitle: themeProvider.isMonochrome
                              ? s.colorSchemeDisabledMonochrome
                              : s.paletteLabel(themeProvider.colorPalette),
                          onTap: () => _showPaletteDialog(context),
                        ),
                      ),
                    ])),
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  onPressed: () async {
                    final confirm = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: Text(s.signOutTitle),
                        content: Text(s.signOutMessage),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx, false),
                            child: Text(s.cancel),
                          ),
                          FilledButton(
                            onPressed: () => Navigator.pop(ctx, true),
                            child: Text(s.signOut),
                          ),
                        ],
                      ),
                    );

                    if (confirm == true && context.mounted) {
                      await auth.signOut();
                    }
                  },
                  icon: const Icon(Icons.logout_rounded),
                  label: Text(s.signOut),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: cs.error,
                    side: BorderSide(
                      color: cs.error.withValues(alpha: 0.5),
                    ),
                    minimumSize: const Size(double.infinity, 52),
                  ),
                ).animate(delay: 500.ms).fadeIn(),
                const SizedBox(height: 40),
              ]),
            ),
          ),
        ],
      ),
    );
  }

  void _showGoalDialog(BuildContext context) {
    var goal = _progress.dailyGoalMinutes;

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final s = AppStrings.of(ctx);

          return AlertDialog(
            title: Text(s.dailyGoalTitle),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  s.minutesPerDay(goal),
                  style: Theme.of(ctx).textTheme.headlineSmall,
                ),
                const SizedBox(height: 16),
                Slider(
                  value: goal.toDouble(),
                  min: 5,
                  max: 120,
                  divisions: 23,
                  label: '$goal ${s.minutesShort}',
                  onChanged: (value) =>
                      setDialogState(() => goal = value.round()),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(s.cancel),
              ),
              FilledButton(
                onPressed: () async {
                  Navigator.pop(ctx);
                  await SupabaseConfig.supabase
                      .from('profiles')
                      .update({'daily_goal_minutes': goal}).eq(
                    'id',
                    SupabaseConfig.userId!,
                  );
                  _loadProgress();
                },
                child: Text(s.save),
              ),
            ],
          );
        },
      ),
    );
  }

  void _showLanguageDialog(BuildContext context) {
    final provider = context.read<LocaleProvider>();

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final s = AppStrings.of(ctx);

          return AlertDialog(
            title: Text(s.interfaceLanguage),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final language in AppLanguage.values)
                  RadioListTile<AppLanguage>(
                    contentPadding: EdgeInsets.zero,
                    title: Text(s.languageName(language)),
                    value: language,
                    groupValue: provider.language,
                    onChanged: (value) {
                      if (value == null) return;
                      provider.setLanguage(value);
                      setDialogState(() {});
                    },
                  ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(s.done),
              ),
            ],
          );
        },
      ),
    );
  }

  void _showAppearanceDialog(BuildContext context) {
    final provider = context.read<ThemeProvider>();

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final s = AppStrings.of(ctx);

          return AlertDialog(
            title: Text(s.appearanceMode),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final mode in AppThemeMode.values)
                  RadioListTile<AppThemeMode>(
                    contentPadding: EdgeInsets.zero,
                    title: Text(s.themeModeLabel(mode)),
                    value: mode,
                    groupValue: provider.themeMode,
                    onChanged: (value) {
                      if (value == null) return;
                      provider.setThemeMode(value);
                      setDialogState(() {});
                    },
                  ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(s.done),
              ),
            ],
          );
        },
      ),
    );
  }

  void _showPaletteDialog(BuildContext context) {
    final provider = context.read<ThemeProvider>();

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final cs = Theme.of(ctx).colorScheme;
          final s = AppStrings.of(ctx);

          return AlertDialog(
            title: Text(s.colorScheme),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final palette in AppColorPalette.values)
                      RadioListTile<AppColorPalette>(
                        contentPadding: EdgeInsets.zero,
                        value: palette,
                        groupValue: provider.colorPalette,
                        secondary: Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color: palette == AppColorPalette.systemDynamic
                                ? cs.primary
                                : palette.seedColor,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: cs.outlineVariant,
                            ),
                          ),
                        ),
                        title: Text(s.paletteLabel(palette)),
                        subtitle: Text(s.paletteDescription(palette)),
                        onChanged: (value) {
                          if (value == null) return;
                          provider.setColorPalette(value);
                          setDialogState(() {});
                        },
                      ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(s.done),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _ProfileStatsBento extends StatelessWidget {
  const _ProfileStatsBento({required this.progress});

  final UserProgress progress;

  @override
  Widget build(BuildContext context) {
    final counts = context.select<VocabularyProvider, _ProfileVocabCounts>(
      (provider) => _ProfileVocabCounts(
        newCount: provider.newCount,
        learning: provider.learningCount,
      ),
    );

    return StatsBento(
      progress: progress,
      newCount: counts.newCount,
      learningCount: counts.learning,
    );
  }
}

class _ProfileVocabCounts {
  const _ProfileVocabCounts({
    required this.newCount,
    required this.learning,
  });

  final int newCount;
  final int learning;

  @override
  bool operator ==(Object other) =>
      other is _ProfileVocabCounts &&
      other.newCount == newCount &&
      other.learning == learning;

  @override
  int get hashCode => Object.hash(newCount, learning);
}

class _SettingsTile extends StatelessWidget {
  const _SettingsTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return ListTile(
      leading: Icon(icon, color: cs.onSurface, size: 22),
      title: Text(title, style: Theme.of(context).textTheme.titleSmall),
      subtitle: Text(subtitle,
          style: Theme.of(context)
              .textTheme
              .bodySmall
              ?.copyWith(color: cs.onSurfaceVariant)),
      trailing: Icon(Icons.chevron_right_rounded, size: 20, color: cs.outline),
      onTap: onTap,
    );
  }
}

class MoviePlayerSetting extends StatelessWidget {
  const MoviePlayerSetting({super.key});

  @override
  Widget build(BuildContext context) {
    final preference = context.watch<MoviePlayerPreference>();
    final en = Localizations.localeOf(context).languageCode == 'en';
    final title = en ? 'Movie and series player' : 'Плеер фильмов и сериалов';
    final source = en ? 'Source player' : 'Плеер источника';
    return _SettingsTile(
      icon: Icons.smart_display_outlined,
      title: title,
      subtitle: preference.useSource ? source : 'CineWords',
      onTap: () async {
        final selected = await showModalBottomSheet<bool>(
          context: context,
          showDragHandle: true,
          useSafeArea: true,
          builder: (sheet) => SafeArea(
            child: ListView(shrinkWrap: true, children: [
              Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                  child:
                      Text(title, style: Theme.of(sheet).textTheme.titleLarge)),
              for (final external in [false, true])
                ListTile(
                  leading:
                      Icon(external ? Icons.public : Icons.play_circle_outline),
                  title: Text(external ? source : 'CineWords'),
                  subtitle: Text(external
                      ? (en
                          ? 'Original controls and subtitles'
                          : 'Управление и субтитры самого источника')
                      : (en
                          ? 'Interactive lines, translation and replay'
                          : 'Интерактивные реплики, перевод и повтор')),
                  selected: external == preference.useSource,
                  trailing: external == preference.useSource
                      ? const Icon(Icons.check_circle)
                      : null,
                  onTap: () => Navigator.pop(sheet, external),
                ),
            ]),
          ),
        );
        if (selected == null || !context.mounted) return;
        final saved = await preference.setUseSource(selected);
        if (!saved && context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: Text(en
                  ? 'Could not save player choice'
                  : 'Не удалось сохранить выбор плеера')));
        }
      },
    );
  }
}
