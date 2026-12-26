import 'dart:convert';
import 'dart:js_interop';

import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

/// Connect the same-origin HTML wrapper to Flutter Web. Only the wrapper
/// receives events from the external player and checks its origin and window.
class MovieWebFrame {
  web.HTMLIFrameElement? _frame;
  JSFunction? _listener;
  String get _origin => web.window.location.origin;

  Widget build(
      int generation, String html, void Function(String, Object?) onEvent) {
    return HtmlElementView.fromTagName(
      key: ValueKey(generation),
      tagName: 'iframe',
      onElementCreated: (element) {
        dispose();
        final frame = element as web.HTMLIFrameElement;
        _frame = frame;
        _listener = ((web.Event event) {
          final message = event as web.MessageEvent;
          if (message.origin != _origin ||
              message.source != frame.contentWindow) {
            return;
          }
          final raw = message.data?.dartify();
          if (raw is! String || raw.length > 65536) return;
          try {
            final data = jsonDecode(raw);
            if (data is Map && data['handler'] is String) {
              onEvent(data['handler'] as String, data['payload']);
            }
          } on FormatException {
            return;
          }
        }).toJS;
        web.window.addEventListener('message', _listener);
        frame.style
          ..width = '100%'
          ..height = '100%'
          ..border = '0';
        frame.title = 'CineWords';
        frame.allow =
            'autoplay; encrypted-media; picture-in-picture; fullscreen';
        frame.allowFullscreen = true;
        frame.srcdoc = html.toJS;
      },
    );
  }

  bool send(String command) {
    final target = _frame?.contentWindow;
    if (target == null) return false;
    target.postMessage(command.toJS, _origin.toJS);
    return true;
  }

  void dispose() {
    web.window.removeEventListener('message', _listener);
    _listener = null;
    _frame = null;
  }
}
