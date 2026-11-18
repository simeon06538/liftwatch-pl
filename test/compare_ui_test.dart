import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liftwatch/models/meet_models.dart';
import 'package:liftwatch/state/meet_controller.dart';
import 'package:liftwatch/ui/app.dart';
import 'package:liftwatch/ui/compare_sheet.dart';
import 'package:liftwatch/ui/race_screen.dart';

const _p = 'p1';

Lifter _onD3(String id, double bw, double s, double b, double d2, double d3, {int lot = 1}) {
  List<Attempt> lift(Lift l, List<(double, LiftResult)> xs) => [
        for (var i = 0; i < xs.length; i++) Attempt(lift: l, number: i + 1, weight: xs[i].$1, result: xs[i].$2),
      ];
  return Lifter(
    id: id,
    name: 'Lifter ${id.toUpperCase()} Test',
    gender: 'M',
    weightClass: '83',
    bodyweight: bw,
    lot: lot,
    platformId: _p,
    attempts: {
      Lift.squat: lift(Lift.squat, [(s - 20, LiftResult.good), (s - 10, LiftResult.good), (s, LiftResult.good)]),
      Lift.bench: lift(Lift.bench, [(b - 10, LiftResult.good), (b - 5, LiftResult.good), (b, LiftResult.good)]),
      Lift.deadlift: lift(Lift.deadlift, [(d2 - 15, LiftResult.good), (d2, LiftResult.good), (d3, LiftResult.pending)]),
    },
  );
}

MeetController _controller() {
  final c = MeetController();
  c.meet = MeetState(
    id: 'ui',
    name: 'UI Test Meet',
    source: MeetSource.replay,
    lifters: {
      for (final l in [
        _onD3('me', 81.2, 200, 130, 240, 250, lot: 1),
        _onD3('them', 82.5, 205, 130, 240, 255, lot: 2),
        _onD3('x', 80, 180, 120, 220, 230, lot: 3),
      ])
        l.id: l,
    },
    platforms: const [PlatformState(id: _p, name: 'Platform 1')],
  );
  c.watched = {'me', 'them'};
  c.primaryId = 'me';
  return c;
}

Widget _host(MeetController c, Widget child) => MaterialApp(
      home: MeetScope(controller: c, child: Scaffold(body: child)),
    );

void main() {
  testWidgets('compare sheet shows the weight needed and verdicts', (tester) async {
    tester.view.physicalSize = const Size(375 * 3, 812 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final c = _controller();
    await tester.pumpWidget(_host(c, const CompareSheet(meId: 'me', themId: 'them')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    // Their declared 590 (205 + 130 + 255); a tie goes to me (lighter): 590 - 330 = 260.
    expect(find.textContaining('NEED 260  kg deadlift', findRichText: true), findsOneWidget);
    expect(find.textContaining('Your declared D3 250 is 10 short'), findsOneWidget);
    // The what-if starts at the needed weight: a tie on total, won on bodyweight.
    await tester.scrollUntilVisible(find.byIcon(Icons.remove_rounded), 200);
    await tester.drag(find.byType(ListView).first, const Offset(0, -200));
    await tester.pumpAndSettle();
    expect(find.text('WIN · lighter'), findsWidgets);

    // Dial the what-if down a notch: now it loses to their declared total.
    await tester.tap(find.byIcon(Icons.remove_rounded));
    await tester.pumpAndSettle();
    expect(find.text('257.5 kg'), findsOneWidget);
    expect(find.text('LOSE'), findsWidgets);

    // Best Lifter mode switches to DOTS.
    await tester.scrollUntilVisible(find.text('Best Lifter · DOTS'), -200);
    await tester.tap(find.text('Best Lifter · DOTS'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.textContaining('DOTS'), findsWidgets);
  });

  testWidgets('best lifter screen ranks contenders', (tester) async {
    tester.view.physicalSize = const Size(375 * 3, 812 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final c = _controller();
    await tester.pumpWidget(_host(c, const RaceScreen()));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
    expect(find.text('Best Lifter'), findsOneWidget);
    expect(find.text('WHO CAN STILL WIN'), findsOneWidget);
    expect(find.textContaining('Lifter THEM Test'), findsWidgets);
  });
}
