import 'package:media_kit/media_kit.dart';

/// Ignore mpv's synthetic tracks and artwork when listing actual resolutions.
Map<String, VideoTrack> videoLevels(Tracks tracks) {
  final levels = <String, VideoTrack>{};
  for (final track in tracks.video) {
    final height = track.h ?? 0;
    if (height <= 0 || track.albumart == true || track.image == true) continue;
    levels.putIfAbsent('${height}p', () => track);
  }
  return levels.length > 1 ? levels : {};
}

List<AudioTrack> audioTracks(Tracks tracks) => tracks.audio
    .where((track) => track.id != 'auto' && track.id != 'no')
    .toList();
