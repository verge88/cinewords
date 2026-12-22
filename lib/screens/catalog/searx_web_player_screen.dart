import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../models/searx_video.dart';
import '../../widgets/player/quality_menu.dart';
import '../../models/subtitle_line.dart';
import '../../services/source_captions.dart';
import 'package:http/http.dart' as http;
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
          if (embed != null) SourceQualityButton(source: host),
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
              if (SourceCaptions.endpoint(embed) != null)
                _SourceTranscript(embed),
              TextButton.icon(
                  onPressed: () => _openExternally(context),
                  icon: const Icon(Icons.open_in_new),
                  label: const Text('Не воспроизводится? Открыть источник')),
            ]),
    );
  }
}

class _SourceTranscript extends StatefulWidget {
  const _SourceTranscript(this.embed);
  final Uri embed;
  @override
  State<_SourceTranscript> createState() => _TranscriptState();
}

class _TranscriptState extends State<_SourceTranscript> {
  final client = http.Client();
  late final tracks = SourceCaptions(client).tracks(widget.embed);
  String? selected;
  @override
  void dispose() {
    client.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      FutureBuilder<Map<String, List<SubtitleLine>>>(
          future: tracks,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done)
              return const LinearProgressIndicator();
            final data = snapshot.data ?? {};
            if (data.isEmpty)
              return const Text('Источник не предоставил текст EN или RU',
                  style: TextStyle(color: Colors.white70));
            final lang = selected ?? (data.containsKey('en') ? 'en' : 'ru');
            final lines = data[lang]!;
            return SizedBox(
                height: MediaQuery.sizeOf(context).height * .29,
                child: Column(children: [
                  Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    const Text('Реплики',
                        style: TextStyle(color: Colors.white)),
                    for (final code in ['en', 'ru'])
                      if (data.containsKey(code))
                        TextButton(
                            onPressed: () => setState(() => selected = code),
                            child: Text(code.toUpperCase(),
                                style: TextStyle(
                                    color: code == lang
                                        ? Colors.white
                                        : Colors.white54))),
                  ]),
                  Expanded(
                      child: ListView.builder(
                          key: ValueKey(lang),
                          itemCount: lines.length,
                          itemBuilder: (_, index) {
                            final line = lines[index];
                            final time = Duration(milliseconds: line.startMs)
                                .toString()
                                .split('.')
                                .first;
                            return Padding(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 16, vertical: 5),
                                child: SelectableText('$time   ${line.text}',
                                    style:
                                        const TextStyle(color: Colors.white)));
                          })),
                ]));
          });
}
