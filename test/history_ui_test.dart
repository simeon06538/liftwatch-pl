import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:liftwatch/data/liftingcast_client.dart';
import 'package:liftwatch/data/meet_directory.dart';
import 'package:liftwatch/data/opl_meets.dart';
import 'package:liftwatch/data/roster_scout.dart';
import 'package:liftwatch/models/meet_models.dart';
import 'package:liftwatch/state/meet_controller.dart';
import 'package:liftwatch/ui/app.dart';
import 'package:liftwatch/ui/meet_picker_screen.dart';
import 'package:liftwatch/ui/opl_results_sheet.dart';
import 'package:liftwatch/ui/roster_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'history_roster_test.dart' show meetHtml, mlistHtml;

Widget _host(MeetController c, Widget child) => MaterialApp(
      home: MeetScope(controller: c, child: Scaffold(body: child)),
    );

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(375 * 3, 812 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

/// The meet list's live dot pulses forever, so it never settles.
Future<void> _pumpFor(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 300));
  }
}

void main() {
  testWidgets('meet list shows a decade of OpenPowerlifting meets', (tester) async {
    _phone(tester);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final dir = MeetDirectory(
      fetch: () async => [LcMeetSummary(id: 'mlc2', name: 'Sheffield V Powerlifting Championships', date: DateTime(2099, 11, 21))],
      loadIndex: () async => OplMeetIndex([
        const OplMeetRef(date: '2026-01-31', fed: 'IPF', name: 'Sheffield Powerlifting Championships', location: 'UK', lifters: 24, hasAttempts: true),
        const OplMeetRef(date: '2016-03-05', fed: 'USPA', name: 'Old Results Only', location: 'USA-CA', lifters: 30),
      ], since: '2016-01-01'),
      prefs: prefs,
    );
    final c = MeetController(prefs, RosterScout(prefs: prefs, lookup: (_) async => const []));
    await tester.pumpWidget(_host(c, MeetPickerScreen(directory: dir)));
    await _pumpFor(tester);
    expect(tester.takeException(), isNull);
    final list = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.text('Past 2'), 200, scrollable: list);
    expect(find.textContaining('2 past meets since 2016 from OpenPowerlifting'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Old Results Only'), 200, scrollable: list);
    expect(find.text('Sheffield Powerlifting Championships'), findsOneWidget);
    expect(find.text('OPL'), findsNWidgets(2));
    expect(find.text('RESULTS'), findsOneWidget); // no attempts recorded
    expect(find.text('Results'), findsOneWidget);
    expect(find.textContaining('IPF · UK · 24 lifters'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('All years'), -200, scrollable: list);
    await tester.tap(find.text('All years'));
    await _pumpFor(tester);
    await tester.tap(find.text('2016').last);
    await _pumpFor(tester);
    expect(find.text('Past 1'), findsOneWidget);
    dir.dispose();
    c.dispose();
  });

  testWidgets('results sheet lists standings and offers a replay', (tester) async {
    _phone(tester);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final c = MeetController(prefs, RosterScout(prefs: prefs, lookup: (_) async => const []));
    final client = OplMeetsClient(
      baseUrl: 'https://opl.test',
      client: MockClient((r) async => http.Response(r.url.path.startsWith('/mlist') ? mlistHtml : meetHtml, 200)),
    );
    const ref = OplMeetRef(date: '2026-11-14', fed: 'USAPL', name: 'Piney Woods Open', location: 'USA-TX', lifters: 4, hasAttempts: true);
    await tester.pumpWidget(_host(c, OplResultsSheet(meet: ref, client: client)));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('2026 USAPL Piney Woods Open'), findsOneWidget);
    expect(find.text('Replay attempt by attempt'), findsOneWidget);
    expect(find.text('WOMEN · RAW · FR-O'), findsOneWidget);
    expect(find.text('John Smith'), findsOneWidget);
    expect(find.text('590 kg'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'jane');
    await tester.pumpAndSettle();
    expect(find.text('John Smith'), findsNothing);
    expect(find.text('Jane Doe'), findsOneWidget);
    c.dispose();
  });

  testWidgets('roster sheet ranks scouted lifters before the meet', (tester) async {
    _phone(tester);
    tester.view.physicalSize = const Size(375 * 3, 1500 * 3);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final c = MeetController(prefs, RosterScout(prefs: prefs, lookup: (_) async => const []));
    Lifter pre(String id, String name) =>
        Lifter(id: id, name: name, gender: 'M', division: 'Men', weightClass: 'All', platformId: 'p', lot: id.codeUnitAt(0));
    c.meet = MeetState(
      id: 'sheffield-v',
      name: 'Sheffield V Powerlifting Championships',
      source: MeetSource.liftingCast,
      lifters: {'a': pre('a', 'Jesus Olivares'), 'b': pre('b', 'Austin Perkins'), 'c': pre('c', 'Nobody Found')},
      platforms: const [PlatformState(id: 'p', name: 'Platform 1')],
      scoring: ScoringFormula.recordPct,
      worldRecords: const {'M|Raw|120+': 1152.5, 'M|Raw|74': 891.5},
      scouting: const {
        'a': ScoutLine(oplName: 'Jesus Olivares', username: 'jesusolivares', weightClass: '120+', bodyweight: 186, squat: 440, bench: 262.5, deadlift: 452.5, total: 1154, totalDate: '2026-10-04'),
        'b': ScoutLine(oplName: 'Austin Perkins', username: 'austinperkins', weightClass: '74', bodyweight: 73.5, squat: 330, bench: 205, deadlift: 360, total: 891.5, totalDate: '2026-06-10'),
      },
    );
    await tester.pumpWidget(_host(c, const Column(children: [PreMeetBanner(), Expanded(child: RosterSheet())])));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.textContaining('Not started · 3 lifters · 2 scouted'), findsOneWidget);
    expect(find.text('PROJECTED STANDINGS'), findsOneWidget);
    expect(find.textContaining('% of WR'), findsWidgets);
    expect(find.textContaining('120+ kg · bw 186 · best 1154 (2026-10)'), findsOneWidget);
    // Ranked by forecast score; the unscouted lifter has no rank.
    final olivares = tester.getTopLeft(find.text('Jesus Olivares')).dy;
    final perkins = tester.getTopLeft(find.text('Austin Perkins')).dy;
    final nobody = tester.getTopLeft(find.text('Nobody Found')).dy;
    expect(nobody, greaterThan(olivares));
    expect(nobody, greaterThan(perkins));
    c.dispose();
  });
}
