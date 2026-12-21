import 'package:flutter/widgets.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

class ExternalVideoFrame extends StatelessWidget {
  const ExternalVideoFrame({super.key, required this.uri});
  final Uri uri;

  @override
  Widget build(BuildContext context) => InAppWebView(
        initialUrlRequest: URLRequest(url: WebUri(uri.toString())),
        initialSettings: InAppWebViewSettings(
          mediaPlaybackRequiresUserGesture: false,
          allowsInlineMediaPlayback: true,
          useShouldOverrideUrlLoading: true,
          javaScriptCanOpenWindowsAutomatically: false,
        ),
        shouldOverrideUrlLoading: (_, action) async {
          final url = action.request.url;
          return url != null && url.scheme == 'https' && url.host == uri.host
              ? NavigationActionPolicy.ALLOW
              : NavigationActionPolicy.CANCEL;
        },
      );
}
