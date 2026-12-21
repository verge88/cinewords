import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../models/searx_video.dart';
import '../../widgets/external_video_frame_native.dart'
    if (dart.library.js_interop) '../../widgets/external_video_frame.dart';

class SearxWebPlayerScreen extends StatelessWidget {
  final SearxVideo video;

  const SearxWebPlayerScreen({super.key, required this.video});

  Future<void> _openExternally(BuildContext context) async {
    final uri = Uri.tryParse(video.url);
    if (uri == null || uri.scheme != 'https' || uri.userInfo.isNotEmpty) return;
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication) &&
        context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Не удалось открыть сайт')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final embed = video.embedUri;
    final host = Uri.tryParse(video.url)?.host ?? '';
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(video.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium),
          Text(host, style: Theme.of(context).textTheme.bodySmall),
        ]),
        actions: [
          IconButton(
              tooltip: 'Открыть на сайте источника',
              onPressed: () => _openExternally(context),
              icon: const Icon(Icons.open_in_new_rounded)),
        ],
      ),
      body: embed == null
          ? Center(
              child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.video_library_outlined,
                        color: Colors.white70, size: 48),
                    const SizedBox(height: 12),
                    const Text('Для этого сайта встроенный плеер недоступен.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white)),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                        onPressed: () => _openExternally(context),
                        icon: const Icon(Icons.open_in_new),
                        label: const Text('Смотреть на сайте')),
                  ])))
          : Column(children: [
              Expanded(
                  child: Center(
                      child: AspectRatio(
                          aspectRatio: 16 / 9,
                          child: ExternalVideoFrame(uri: embed)))),
              TextButton.icon(
                  onPressed: () => _openExternally(context),
                  icon: const Icon(Icons.open_in_new),
                  label: const Text('Не воспроизводится? Открыть источник')),
            ]),
    );
  }
}
