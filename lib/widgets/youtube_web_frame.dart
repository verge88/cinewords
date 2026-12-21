import 'dart:convert';
import 'dart:js_interop';

import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

class WebYoutubeFrame extends StatefulWidget {
  const WebYoutubeFrame({
    super.key,
    required this.videoId,
    required this.autoPlay,
    required this.initialPosition,
    required this.showControls,
    required this.onState,
    required this.onError,
  });
  final String videoId;
  final bool autoPlay;
  final Duration initialPosition;
  final bool showControls;
  final void Function(num position, num duration, num state) onState;
  final void Function(Object? code) onError;

  @override
  WebYoutubeFrameState createState() => WebYoutubeFrameState();
}

class WebYoutubeFrameState extends State<WebYoutubeFrame> {
  web.HTMLIFrameElement? _frame;
  late final JSFunction _listener;
  String get _origin => web.window.location.origin;

  @override
  void initState() {
    super.initState();
    _listener = ((web.Event event) {
      final message = event as web.MessageEvent;
      if (!mounted ||
          message.origin != _origin ||
          message.source != _frame?.contentWindow) return;
      try {
        final raw = message.data?.dartify();
        if (raw is! String) return;
        final data = jsonDecode(raw);
        if (data is! Map || data['channel'] != 'cinewords-youtube') return;
        if (data['type'] == 'error') {
          widget.onError(data['code']);
        } else if (data['type'] == 'state') {
          final p = data['position'], d = data['duration'], s = data['state'];
          if (p is num &&
              d is num &&
              s is num &&
              p.isFinite &&
              d.isFinite &&
              s.isFinite &&
              p >= 0 &&
              d >= 0) {
            widget.onState(p, d, s);
          }
        }
      } catch (_) {}
    }).toJS;
    web.window.addEventListener('message', _listener);
  }

  void command(String action, [double? value]) {
    _frame?.contentWindow?.postMessage(
      jsonEncode({
        'channel': 'cinewords-youtube',
        'action': action,
        'value': value
      }).toJS,
      _origin.toJS,
    );
  }

  @override
  Widget build(BuildContext context) => HtmlElementView.fromTagName(
        tagName: 'iframe',
        onElementCreated: (Object element) {
          final frame = element as web.HTMLIFrameElement;
          _frame = frame;
          frame.style
            ..width = '100%'
            ..height = '100%'
            ..border = '0';
          frame.title = 'YouTube video player';
          frame.allow =
              'autoplay; encrypted-media; picture-in-picture; fullscreen';
          frame.allowFullscreen = true;
          frame.referrerPolicy = 'strict-origin-when-cross-origin';
          frame.src = Uri.parse(web.document.baseURI)
              .resolve('youtube_player.html')
              .replace(queryParameters: {
            'id': widget.videoId,
            'autoplay': widget.autoPlay ? '1' : '0',
            'start': (widget.initialPosition.inMilliseconds / 1000).toString(),
            'controls': widget.showControls ? '1' : '0',
          }).toString();
        },
      );

  @override
  void dispose() {
    web.window.removeEventListener('message', _listener);
    _frame = null;
    super.dispose();
  }
}
