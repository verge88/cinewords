import 'dart:async';

import '../models/subtitle_line.dart';
import '../models/video_item.dart';
import '../utils/vtt_parser.dart';

/// Receives captions from the active WebView, using scoped tickets so a late
/// child-frame response cannot attach captions to another source or episode.
class EmbeddedSubtitleBridge {
  EmbeddedSubtitleBridge(
      {required this.onSubtitles, this.timeout = const Duration(seconds: 20)});

  final void Function(String videoId, String language, List<SubtitleLine> lines,
      bool complete) onSubtitles;
  final Duration timeout;
  final _wanted = <String>{};
  final _cache = <String, List<SubtitleLine>>{};
  final _complete = <String>{};
  final _waiters = <String, Completer<List<SubtitleLine>>>{};
  final _tickets = <String, String>{};
  String? _videoId;
  int _epoch = 0;
  int _nextTicket = 0;

  void reset(String? videoId) {
    _epoch++;
    _videoId = videoId;
    for (final waiter in _waiters.values) {
      if (!waiter.isCompleted) waiter.complete([]);
    }
    _waiters.clear();
    _wanted.clear();
    _cache.clear();
    _complete.clear();
    _tickets.clear();
  }

  Future<List<SubtitleLine>> load(VideoItem video, String language) async {
    if (_videoId != video.id || !const ['en', 'ru'].contains(language)) {
      return [];
    }
    _wanted.add(language);
    final cached = _cache[language];
    if (cached != null && cached.isNotEmpty) return cached;
    final epoch = _epoch;
    final waiter =
        _waiters.putIfAbsent(language, Completer<List<SubtitleLine>>.new);
    try {
      return await waiter.future.timeout(timeout, onTimeout: () => []);
    } finally {
      if (_epoch == epoch && _waiters[language] == waiter) {
        _waiters.remove(language);
      }
      // Keep listening after timeout: many embeds load captions only on Play.
    }
  }

  Map<String, dynamic>? request(dynamic raw) {
    if (_videoId == null || _wanted.isEmpty || raw is! Map) return null;
    final mediaId = raw['mediaId'];
    final fingerprint = raw['fingerprint'];
    if (mediaId is! String ||
        mediaId.isEmpty ||
        mediaId.length > 200 ||
        fingerprint is! String ||
        fingerprint.isEmpty ||
        fingerprint.length > 8192) {
      return null;
    }
    final key = '$mediaId\n$fingerprint';
    if (_tickets.isNotEmpty && !_tickets.containsKey(key)) {
      _tickets.clear();
      _cache.clear();
      _complete.clear();
    }
    final ticket = _tickets.putIfAbsent(key, () => '$_epoch:${++_nextTicket}');
    return {'ticket': ticket, 'languages': _wanted.toList()};
  }

  bool accept(dynamic raw) {
    if (raw is! Map ||
        !_tickets.entries.any((entry) =>
            entry.value == raw['ticket'] &&
            entry.key.startsWith('${raw['mediaId']}\n'))) {
      return false;
    }
    final language = raw['language'];
    if (language is! String ||
        !_wanted.contains(language) ||
        _videoId == null) {
      return false;
    }
    final complete = raw['content'] is String;
    if (_complete.contains(language)) return true;
    List<SubtitleLine> incoming;
    if (complete) {
      final content = raw['content'] as String;
      if (content.isEmpty || content.length > 2 * 1024 * 1024) return false;
      incoming = VttParser.parse(_timedText(content), _videoId!, language);
    } else {
      final cues = raw['cues'];
      if (cues is! List || cues.isEmpty || cues.length > 20000) return false;
      incoming = [];
      for (final cue in cues) {
        if (cue is! Map) continue;
        final start = cue['startMs'];
        final end = cue['endMs'];
        final text = cue['text'];
        if (start is! num ||
            end is! num ||
            !start.isFinite ||
            !end.isFinite ||
            start < 0 ||
            end <= start ||
            end > 172800000 ||
            text is! String ||
            text.length > 4000) {
          continue;
        }
        incoming.add(SubtitleLine(
            id: '',
            videoId: _videoId!,
            language: language,
            startMs: start.round(),
            endMs: end.round(),
            text: text,
            sequenceIndex: 0));
      }
    }
    final unique = <String, SubtitleLine>{};
    for (final cue in [
      ...(complete ? <SubtitleLine>[] : _cache[language] ?? []),
      ...incoming
    ]) {
      final text = _cleanText(cue.text);
      if (text.isEmpty ||
          cue.startMs < 0 ||
          cue.endMs <= cue.startMs ||
          cue.endMs > 172800000) {
        continue;
      }
      unique['${cue.startMs}:${cue.endMs}:$text'] = SubtitleLine(
          id: '',
          videoId: _videoId!,
          language: language,
          startMs: cue.startMs,
          endMs: cue.endMs,
          text: text,
          sequenceIndex: 0);
      if (unique.length > 20000) return false;
    }
    if (unique.isEmpty) return false;
    final sorted = unique.values.toList()
      ..sort((a, b) => a.startMs.compareTo(b.startMs));
    final lines = [
      for (var i = 0; i < sorted.length; i++)
        SubtitleLine(
            id: '${_videoId}_${language}_embed_$i',
            videoId: _videoId!,
            language: language,
            startMs: sorted[i].startMs,
            endMs: sorted[i].endMs,
            text: sorted[i].text,
            sequenceIndex: i)
    ];
    final newlyComplete = complete && !_complete.contains(language);
    if (complete) _complete.add(language);
    final previous = _cache[language];
    _cache[language] = lines;
    final waiter = _waiters.remove(language);
    if (waiter != null && !waiter.isCompleted) waiter.complete(lines);
    if (newlyComplete ||
        previous == null ||
        previous.length != lines.length ||
        List.generate(lines.length, (i) => lines[i] == previous[i])
            .contains(false)) {
      onSubtitles(_videoId!, language, lines, complete);
    }
    return true;
  }

  static String _cleanText(String text) => text
      .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'<[^>]*>'), '')
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&amp;', '&')
      .trim();

  static String _timedText(String content) {
    final blocks = content
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .split(RegExp(r'\n[ \t]*\n'));
    final cues = <String>[];
    final timing = RegExp(r'(?:(?:\d\d):)?\d\d:\d\d[.,]\d\d\d\s+-->');
    for (final block in blocks) {
      if (RegExp(r'^(NOTE|STYLE|REGION)(\s|$)').hasMatch(block.trim())) {
        continue;
      }
      final lines = block.split('\n');
      final start = lines.indexWhere((line) => timing.hasMatch(line));
      if (start < 0) continue;
      cues.add([
        lines[start].replaceAll(RegExp(r'\s+-->\s+'), ' --> '),
        ...lines.skip(start + 1),
      ].join('\n'));
    }
    return cues.join('\n\n');
  }
}
