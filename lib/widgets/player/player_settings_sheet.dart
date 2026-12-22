import 'dart:ui' show ImageFilter;
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'native_tracks.dart';
import 'package:provider/provider.dart';
import '../../providers/player_provider.dart';

class PlayerSettingsSheet extends StatefulWidget {
  final Player? player;
  final Future<void> Function(String? quality)? onQualityChanged;

  final ValueChanged<double>? onSpeedChanged;
  const PlayerSettingsSheet(
      {super.key, this.player, this.onQualityChanged, this.onSpeedChanged});

  @override
  State<PlayerSettingsSheet> createState() => _PlayerSettingsSheetState();
}

class _PlayerSettingsSheetState extends State<PlayerSettingsSheet> {
  late final _audio = widget.player == null
      ? <AudioTrack>[]
      : audioTracks(widget.player!.state.tracks);
  int _tabIndex = 0;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final pp = context.watch<PlayerProvider>();
    final isLandscape =
        MediaQuery.of(context).orientation == Orientation.landscape;

    return SafeArea(
      child: ClipRRect(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
              child: Container(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(context).size.height *
                      (isLandscape ? 0.8 : 0.6),
                ),
                padding: EdgeInsets.only(
                  top: 8,
                  left: 16,
                  right: 16,
                  bottom: MediaQuery.of(context).viewInsets.bottom +
                      (isLandscape ? 8 : 24),
                ),
                decoration: BoxDecoration(
                  color: cs.surface.withValues(alpha: .78),
                  borderRadius:
                      const BorderRadius.vertical(top: Radius.circular(24)),
                ),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Handle/Indicator
                      Center(
                        child: Container(
                          width: 40,
                          height: 4,
                          margin: const EdgeInsets.symmetric(vertical: 8),
                          decoration: BoxDecoration(
                            color: cs.outlineVariant,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      // Tabs
                      Wrap(
                        alignment: WrapAlignment.spaceEvenly,
                        children: [
                          if (_audio.length > 1)
                            _TabButton(
                                icon: Icons.audiotrack_rounded,
                                label: 'Звук',
                                isActive: _tabIndex == 3,
                                onTap: () => setState(() => _tabIndex = 3)),
                          _TabButton(
                            icon: Icons.high_quality_rounded,
                            label: 'Качество',
                            isActive: _tabIndex == 0,
                            onTap: () => setState(() => _tabIndex = 0),
                          ),
                          _TabButton(
                            icon: Icons.speed_rounded,
                            label: 'Скорость',
                            isActive: _tabIndex == 1,
                            onTap: () => setState(() => _tabIndex = 1),
                          ),
                          _TabButton(
                            icon: Icons.subtitles_rounded,
                            label: 'Субтитры',
                            isActive: _tabIndex == 2,
                            onTap: () => setState(() => _tabIndex = 2),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      // Content
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 200),
                        child: _buildContent(pp),
                      ),
                    ],
                  ),
                ),
              ))),
    );
  }

  Widget _buildContent(PlayerProvider pp) {
    switch (_tabIndex) {
      case 3:
        final player = widget.player!;
        return Column(mainAxisSize: MainAxisSize.min, children: [
          for (final track in _audio)
            ListTile(
              selected: track.id == player.state.track.audio.id,
              title:
                  Text(track.title ?? track.language ?? 'Дорожка ${track.id}'),
              trailing: track.id == player.state.track.audio.id
                  ? const Icon(Icons.check_rounded)
                  : null,
              onTap: () async {
                try {
                  await player.setAudioTrack(track);
                  if (mounted) Navigator.pop(context);
                } catch (_) {
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                        content: Text('Не удалось сменить звуковую дорожку')));
                  }
                }
              },
            )
        ]);
      case 0:
        return _QualityTab(
            pp: pp,
            player: widget.player,
            onQualityChanged: widget.onQualityChanged);
      case 1:
        return _SpeedTab(pp: pp, onSpeedChanged: widget.onSpeedChanged);
      case 2:
        return _SubtitlesTab(pp: pp);
      default:
        return const SizedBox.shrink();
    }
  }
}

class _TabButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool isActive;
  final VoidCallback onTap;

  const _TabButton({
    required this.icon,
    required this.label,
    required this.isActive,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final color = isActive ? cs.surface : cs.onSurfaceVariant;
    return Material(
        color: isActive ? cs.onSurface : Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.all(8.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, color: color),
                const SizedBox(height: 4),
                Text(label,
                    style: TextStyle(
                        color: color,
                        fontSize: 13,
                        fontWeight:
                            isActive ? FontWeight.w600 : FontWeight.normal)),
              ],
            ),
          ),
        ));
  }
}

class _QualityTab extends StatelessWidget {
  final PlayerProvider pp;
  final Future<void> Function(String? quality)? onQualityChanged;

  final Player? player;
  const _QualityTab({
    this.player,
    required this.pp,
    this.onQualityChanged,
  });

  @override
  Widget build(BuildContext context) {
    final manualQualities = pp.availableQualities
        .where(
          (quality) => quality.isNotEmpty && quality.toLowerCase() != 'auto',
        )
        .toSet()
        .toList()
      ..sort((a, b) {
        final aHeight = int.tryParse(a.replaceAll('p', '')) ?? 0;
        final bHeight = int.tryParse(b.replaceAll('p', '')) ?? 0;

        return bHeight.compareTo(aHeight);
      });

    final native = player;
    final tracks = native == null
        ? <String, VideoTrack>{}
        : videoLevels(native.state.tracks);
    if (manualQualities.isEmpty && tracks.isNotEmpty && native != null) {
      return Column(mainAxisSize: MainAxisSize.min, children: [
        for (final key in <String?>[null, ...tracks.keys])
          RadioListTile<String?>(
              value: key,
              groupValue: tracks.entries
                  .where((e) => e.value.id == native.state.track.video.id)
                  .firstOrNull
                  ?.key,
              title: Text(key ?? 'Автоматически'),
              onChanged: (value) async {
                try {
                  await native.setVideoTrack(
                      value == null ? VideoTrack.auto() : tracks[value]!);
                  if (context.mounted) Navigator.pop(context);
                } catch (_) {
                  if (context.mounted)
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                        content: Text('Не удалось изменить качество')));
                }
              }),
      ]);
    }
    if (manualQualities.isEmpty || onQualityChanged == null) {
      return const Padding(
          padding: EdgeInsets.all(16),
          child: Text('Источник не передал варианты качества.'));
    }
    final qualities = <String?>[
      if (pp.qualityAuto) null,
      ...manualQualities,
    ];

    return Column(
      key: const ValueKey('quality'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: qualities.map((quality) {
        return RadioListTile<String?>(
          value: quality,
          groupValue: pp.selectedQuality,
          title: Text(
            quality ?? 'Автоматически',
          ),
          activeColor: Theme.of(context).colorScheme.primary,
          onChanged: (value) {
            Navigator.pop(context);
            onQualityChanged?.call(value);
          },
        );
      }).toList(),
    );
  }
}

class _SpeedTab extends StatelessWidget {
  final PlayerProvider pp;

  final ValueChanged<double>? onSpeedChanged;
  const _SpeedTab({required this.pp, this.onSpeedChanged});

  @override
  Widget build(BuildContext context) {
    final speeds = [0.25, 0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0];

    return Padding(
      key: const ValueKey('speed'),
      padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        alignment: WrapAlignment.center,
        children: speeds.map((s) {
          final isSelected = pp.playbackSpeed == s;
          return ChoiceChip(
            label: Text('${s}x'),
            selected: isSelected,
            onSelected: (selected) {
              if (selected) {
                pp.setPlaybackSpeed(s);
                onSpeedChanged?.call(s);
              }
            },
          );
        }).toList(),
      ),
    );
  }
}

class _SubtitlesTab extends StatelessWidget {
  final PlayerProvider pp;

  const _SubtitlesTab({required this.pp});

  @override
  Widget build(BuildContext context) {
    return Column(
      key: const ValueKey('subtitles'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final mode in SubtitleDisplayMode.values)
                ChoiceChip(
                  label: Text(switch (mode) {
                    SubtitleDisplayMode.both => 'EN + RU',
                    SubtitleDisplayMode.english => 'English',
                    SubtitleDisplayMode.russian => 'Русский',
                    SubtitleDisplayMode.hidden => 'Без субтитров',
                  }),
                  selected: pp.subtitleDisplayMode == mode,
                  onSelected: (_) => pp.setSubtitleDisplayMode(mode),
                ),
            ],
          ),
        ),
        const Divider(),
        Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
                onPressed: () {
                  pp.setSubtitleScale(1);
                  pp.setSubtitleBottomPadding(80);
                },
                icon: const Icon(Icons.restart_alt_rounded),
                label: const Text('Сбросить размер и высоту'))),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
          child: Text('Размер текста'),
        ),
        Slider(
          value: pp.subtitleScale,
          min: 0.5,
          max: 2.0,
          divisions: 6,
          label: '${pp.subtitleScale}x',
          onChanged: (v) => pp.setSubtitleScale(v),
        ),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
          child: Text('Высота субтитров'),
        ),
        Slider(
          value: pp.subtitleBottomPadding,
          min: 20,
          max: 300,
          onChanged: (v) => pp.setSubtitleBottomPadding(v),
        ),
      ],
    );
  }
}
