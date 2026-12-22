import 'dart:async';
import 'dart:ui' show FontFeature;
import 'player_glass.dart';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:media_kit/media_kit.dart';

import 'quality_menu.dart';
import 'native_tracks.dart';

typedef PlaybackSnapshot = ({
  Duration position,
  Duration duration,
  Duration buffer,
  bool playing,
  bool buffering
});

/// Playback commands for video rendered outside media_kit.
class EmbeddedPlayback {
  const EmbeddedPlayback(
      {required this.state, required this.toggle, required this.seek});
  final ValueListenable<PlaybackSnapshot> state;
  final VoidCallback toggle;
  final ValueChanged<Duration> seek;
}

/// Shared control layer for media_kit and embedded video.
class CustomVideoControls extends StatefulWidget {
  const CustomVideoControls({
    super.key,
    this.player,
    this.embedded,
    this.onMute,
    this.speed = 1,
    this.onSpeed,
    this.onPrevious,
    this.onNext,
    this.muted = false,
    this.onSourceTap,
    required this.title,
    required this.isFullscreen,
    required this.onToggleFullscreen,
    required this.onSettingsTap,
    required this.onBackTap,
    this.onPictureInPictureTap,
    this.qualities = const <String>[],
    this.allowAuto = true,
    this.selectedQuality,
    this.onQualityChanged,
    this.isChangingQuality = false,
    this.subtitlesEnabled = true,
    this.onToggleSubtitles,
    this.videoScale = 1.0,
    this.onVideoScaleChanged,
    this.onVideoScaleReset,
    this.onVisibilityChanged,
    this.seekStep = const Duration(seconds: 10),
    this.minScale = 1.0,
    this.maxScale = 3.0,
  }) : assert((player == null) != (embedded == null));

  final Player? player;
  final EmbeddedPlayback? embedded;
  final VoidCallback? onMute, onSourceTap;
  final bool muted;
  final double speed;
  final ValueChanged<double>? onSpeed;
  final VoidCallback? onPrevious, onNext;
  final String title;

  final bool isFullscreen;
  final VoidCallback onToggleFullscreen;
  final VoidCallback onSettingsTap;
  final VoidCallback onBackTap;
  final VoidCallback? onPictureInPictureTap;

  /// Доступные разрешения и текущее (null == авто).
  final List<String> qualities;
  final bool allowAuto;
  final String? selectedQuality;
  final ValueChanged<String?>? onQualityChanged;
  final bool isChangingQuality;

  final bool subtitlesEnabled;
  final VoidCallback? onToggleSubtitles;

  final double videoScale;
  final ValueChanged<double>? onVideoScaleChanged;
  final VoidCallback? onVideoScaleReset;

  final ValueChanged<bool>? onVisibilityChanged;

  final Duration seekStep;
  final double minScale;
  final double maxScale;

  @override
  State<CustomVideoControls> createState() => _CustomVideoControlsState();
}

class _CustomVideoControlsState extends State<CustomVideoControls> {
  static const Duration _autoHide = Duration(milliseconds: 2800);

  bool _isVisible = true;
  bool _locked = false;
  bool _remaining = false;
  bool _unlockVisible = false;
  Timer? _lockTimer;
  double _lastVolume = 100;
  bool _nativeMuted = false;
  Map<String, VideoTrack> _levels = {};
  String? _nativeQuality;
  bool get _useTracks => _levels.isNotEmpty && widget.qualities.isEmpty;
  List<String> get _qualities =>
      _useTracks ? _levels.keys.toList() : widget.qualities;
  String? get _selected => _useTracks ? _nativeQuality : widget.selectedQuality;
  bool get _canChoose =>
      _useTracks ||
      (widget.qualities.isNotEmpty && widget.onQualityChanged != null);

  Future<void> _selectQuality(String? value) async {
    if (!_useTracks) {
      widget.onQualityChanged?.call(value);
      return;
    }
    final track = value == null ? VideoTrack.auto() : _levels[value];
    if (track == null) return;
    try {
      await widget.player!.setVideoTrack(track);
      if (mounted) setState(() => _nativeQuality = value);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Не удалось сменить качество')));
      }
    }
  }

  void _lock() {
    _hideTimer?.cancel();
    _setVisible(false);
    setState(() => _locked = true);
    _showUnlock();
  }

  void _showUnlock() {
    setState(() => _unlockVisible = true);
    _lockTimer?.cancel();
    _lockTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _unlockVisible = false);
    });
  }

  void _unlock() {
    _lockTimer?.cancel();
    setState(() {
      _locked = false;
      _unlockVisible = false;
    });
    _setVisible(true);
    _startHideTimer();
  }

  void _mute() {
    final player = widget.player;
    if (player == null) {
      widget.onMute?.call();
      return;
    }
    if (player.state.volume > 0) {
      _lastVolume = player.state.volume;
      player.setVolume(0);
    } else {
      player.setVolume(_lastVolume);
    }
  }

  Timer? _hideTimer;

  final _timeline = ValueNotifier<int>(0);
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  Duration _buffered = Duration.zero;
  bool _isPlaying = false;
  bool _isBuffering = false;

  /// Позиция, которую пользователь тянет прямо сейчас. Пока ползунок зажат,
  /// слайдер показывает её, а не приходящую из плеера позицию.
  double? _dragValue;

  bool _qualityOpen = false;
  bool _speedOpen = false;

  // ── двойной тап ──
  Offset _lastTapDown = Offset.zero;
  int _seekAccumSec = 0;
  bool _seekForward = true;
  Timer? _seekBadgeTimer;

  // ── пинч ──
  bool _zooming = false;
  double _scaleAtGestureStart = 1.0;
  bool _zoomBadgeVisible = false;
  Timer? _zoomBadgeTimer;

  final List<StreamSubscription<dynamic>> _subs = [];

  @override
  void initState() {
    super.initState();

    _startHideTimer();

    // Провайдер нельзя уведомлять во время первого build — только после кадра.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onVisibilityChanged?.call(_isVisible);
    });

    final external = widget.embedded;
    if (external != null) {
      _readExternal();
      external.state.addListener(_onExternalChanged);
      return;
    }
    final player = widget.player!;
    _levels = videoLevels(player.state.tracks);
    void syncTrack(Track track) {
      if (!mounted) return;
      final selected = _levels.entries
          .where((e) => e.value.id == track.video.id)
          .firstOrNull
          ?.key;
      if (selected != _nativeQuality) setState(() => _nativeQuality = selected);
    }

    syncTrack(player.state.track);
    _subs.add(player.stream.track.listen(syncTrack));
    _subs.add(player.stream.tracks.listen((tracks) {
      if (!mounted) return;
      setState(() {
        _levels = videoLevels(tracks);
        if (!_levels.containsKey(_nativeQuality)) _nativeQuality = null;
      });
    }));
    _nativeMuted = player.state.volume == 0;
    _subs.add(player.stream.volume.listen((v) {
      if (mounted && _nativeMuted != (v == 0)) {
        setState(() => _nativeMuted = v == 0);
      }
    }));
    _position = player.state.position;
    _duration = player.state.duration;
    _buffered = player.state.buffer;
    _isPlaying = player.state.playing;
    _isBuffering = player.state.buffering;
    _subs.add(player.stream.position.listen((pos) {
      if (!mounted || _dragValue != null || _position == pos) return;
      final refresh =
          _position.inMilliseconds ~/ 200 != pos.inMilliseconds ~/ 200;
      _position = pos;
      if (_isVisible && refresh) _timeline.value++;
    }));
    _subs.add(player.stream.duration.listen((dur) {
      if (!mounted || _duration == dur) return;
      _duration = dur;
      if (_isVisible) _timeline.value++;
    }));
    _subs.add(player.stream.buffer.listen((buf) {
      if (!mounted) return;
      final refresh = _buffered.inSeconds != buf.inSeconds;
      _buffered = buf;
      if (_isVisible && refresh) _timeline.value++;
    }));
    _subs.add(player.stream.buffering.listen((buffering) {
      if (mounted) setState(() => _isBuffering = buffering);
    }));
    _subs.add(player.stream.playing.listen((playing) {
      if (!mounted) return;
      setState(() => _isPlaying = playing);
      if (playing) {
        _startHideTimer();
      } else {
        // На паузе интерфейс не прячем.
        _hideTimer?.cancel();
        _setVisible(true);
      }
    }));
  }

  void _readExternal() {
    final state = widget.embedded!.state.value;
    if (_dragValue == null) _position = state.position;
    _duration = state.duration;
    _buffered = state.buffer;
    _isPlaying = state.playing;
    _isBuffering = state.buffering;
  }

  @override
  void didUpdateWidget(covariant CustomVideoControls oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isFullscreen != oldWidget.isFullscreen) {
      _locked = false;
      _lockTimer?.cancel();
      _isVisible = true;
      _speedOpen = false;
      _qualityOpen = false;
      _startHideTimer();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onVisibilityChanged?.call(_isVisible);
      });
    }
  }

  void _onExternalChanged() {
    final playing = _isPlaying, buffering = _isBuffering;
    _readExternal();
    if (playing != _isPlaying) {
      if (_isPlaying) {
        _startHideTimer();
      } else {
        _hideTimer?.cancel();
        _setVisible(true);
      }
    }
    if (playing != _isPlaying || buffering != _isBuffering) {
      setState(() {});
    } else if (_isVisible && _dragValue == null) {
      _timeline.value++;
    }
  }

  void _toggle() {
    if (widget.embedded != null) {
      widget.embedded!.toggle();
    } else {
      widget.player!.playOrPause();
    }
  }

  void _seek(Duration target) {
    if (widget.embedded != null) {
      widget.embedded!.seek(target);
    } else {
      widget.player!.seek(target);
    }
  }

  @override
  void dispose() {
    widget.embedded?.state.removeListener(_onExternalChanged);
    _hideTimer?.cancel();
    _lockTimer?.cancel();
    _seekBadgeTimer?.cancel();
    _zoomBadgeTimer?.cancel();
    for (final sub in _subs) {
      sub.cancel();
    }
    _timeline.dispose();
    super.dispose();
  }

  // ─────────────────────────── видимость интерфейса ──────────────────────────

  void _setVisible(bool value) {
    if (_locked || _isVisible == value) return;
    setState(() => _isVisible = value);
    widget.onVisibilityChanged?.call(value);
    if (!value) _qualityOpen = _speedOpen = false;
  }

  void _toggleVisibility() {
    if (_qualityOpen) {
      setState(() => _qualityOpen = false);
      _startHideTimer();
      return;
    }
    _setVisible(!_isVisible);
    if (_isVisible && _isPlaying) {
      _startHideTimer();
    } else {
      _hideTimer?.cancel();
    }
  }

  void _startHideTimer() {
    _hideTimer?.cancel();
    _hideTimer = Timer(_autoHide, () {
      if (!mounted || !_isPlaying || _qualityOpen || _speedOpen) return;
      _setVisible(false);
    });
  }

  void _onInteraction() {
    if (_isVisible) _startHideTimer();
  }

  void _openQualityMenu() {
    if (widget.isChangingQuality) return;
    _hideTimer?.cancel();
    setState(() => _qualityOpen = true);
  }

  // ──────────────────────────────── перемотка ───────────────────────────────

  void _seekBy(Duration delta) {
    final current = widget.player?.state.position ?? _position;
    final total = widget.player?.state.duration ?? _duration;
    final target = current + delta;

    if (target < Duration.zero) {
      _seek(Duration.zero);
    } else if (total > Duration.zero && target > total) {
      _seek(total);
    } else {
      _seek(target);
    }
  }

  void _handleDoubleTap(double width) {
    final zone = width / 3;
    final x = _lastTapDown.dx;

    if (x < zone) {
      _accumulateSeek(forward: false);
    } else if (x > width - zone) {
      _accumulateSeek(forward: true);
    } else {
      _toggle();
      _onInteraction();
    }
  }

  void _accumulateSeek({required bool forward}) {
    final step = widget.seekStep.inSeconds;

    // Серия быстрых двойных тапов в одну сторону суммируется: 10 → 20 → 30.
    final continuing = (_seekBadgeTimer?.isActive ?? false) &&
        _seekForward == forward &&
        _seekAccumSec > 0;

    setState(() {
      _seekForward = forward;
      _seekAccumSec = continuing ? _seekAccumSec + step : step;
    });

    _seekBy(Duration(seconds: forward ? step : -step));
    _onInteraction();

    _seekBadgeTimer?.cancel();
    _seekBadgeTimer = Timer(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _seekAccumSec = 0);
    });
  }

  // ──────────────────────────────── масштаб ─────────────────────────────────

  void _onScaleStart(ScaleStartDetails d) {
    if (d.pointerCount < 2) return;
    _zooming = true;
    _scaleAtGestureStart = widget.videoScale;
  }

  void _onScaleUpdate(ScaleUpdateDetails d) {
    if (d.pointerCount < 2) return;
    if (!_zooming) {
      _zooming = true;
      _scaleAtGestureStart = widget.videoScale;
    }

    final next = (_scaleAtGestureStart * d.scale)
        .clamp(widget.minScale, widget.maxScale)
        .toDouble();

    widget.onVideoScaleChanged?.call(next);
    _flashZoomBadge();
  }

  void _onScaleEnd(ScaleEndDetails d) {
    if (!_zooming) return;
    _zooming = false;

    // Небольшой «магнит» к 100%.
    if (widget.videoScale < widget.minScale + 0.06) {
      widget.onVideoScaleReset?.call();
    }
    _flashZoomBadge();
  }

  void _flashZoomBadge() {
    if (!_zoomBadgeVisible) setState(() => _zoomBadgeVisible = true);
    _zoomBadgeTimer?.cancel();
    _zoomBadgeTimer = Timer(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _zoomBadgeVisible = false);
    });
  }

  // ───────────────────────────────── прочее ─────────────────────────────────

  String _format(Duration d) {
    final minutes = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    if (d.inHours > 0) return '${d.inHours}:$minutes:$seconds';
    return '$minutes:$seconds';
  }

  Widget _button(String label, IconData icon, VoidCallback action,
      {bool active = false, double size = 42}) {
    return IconButton(
        tooltip: label,
        style: IconButton.styleFrom(
          minimumSize: Size.square(size),
          maximumSize: Size.square(size),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          padding: EdgeInsets.zero,
          foregroundColor: active ? Colors.black : Colors.white,
          backgroundColor: active ? Colors.white : Colors.transparent,
        ),
        iconSize: size * .56,
        icon: Icon(icon),
        onPressed: () {
          _onInteraction();
          action();
        });
  }

  Widget _capsule(Widget child, {double radius = 24}) =>
      PlayerGlass(radius: radius, onVideo: true, child: child);

  String _rate(double s) =>
      '${s.toString().replaceFirst(RegExp(r'\.0$'), '')}×';

  Widget _speed(double size) => Tooltip(
      message: 'Скорость',
      child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () {
            _hideTimer?.cancel();
            setState(() => _speedOpen = true);
          },
          child: SizedBox(
              height: size,
              width: size + 8,
              child: Center(
                  child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(_rate(widget.speed),
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                              fontWeight: FontWeight.w700)))))));

  Widget _speeds() => _capsule(
      SizedBox(
          width: 264,
          child: SingleChildScrollView(
              padding: const EdgeInsets.all(6),
              child: Wrap(alignment: WrapAlignment.center, children: [
                for (final s in [.25, .5, .75, 1.0, 1.25, 1.5, 1.75, 2.0])
                  SizedBox(
                      width: 62,
                      height: 40,
                      child: TextButton(
                          style: TextButton.styleFrom(
                              foregroundColor: s == widget.speed
                                  ? Colors.black
                                  : Colors.white,
                              backgroundColor: s == widget.speed
                                  ? Colors.white
                                  : Colors.transparent,
                              padding: EdgeInsets.zero),
                          onPressed: () {
                            setState(() => _speedOpen = false);
                            _startHideTimer();
                            widget.onSpeed?.call(s);
                          },
                          child: FittedBox(
                              fit: BoxFit.scaleDown, child: Text(_rate(s)))))
              ]))),
      radius: 20);

  Widget _header(bool compact, double size) {
    final muted = widget.player != null ? _nativeMuted : widget.muted;
    return Row(children: [
      _capsule(_button('Назад', Icons.arrow_back_rounded, widget.onBackTap,
          size: size)),
      const SizedBox(width: 10),
      Expanded(
          child: Text(widget.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  color: Colors.white,
                  fontSize: compact ? 13 : 17,
                  fontWeight: FontWeight.w700,
                  shadows: const [
                    Shadow(color: Colors.black87, blurRadius: 6)
                  ]))),
      const SizedBox(width: 6),
      _capsule(Row(mainAxisSize: MainAxisSize.min, children: [
        if (widget.videoScale > 1.01)
          _button('Сбросить масштаб', Icons.zoom_in_map_rounded,
              () => widget.onVideoScaleReset?.call(),
              size: size),
        if (widget.onSourceTap != null)
          _button('Управление источника', Icons.touch_app_outlined,
              widget.onSourceTap!,
              size: size),
        if (widget.onPictureInPictureTap != null)
          _button('Картинка в картинке', Icons.picture_in_picture_alt_rounded,
              widget.onPictureInPictureTap!,
              size: size),
        if (widget.player != null || widget.onMute != null)
          _button(muted ? 'Включить звук' : 'Выключить звук',
              muted ? Icons.volume_off_rounded : Icons.volume_up_rounded, _mute,
              size: size),
        if (widget.isFullscreen)
          _button('Заблокировать касания', Icons.lock_open_rounded, _lock,
              size: size),
        _button('Настройки', Icons.tune_rounded, widget.onSettingsTap,
            size: size),
      ]))
    ]);
  }

  Widget _progress(bool compact) {
    final total = _duration.inMilliseconds.toDouble();
    final value =
        (_dragValue ?? _position.inMilliseconds.toDouble()).clamp(0.0, total);
    final text = TextStyle(
        color: Colors.white,
        fontWeight: FontWeight.w600,
        fontSize: compact ? 11 : 13,
        fontFeatures: const [FontFeature.tabularFigures()]);
    return SizedBox(
        height: compact ? 25 : 28,
        child: Row(children: [
          Text(_format(Duration(milliseconds: value.round())), style: text),
          Expanded(
              child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                      trackHeight: _dragValue == null ? 2.5 : 5,
                      activeTrackColor: Colors.white,
                      inactiveTrackColor: Colors.white24,
                      secondaryActiveTrackColor: Colors.white54,
                      disabledInactiveTrackColor: Colors.white24,
                      thumbColor: Colors.white,
                      overlayColor: Colors.white24,
                      thumbShape: RoundSliderThumbShape(
                          enabledThumbRadius: _dragValue == null ? 4 : 7),
                      overlayShape:
                          const RoundSliderOverlayShape(overlayRadius: 14)),
                  child: Slider(
                      value: value,
                      max: total > 0 ? total : 1,
                      secondaryTrackValue: _buffered.inMilliseconds
                          .toDouble()
                          .clamp(value, total),
                      semanticFormatterCallback: (v) =>
                          _format(Duration(milliseconds: v.round())),
                      onChangeStart: (_) => _hideTimer?.cancel(),
                      onChanged: total <= 0
                          ? null
                          : (v) => setState(() => _dragValue = v),
                      onChangeEnd: (v) {
                        final next = Duration(milliseconds: v.round());
                        if (total > 0) _seek(next);
                        setState(() {
                          _position = next;
                          _dragValue = null;
                        });
                        _startHideTimer();
                      }))),
          InkWell(
              onTap: () {
                _onInteraction();
                setState(() => _remaining = !_remaining);
              },
              child: Center(
                  child: Text(
                      total <= 0
                          ? '--:--'
                          : _remaining
                              ? '−${_format(Duration(milliseconds: (total - value).round()))}'
                              : _format(_duration),
                      style: text)))
        ]));
  }

  Widget _dock(double width, double size, bool compact) {
    final step = widget.seekStep.inSeconds;
    final inline = width >= 632;
    final cues = width >= 420;
    final quality = _selected ??
        (_canChoose && (widget.allowAuto || _useTracks) ? 'Авто' : 'HQ');
    final progress = ValueListenableBuilder<int>(
      valueListenable: _timeline,
      builder: (_, __, ___) => _progress(compact),
    );
    final buttons = Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        if (!inline && widget.onSpeed != null) _speed(size),
        if (cues && widget.onPrevious != null)
          _button('Предыдущая реплика', Icons.skip_previous_rounded,
              widget.onPrevious!,
              size: size),
        _button(
            'Назад на $step с',
            step == 5 ? Icons.replay_5_rounded : Icons.replay_10_rounded,
            () => _accumulateSeek(forward: false),
            size: size),
        _button(
            _isPlaying ? 'Пауза' : 'Играть',
            _isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
            _toggle,
            active: true,
            size: size + 2),
        _button(
            'Вперёд на $step с',
            step == 5 ? Icons.forward_5_rounded : Icons.forward_10_rounded,
            () => _accumulateSeek(forward: true),
            size: size),
        if (cues && widget.onNext != null)
          _button('Следующая реплика', Icons.skip_next_rounded, widget.onNext!,
              size: size),
        if (inline)
          Expanded(
              child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: progress)),
        if (inline && widget.onSpeed != null) _speed(size),
        Tooltip(
            message: 'Качество $quality',
            child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: _openQualityMenu,
                child: SizedBox(
                    width: size + 8,
                    height: size,
                    child: Center(
                        child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 4, vertical: 2),
                      decoration: BoxDecoration(
                          border: Border.all(color: Colors.white70),
                          borderRadius: BorderRadius.circular(6)),
                      child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(quality == 'Авто' ? 'HQ' : quality,
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700))),
                    ))))),
        _button(
            'Субтитры',
            widget.subtitlesEnabled
                ? Icons.closed_caption_rounded
                : Icons.closed_caption_off_outlined,
            () => widget.onToggleSubtitles?.call(),
            size: size),
        _button(
            widget.isFullscreen ? 'Выйти из полного экрана' : 'Полный экран',
            widget.isFullscreen
                ? Icons.fullscreen_exit_rounded
                : Icons.fullscreen_rounded,
            widget.onToggleFullscreen,
            size: size),
      ],
    );
    return _capsule(
        Padding(
          padding:
              EdgeInsets.symmetric(horizontal: 8, vertical: inline ? 4 : 2),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (!inline)
              Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: progress),
            buttons,
          ]),
        ),
        radius: inline ? 26 : 20);
  }

  Widget _panels(BoxConstraints area) {
    final compact = area.maxHeight < 280 || area.maxWidth < 440;
    final size = compact ? 34.0 : 38.0;
    final width = area.maxWidth.clamp(288.0, 880.0);
    return MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.15,
        child: Column(children: [
          Expanded(
              flex: area.maxWidth >= 632 ? 5 : 3,
              child: Align(
                  alignment: Alignment.topCenter,
                  child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: SizedBox(
                          width: area.maxWidth.clamp(304.0, double.infinity),
                          child: _header(compact, size))))),
          Expanded(
              flex: 6,
              child: Align(
                  alignment: Alignment.bottomCenter,
                  child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: SizedBox(
                          width: width, child: _dock(width, size, compact))))),
        ]));
  }

  Widget _readout(String text) => IgnorePointer(
      child: Center(
          child: _capsule(Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
              child: Text(text,
                  style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      fontFeatures: [FontFeature.tabularFigures()]))))));

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final compact = box.maxHeight < 280 || box.maxWidth < 440;
      final pad = compact ? 5.0 : 10.0;
      if (_locked) {
        return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _showUnlock,
            child: SafeArea(
                child: Align(
                    alignment: Alignment.centerRight,
                    child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: _unlockVisible
                            ? _capsule(_button('Разблокировать касания',
                                Icons.lock_rounded, _unlock,
                                size: 48))
                            : const SizedBox.shrink()))));
      }
      return Stack(fit: StackFit.expand, children: [
        GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _toggleVisibility,
            onDoubleTapDown: (d) => _lastTapDown = d.localPosition,
            onDoubleTap: () => _handleDoubleTap(box.maxWidth),
            onScaleStart: _onScaleStart,
            onScaleUpdate: _onScaleUpdate,
            onScaleEnd: _onScaleEnd),
        AnimatedOpacity(
            opacity: _isVisible ? 1 : 0,
            duration: const Duration(milliseconds: 170),
            child: IgnorePointer(
                ignoring: !_isVisible,
                child: SafeArea(
                    child: Padding(
                        padding: EdgeInsets.all(pad),
                        child: LayoutBuilder(
                            builder: (_, area) => _panels(area)))))),
        if (_dragValue != null)
          _readout(_format(Duration(milliseconds: _dragValue!.round())))
        else if (_zoomBadgeVisible)
          _readout('${(widget.videoScale * 100).round()}%')
        else if (_seekAccumSec > 0)
          _readout('${_seekForward ? "+" : "−"}$_seekAccumSec с')
        else if (_isBuffering || widget.isChangingQuality)
          const IgnorePointer(
              child: Center(
                  child: CircularProgressIndicator(
                      color: Colors.white, strokeWidth: 2))),
        if ((_qualityOpen || _speedOpen) && _isVisible) ...[
          GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                setState(() => _qualityOpen = _speedOpen = false);
                _startHideTimer();
              }),
          Center(
              child: _speedOpen
                  ? _speeds()
                  : QualityMenuPanel(
                      qualities: _canChoose ? _qualities : const [],
                      onSourceTap: widget.onSourceTap,
                      allowAuto: widget.allowAuto || _useTracks,
                      selected: _selected,
                      maxHeight: (box.maxHeight - 16).clamp(60.0, 260.0),
                      onSelected: (value) {
                        setState(() => _qualityOpen = false);
                        _startHideTimer();
                        _selectQuality(value);
                      }))
        ]
      ]);
    });
  }
}
