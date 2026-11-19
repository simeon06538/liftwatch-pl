import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liftwatch/data/roster_scout.dart';
import 'package:liftwatch/models/meet_models.dart';
import 'package:liftwatch/state/meet_controller.dart';
import 'package:liftwatch/ui/app.dart';
import 'package:liftwatch/ui/compare_sheet.dart';
import 'package:liftwatch/ui/lifter_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('pre-meet scouted meet renders every tab and sheet', (tester) async {
    tester.view.physicalSize = const Size(375 * 3, 812 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final c = MeetController(prefs, RosterScout(prefs: prefs, lookup: (_) async => const []));
    Lifter pre(String id, String name, String g) =>
        Lifter(id: id, name: name, gender: g, division: g == 'F' ? 'Women' : 'Men', weightClass: 'All', platformId: 'p', flight: 'B');
    ScoutLine s(String n, String cls, double bw, double sq, double b, double d) => ScoutLine(
        oplName: n, username: n.toLowerCase().replaceAll(' ', ''), weightClass: cls, bodyweight: bw, squat: sq, bench: b,
        deadlift: d, total: sq + b + d, totalDate: '2026-06-13', totalMeet: 'Worlds', lastDate: '2026-06-13', lastMeet: 'Worlds', meets: 12, namesakes: n.startsWith('Austin') ? 1 : 0);
    c.meet = MeetState(
      id: 'm6koi8qpa8sa',
      name: 'Sheffield V Powerlifting Championships',
      source: MeetSource.liftingCast,
      date: '11/21/2026',
      federation: 'IPF',
      lifters: {
        'a': pre('a', 'Jesus Olivares', 'M'),
        'b': pre('b', 'Austin Perkins', 'M'),
        'c': pre('c', 'Aimene Nouari', 'M'),
        'd': pre('d', 'Tiffany Chapon', 'F'),
        'e': pre('e', 'Sara Naldi', 'F'),
      },
      platforms: const [PlatformState(id: 'p', name: 'Platform 1')],
      scoring: ScoringFormula.recordPct,
      worldRecords: const {'M|Raw|120+': 1152.5, 'M|Raw|74': 891.5, 'F|Raw|47': 453, 'F|Raw|57': 530.5},
      scouting: {
        'a': s('Jesus Olivares', '120+', 186, 440, 262.5, 452.5),
        'b': s('Austin Perkins', '74', 73.3, 340, 207.5, 344),
        'd': s('Tiffany Chapon', '47', 46.8, 172, 107.5, 177.5),
        'e': s('Sara Naldi', '57', 56.8, 205, 125, 200.5),
      },
    );
    c.watched = {'b', 'a'};
    c.primaryId = 'b';
    await tester.pumpWidget(MaterialApp(home: MeetScope(controller: c, child: const AppShell())));
    Future<void> settle() async {
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 250));
      }
    }

    await settle();
    expect(tester.takeException(), isNull, reason: 'Live');
    for (final name in ['Order', 'Watch', 'Best', 'Teams', 'QTs']) {
      await tester.tap(find.text(name).last, warnIfMissed: false);
      await settle();
      expect(tester.takeException(), isNull, reason: name);
    }
    final ctx = tester.element(find.byType(AppShell));
    showCompareSheet(ctx, meId: 'b', themId: 'a');
    await settle();
    expect(tester.takeException(), isNull, reason: 'compare');
    expect(find.textContaining('Best Lifter · % of WR'), findsOneWidget);
    await tester.drag(find.byType(Scrollable).last, const Offset(0, -600));
    await settle();
    expect(tester.takeException(), isNull, reason: 'compare scrolled');
    Navigator.of(ctx).pop();
    await settle();
    showLifterSheet(ctx, c, c.meet!.lifter('b')!);
    await settle();
    await tester.scrollUntilVisible(find.textContaining('SCOUTED · LAST 2 YEARS'), 200, scrollable: find.byType(Scrollable).last);
    await settle();
    expect(find.textContaining('2 lifters named Austin Perkins'), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'lifter sheet');
    c.dispose();
  });
}
