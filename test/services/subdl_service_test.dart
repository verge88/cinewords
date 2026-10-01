import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:cinewords/services/subdl_service.dart';
import 'package:cinewords/utils/vtt_parser.dart';

const _srt = '1\n00:00:01,000 --> 00:00:03,000\nHello there.\n';

void main() {
  test('searches by TMDB id and downloads a single subtitle file', () async {
    final client = MockClient((request) async {
      expect(request.headers['Authorization'], 'Bearer test-key');
      if (request.url.path.endsWith('/search')) {
        expect(request.url.queryParameters['tmdb_id'], '27205');
        expect(request.url.queryParameters['type'], 'movie');
        expect(request.url.queryParameters['languages'], 'en');
        return http.Response(
          jsonEncode({
            'status': true,
            'subtitles': [
              {'n_id': 'hearing-impaired', 'hi': true},
              {'n_id': 'ordinary', 'hi': false},
            ],
          }),
          200,
        );
      }
      expect(request.url.path, '/api/v2/subtitles/ordinary/download');
      expect(request.url.queryParameters['format'], 'file');
      return http.Response(_srt, 200);
    });

    final service = SubdlService(client: client, apiKey: 'test-key');
    final content = await service.fetchSubtitle(tmdbId: 27205, language: 'en');
    expect(content, _srt);
    final lines = VttParser.parse(content!, 'movie-id', 'en');
    expect(lines.single.text, 'Hello there.');
    service.dispose();
    client.close();
  });

  test('falls back to IMDb and extracts SRT from a ZIP response', () async {
    final archive = Archive()
      ..addFile(ArchiveFile.bytes('film.srt', utf8.encode(_srt)));
    final zipped = ZipEncoder().encodeBytes(archive);
    final client = MockClient((request) async {
      if (request.url.path.endsWith('/search')) {
        if (request.url.queryParameters.containsKey('tmdb_id')) {
          return http.Response(
              jsonEncode({'status': true, 'subtitles': []}), 200);
        }
        expect(request.url.queryParameters['imdb_id'], 'tt1375666');
        return http.Response(
          jsonEncode({
            'status': true,
            'subtitles': [
              {'n_id': 'zipped'},
            ],
          }),
          200,
        );
      }
      return http.Response.bytes(zipped, 200);
    });

    final service = SubdlService(client: client, apiKey: 'test-key');
    expect(
      await service.fetchSubtitle(
        tmdbId: 27205,
        imdbId: 'tt1375666',
        language: 'ru',
      ),
      _srt,
    );
    service.dispose();
    client.close();
  });

  test('downloads an unpacked subtitle file from SubDL CDN', () async {
    final client = MockClient((request) async {
      if (request.url.path.endsWith('/search')) {
        return http.Response(
          jsonEncode({
            'status': true,
            'subtitles': [
              {
                'unpack_files': [
                  {
                    'name': 'film.srt',
                    'url': '/subtitle/parent/file',
                  },
                ],
              },
            ],
          }),
          200,
        );
      }
      expect(request.url.host, 'dl.subdl.com');
      expect(request.headers['X-API-Key'], 'test-key');
      return http.Response(_srt, 200);
    });

    final service = SubdlService(client: client, apiKey: 'test-key');
    expect(await service.fetchSubtitle(tmdbId: 27205, language: 'en'), _srt);
    service.dispose();
    client.close();
  });
}
