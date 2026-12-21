import 'package:flutter/widgets.dart';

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
  void command(String action, [double? value]) {}
  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
