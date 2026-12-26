import 'package:cinewords/widgets/player/following_replica_list.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

void main() {
  testWidgets('short cues update only affected rows, rapid seeks never queue',
      (tester) async {
    final builds = <int>[];
    Widget show(int? index, {int track = 1}) => MaterialApp(
        home: Scaffold(
            body: SizedBox(
                height: 320,
                child: FollowingReplicaList(
                  itemCount: 4000,
                  activeIndex: index,
                  contentKey: track,
                  itemBuilder: (_, i) {
                    builds.add(i);
                    return SizedBox(
                        height: 64, child: Text('Line $i ${i == index}'));
                  },
                ))));
    await tester.pumpWidget(show(0));
    await tester.pumpAndSettle();
    final viewport = tester.widget(find.byType(ScrollablePositionedList));
    builds.clear();
    await tester.pumpWidget(show(1));
    await tester.pumpAndSettle();
    expect(builds.toSet(), {0, 1});
    expect(
        tester.widget(find.byType(ScrollablePositionedList)), same(viewport));
    expect(find.text('Line 1 true').hitTestable(), findsOneWidget);
    builds.clear();
    await tester.pumpWidget(show(1, track: 2));
    expect(builds, contains(2));
    for (final index in [2, 3, 2000, 4, 3199, 100, 101]) {
      await tester.pumpWidget(show(index));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pump(const Duration(milliseconds: 140));
    expect(find.text('Line 101 true').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('follows distant forward and backward seeks with variable rows',
      (tester) async {
    Widget build(int? index) => MaterialApp(
          home: Scaffold(
            body: SizedBox(
              height: 300,
              child: FollowingReplicaList(
                itemCount: 100,
                activeIndex: index,
                itemBuilder: (_, i) => SizedBox(
                  height: i.isEven ? 60 : 120,
                  child: Text('Replica $i'),
                ),
              ),
            ),
          ),
        );

    await tester.pumpWidget(build(0));
    await tester.pumpAndSettle();
    await tester.pumpWidget(build(80));
    await tester.pumpAndSettle();
    expect(find.text('Replica 80').hitTestable(), findsOneWidget);

    await tester.pumpWidget(build(3));
    await tester.pumpAndSettle();
    expect(find.text('Replica 3').hitTestable(), findsOneWidget);

    await tester.pumpWidget(build(null));
    await tester.pumpAndSettle();
    expect(find.text('Replica 3').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
