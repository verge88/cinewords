import 'package:cinewords/widgets/player/following_replica_list.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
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
