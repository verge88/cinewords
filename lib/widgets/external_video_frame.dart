import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

class ExternalVideoFrame extends StatelessWidget {
  const ExternalVideoFrame({super.key, required this.uri});
  final Uri uri;

  @override
  Widget build(BuildContext context) => HtmlElementView.fromTagName(
        tagName: 'iframe',
        onElementCreated: (Object element) {
          final frame = element as web.HTMLIFrameElement;
          frame.style
            ..width = '100%'
            ..height = '100%'
            ..border = '0';
          frame.title = 'Video player (${uri.host})';
          frame.allow =
              'autoplay; encrypted-media; fullscreen; picture-in-picture';
          frame.allowFullscreen = true;
          frame.referrerPolicy = 'strict-origin-when-cross-origin';
          if (uri.origin == web.window.location.origin) return;
          frame.setAttribute(
              'sandbox', 'allow-scripts allow-same-origin allow-presentation');
          frame.src = uri.toString();
        },
      );
}
