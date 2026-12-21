import 'package:cinewords/services/movie_media_bridge.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> state(String id,
        {double duration = 7200, double time = 42}) =>
    {
      'mediaId': id,
      'available': true,
      'currentTime': time,
      'duration': duration,
      'area': 640 * 360,
      'paused': false,
    };

void main() {
  test('quality waits for the selected mode on the same video', () async {
    final bridge = MovieMediaBridge(onState: (_) {});
    for (final choice in ['720p', null]) {
      final report = {
        ...state('film'),
        'qualities': ['360p', '720p']
      };
      bridge.report(report);
      var completed = false;
      final result = bridge.send('quality',
          parameters: {'value': choice}).whenComplete(() => completed = true);
      final command = bridge.report(report)!;
      bridge.acknowledge(
          {'id': command['id'], 'mediaId': 'film', 'success': true});
      bridge.report({...report, 'quality': null, 'autoSelected': false});
      bridge.report({...report, 'quality': '360p'});
      await Future<void>.delayed(Duration.zero);
      expect(completed, false);
      bridge.report(
          {...report, 'quality': choice, 'autoSelected': choice == null});
      expect(await result, true);
    }
  });
  test(
      'commands reach the film, not an advertising frame; acknowledgement is required',
      () async {
    final snapshots = <Map<String, dynamic>>[];
    final bridge = MovieMediaBridge(onState: snapshots.add);
    bridge.report(state('film'));
    final result = bridge.send('seek', parameters: {'time': 100.0});
    expect(bridge.report(state('ad', duration: 15)), isNull);
    final command = bridge.report(state('film'))!;
    expect(command['action'], 'seek');
    expect(command['time'], 100.0);
    expect(bridge.report(state('film')), isNull);
    bridge.acknowledge({'mediaId': 'ad', 'id': command['id'], 'success': true});
    bridge
        .acknowledge({'mediaId': 'film', 'id': command['id'], 'success': true});
    expect(await result, isTrue);
    expect(snapshots.last['currentTime'], 42.0);
    bridge.reset();
  });

  test('source changes cancel pending commands and reject late acknowledgement',
      () async {
    final bridge = MovieMediaBridge(onState: (_) {});
    bridge.report(state('old-source'));
    final oldResult = bridge.send('pause');
    final oldCommand = bridge.report(state('old-source'))!;
    bridge.reset();
    expect(await oldResult, isFalse);
    bridge.report(state('new-source'));
    final result = bridge.send('play');
    final command = bridge.report(state('new-source'))!;
    bridge.acknowledge(
        {'mediaId': 'old-source', 'id': oldCommand['id'], 'success': true});
    bridge.acknowledge(
        {'mediaId': 'new-source', 'id': command['id'], 'success': true});
    expect(await result, isTrue);
    bridge.report({'mediaId': 'new-source', 'available': false});
    expect(bridge.isAvailable, isFalse);
  });

  testWidgets(
      'missing acknowledgements time out instead of changing playback state',
      (tester) async {
    final bridge = MovieMediaBridge(onState: (_) {});
    expect(await bridge.send('pause'), isFalse);
    bridge.report(state('film'));
    final result = bridge.send('pause');
    bridge.report(state('film'));
    await tester.pump(const Duration(seconds: 3));
    expect(await result, isFalse);
    bridge.reset();
  });
}
