import 'package:flutter/material.dart';
import 'player_glass.dart';

typedef MovieTimeline = ({Duration position, Duration duration, double speed});

class MoviePlaybackPill extends StatefulWidget {
  const MoviePlaybackPill({
    super.key,
    required this.isPlaying,
    required this.onFullscreen,
    this.isFullscreen = false,
    this.onPlayPause,
    this.onSeekBack,
    this.onSeekForward,
    this.onLineStart,
    this.onPrevious,
    this.onNext,
    this.onSeek,
    this.onSpeed,
    this.onSettings,
    this.muted = false,
    this.onMute,
    this.onCaptions,
    this.onMenuOpen,
    this.onMenuClose,
    this.captions = 'EN + RU',
    this.timeline,
    this.buffered,
  });

  final bool isPlaying;
  final bool muted;
  final VoidCallback? onMute;
  final bool isFullscreen;
  final VoidCallback? onSettings;
  final VoidCallback? onPlayPause, onSeekBack, onSeekForward, onLineStart;
  final VoidCallback? onPrevious, onNext, onCaptions;
  final VoidCallback onFullscreen;
  final VoidCallback? onMenuOpen, onMenuClose;
  final ValueChanged<Duration>? onSeek;
  final ValueChanged<double>? onSpeed;
  final String captions;
  final ValueNotifier<MovieTimeline>? timeline;
  final ValueNotifier<Duration>? buffered;

  @override
  State<MoviePlaybackPill> createState() => _MoviePlaybackPillState();
}

class _MoviePlaybackPillState extends State<MoviePlaybackPill> {
  static final _emptyBuffer = ValueNotifier(Duration.zero);
  double? _preview;
  bool _remaining = false;

  String _clock(Duration d) {
    String pad(int n) => n.toString().padLeft(2, '0');
    final hours = d.inHours == 0 ? '' : '${d.inHours}:';
    return '$hours${pad(d.inMinutes % 60)}:${pad(d.inSeconds % 60)}';
  }

  String _rate(double value) =>
      '${value.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '')}×';

  @override
  Widget build(BuildContext context) {
    final timeline = widget.timeline;
    if (timeline == null) return _bar(context, null);
    return ValueListenableBuilder<MovieTimeline>(
      valueListenable: timeline,
      builder: (context, value, _) => _bar(context, value),
    );
  }

  Widget _bar(BuildContext context, MovieTimeline? time) {
    final colors = Theme.of(context).colorScheme;
    final max = time?.duration.inMilliseconds.toDouble() ?? 0;
    final position = (_preview ?? time?.position.inMilliseconds.toDouble() ?? 0)
        .clamp(0.0, max);
    final seekable = widget.onSeek != null && max > 0;
    final timeStyle = Theme.of(context).textTheme.labelSmall?.copyWith(
        color: colors.onSurfaceVariant,
        fontFeatures: const [FontFeature.tabularFigures()]);
    Widget button(String label, IconData icon, VoidCallback? action) =>
        IconButton(tooltip: label, icon: Icon(icon), onPressed: action);
    return RepaintBoundary(
        child: PlayerGlass(
      blur: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (time != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: SizedBox(
                  height: 25,
                  child: Row(children: [
                    Text(_clock(Duration(milliseconds: position.round())),
                        style: timeStyle),
                    Expanded(
                        child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                          trackHeight: _preview == null ? 2.5 : 5,
                          secondaryActiveTrackColor:
                              colors.onSurface.withValues(alpha: .30),
                          inactiveTrackColor:
                              colors.onSurface.withValues(alpha: .12),
                          thumbShape: const RoundSliderThumbShape(
                              enabledThumbRadius: 4)),
                      child: ValueListenableBuilder<Duration>(
                          valueListenable: widget.buffered ?? _emptyBuffer,
                          builder: (_, buffer, __) => Slider(
                                value: position,
                                secondaryTrackValue: buffer.inMilliseconds
                                    .toDouble()
                                    .clamp(position, max),
                                max: max > 0 ? max : 1,
                                semanticFormatterCallback: (value) => _clock(
                                    Duration(milliseconds: value.round())),
                                onChanged: !seekable
                                    ? null
                                    : (value) =>
                                        setState(() => _preview = value),
                                onChangeEnd: (value) {
                                  setState(() => _preview = null);
                                  if (seekable) {
                                    widget.onSeek!(
                                        Duration(milliseconds: value.round()));
                                  }
                                },
                              )),
                    )),
                    InkWell(
                        onTap: max > 0
                            ? () => setState(() => _remaining = !_remaining)
                            : null,
                        child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Text(
                                max <= 0
                                    ? '--:--'
                                    : _remaining
                                        ? '−${_clock(Duration(milliseconds: (max - position).round()))}'
                                        : _clock(time.duration),
                                style: timeStyle))),
                  ])),
            ),
          LayoutBuilder(builder: (context, box) {
            final wide = box.maxWidth >= 460;
            final muteLabel = widget.muted ? 'Включить звук' : 'Выключить звук';
            final showMute =
                widget.onMute != null && box.maxWidth >= (wide ? 520 : 360);
            return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: ConstrainedBox(
                  constraints: BoxConstraints(minWidth: box.maxWidth),
                  child: IconButtonTheme(
                      data: IconButtonThemeData(
                          style: IconButton.styleFrom(
                              visualDensity: box.maxWidth < 290
                                  ? VisualDensity.compact
                                  : VisualDensity.standard)),
                      child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: [
                            if (widget.onSettings != null)
                              button('Настройки плеера', Icons.tune_rounded,
                                  widget.onSettings),
                            if (time != null)
                              PopupMenuButton<double>(
                                tooltip: 'Скорость воспроизведения',
                                enabled: widget.onSpeed != null,
                                onOpened: widget.onMenuOpen,
                                onCanceled: widget.onMenuClose,
                                onSelected: (value) {
                                  widget.onMenuClose?.call();
                                  widget.onSpeed?.call(value);
                                },
                                initialValue: time.speed,
                                itemBuilder: (_) => [
                                  for (final rate in [
                                    0.5,
                                    0.75,
                                    1.0,
                                    1.25,
                                    1.5,
                                    1.75,
                                    2.0
                                  ])
                                    CheckedPopupMenuItem(
                                        value: rate,
                                        checked: rate == time.speed,
                                        child: Text(_rate(rate)))
                                ],
                                child: SizedBox(
                                    width: 48,
                                    height: 48,
                                    child: Center(
                                        child: FittedBox(
                                            child: Text(_rate(time.speed),
                                                style: TextStyle(
                                                    color:
                                                        widget.onSpeed == null
                                                            ? colors.outline
                                                            : colors.onSurface,
                                                    fontWeight:
                                                        FontWeight.w700))))),
                              ),
                            if (showMute)
                              button(
                                  muteLabel,
                                  widget.muted
                                      ? Icons.volume_off_rounded
                                      : Icons.volume_up_rounded,
                                  widget.onMute),
                            if (wide && time != null)
                              button(
                                  'Предыдущая реплика',
                                  Icons.skip_previous_rounded,
                                  widget.onPrevious),
                            if (time == null || wide)
                              button('К началу реплики', Icons.replay_rounded,
                                  widget.onLineStart),
                            button('−5 сек', Icons.replay_5_rounded,
                                widget.onSeekBack),
                            IconButton.filled(
                              style: IconButton.styleFrom(
                                  backgroundColor: colors.primary,
                                  foregroundColor: colors.onPrimary),
                              tooltip:
                                  widget.isPlaying ? 'Пауза' : 'Воспроизвести',
                              iconSize: 28,
                              icon: AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 160),
                                  child: Icon(
                                      widget.isPlaying
                                          ? Icons.pause_rounded
                                          : Icons.play_arrow_rounded,
                                      key: ValueKey(widget.isPlaying))),
                              onPressed: widget.onPlayPause,
                            ),
                            button('+5 сек', Icons.forward_5_rounded,
                                widget.onSeekForward),
                            if (wide && time != null)
                              button('Следующая реплика',
                                  Icons.skip_next_rounded, widget.onNext),
                            if (time != null)
                              PopupMenuButton<VoidCallback>(
                                tooltip: 'Реплики и субтитры',
                                icon: const Icon(Icons.closed_caption_outlined),
                                onOpened: widget.onMenuOpen,
                                onCanceled: widget.onMenuClose,
                                onSelected: (action) {
                                  widget.onMenuClose?.call();
                                  action();
                                },
                                itemBuilder: (_) => [
                                  PopupMenuItem(
                                      enabled: widget.onCaptions != null,
                                      value: widget.onCaptions,
                                      child: Text(
                                          'Субтитры · ${widget.captions}')),
                                  if (!showMute && widget.onMute != null)
                                    PopupMenuItem(
                                        value: widget.onMute,
                                        child: Text(muteLabel)),
                                  if (!wide) ...[
                                    PopupMenuItem(
                                        enabled: widget.onLineStart != null,
                                        value: widget.onLineStart,
                                        child: const Text('К началу реплики')),
                                    PopupMenuItem(
                                        enabled: widget.onPrevious != null,
                                        value: widget.onPrevious,
                                        child:
                                            const Text('Предыдущая реплика')),
                                    PopupMenuItem(
                                        enabled: widget.onNext != null,
                                        value: widget.onNext,
                                        child: const Text('Следующая реплика')),
                                  ],
                                ],
                              ),
                            button(
                                widget.isFullscreen
                                    ? 'Выйти из полного экрана'
                                    : 'Полный экран',
                                widget.isFullscreen
                                    ? Icons.fullscreen_exit_rounded
                                    : Icons.fullscreen_rounded,
                                widget.onFullscreen),
                          ])),
                ));
          }),
        ]),
      ),
    ));
  }
}
