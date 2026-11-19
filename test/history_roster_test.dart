import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:liftwatch/data/liftingcast_client.dart';
import 'package:liftwatch/data/liftingcast_mapper.dart';
import 'package:liftwatch/data/meet_directory.dart';
import 'package:liftwatch/data/openpowerlifting_client.dart';
import 'package:liftwatch/data/opl_meets.dart';
import 'package:liftwatch/data/roster_import.dart';
import 'package:liftwatch/data/roster_scout.dart';
import 'package:liftwatch/engine/forecast.dart';
import 'package:liftwatch/engine/lifting_order.dart';
import 'package:liftwatch/engine/scoring.dart';
import 'package:liftwatch/models/meet_models.dart';
import 'package:liftwatch/state/meet_controller.dart';
import 'package:liftwatch/state/replay_feed.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Trimmed copies of openpowerlifting.org pages (same markup).
const mlistHtml = '''
<table><thead><tr><th>Fed</th><th>Date</th><th>Location</th><th>Competition</th><th>Lifters</th></tr></thead>
<tbody>
  <tr><td>USAPL</td><td>2026-11-14</td><td>USA-TX</td><td><a href="/m/usapl/TX-2026-40">Piney Woods Open</a></td><td>2</td></tr>
  <tr><td>IPF</td><td>2026-01-31</td><td>UK</td><td><a href="/m/ipf/2601">Sheffield Powerlifting Championships</a></td><td>24</td></tr>
  <tr><td>USAPL</td><td>2026-11-15</td><td>USA-LA</td><td><a href="/m/usapl/LA-2026-09">Bayou &amp; Barbell Classic</a></td><td>40</td></tr>
</tbody></table>''';

String _row(String place, String user, String name, String sex, String equip, String cls, String bw, List<String> a, String total) => '''
  <tr class="">
    <td>$place</td>
    <td><a class="anchor" id="$user" href="#"></a><a class="" href="/u/$user">$name</a><a href="https://www.instagram.com/x/" class="instagram"><i class="iglogo"></i></a></td>
    <td>$sex</td><td>24</td><td>$equip</td><td>$cls</td><td>$bw</td>
    ${[for (var i = 0; i < 12; i++) '<td class="${['squat', 'bench', 'deadlift'][i ~/ 4]}">${a[i]}</td>'].join()}
    <td>$total</td><td>100.00</td>
  </tr>''';

final meetHtml = '''
<h1 id="meet">2026 USAPL Piney Woods Open</h1>
<p>2026-11-14, USA-TX, Lufkin</p>
<table><thead><tr><th>Place</th><th>Lifter</th><th>Sex</th><th>Age</th><th>Equip</th><th>Class</th><th>Weight</th>
<th colspan="4">Squat</th><th colspan="4">Bench</th><th colspan="4">Deadlift</th><th>Total</th><th>Dots</th></tr></thead>
<tbody>
  <td colspan="21" class="divheader">Women Raw 63 FR-O</td>
  ${_row('1', 'janedoe', 'Jane Doe', 'F', 'Raw', '63', '62.1', ['120', '-127.5', '127.5', '', '70', '75', '-77.5', '', '150', '160', '167.5', ''], '370')}
  <td colspan="21" class="divheader">Men Raw 83 MR-O</td>
  ${_row('1', 'johnsmith1', 'John Smith #1', 'M', 'Raw', '83', '82.4', ['200', '210', '', '', '130', '-135', '-135', '', '240', '250', '-260', ''], '590')}
  ${_row('DQ', 'bobbomb', 'Bob Bomb', 'M', 'Raw', '83', '81', ['-200', '-200', '-200', '', '', '', '', '', '', '', '', ''], '')}
  ${_row('NS', 'noshow', 'No Show', 'M', 'Raw', '83', '', ['', '', '', '', '', '', '', '', '', '', '', ''], '')}
</tbody></table>''';

OplLifter _history(String name, String sex, List<(String date, double s, double b, double d, double bw, String cls)> rs,
        {String equipment = 'Raw'}) =>
    OplLifter(name: name, username: name.toLowerCase().replaceAll(' ', ''), results: [
      for (final r in rs)
        OplResult(
          date: r.$1, meetName: 'Meet ${r.$1}', federation: 'IPF', equipment: equipment, division: 'Open', //
          weightClass: r.$6, bodyweight: r.$5, squat: r.$2, bench: r.$3, deadlift: r.$4, total: r.$2 + r.$3 + r.$4,
          sex: sex, event: 'SBD',
        ),
    ]);

void main() {
  group('OpenPowerlifting meets', () {
    test('parses the bundled index', () {
      final index = OplMeetIndex.parse('# LiftWatch meet index\n# snapshot 2026-11-14 since 2016-01-01 meets 2\n'
          '2026-11-10\tUAEPL\tUAE-SHJ\tAUS University Championships\t73\ta\n'
          '2016-01-02\tUSPA\tUSA-CA\tNew Year Bash\t20\t\n');
      expect(index.snapshot, '2026-11-14');
      expect(index.since, '2016-01-01');
      expect(index.meets.map((m) => m.hasAttempts), [true, false]);
      expect(index.meets.first.key, 'UAEPL|2026-11-10|AUS University Championships');
    });

    test('parses a meet list and finds a meet path', () async {
      final list = OplMeetsClient.parseMeetList(mlistHtml);
      expect(list.length, 3);
      expect(list[2].name, 'Bayou & Barbell Classic');
      expect(list.first.path, 'usapl/TX-2026-40');

      final requests = <String>[];
      final client = OplMeetsClient(
        baseUrl: 'https://opl.test',
        client: MockClient((r) async {
          requests.add(r.url.path);
          return http.Response(mlistHtml, 200);
        }),
      );
      const ref = OplMeetRef(date: '2026-01-31', fed: 'IPF', name: 'Sheffield Powerlifting Championships', location: 'UK');
      expect(await client.resolvePath(ref), 'ipf/2601');
      expect(requests, ['/mlist/ipf/2026']);
      await expectLater(
        client.resolvePath(const OplMeetRef(date: '2026-01-31', fed: 'IPF', name: 'Something Else')),
        throwsA(isA<OplException>()),
      );
    });

    test('parses a meet page and replays every attempt', () {
      final page = OplMeetsClient.parseMeetPage(meetHtml, 'usapl/TX-2026-40');
      expect(page.name, '2026 USAPL Piney Woods Open');
      expect(page.date, '2026-11-14');
      expect(page.location, 'USA-TX, Lufkin');
      expect(page.hasAttempts, isTrue);
      expect(page.entries.length, 4);
      final john = page.entries[1];
      expect(john.name, 'John Smith'); // "#1" dropped
      expect(john.username, 'johnsmith1');
      expect(john.division, 'MR-O');
      expect(john.attempts[Lift.squat], [200, 210, null]);
      expect(john.best[Lift.bench], 130);

      final meet = page.toMeetState();
      expect(meet.lifters.length, 3); // the no-show has no attempts
      expect(meet.id, 'opl-usapl/TX-2026-40');
      final feed = ReplayFeed(meet.id)..load(meet);
      var steps = 0;
      while (feed.step(meet.platforms.first.id)) {
        steps++;
      }
      expect(steps, feed.totalAttempts);
      final done = feed.current!;
      final jane = done.lifters.values.firstWhere((l) => l.name == 'Jane Doe');
      final smith = done.lifters.values.firstWhere((l) => l.name == 'John Smith');
      final bob = done.lifters.values.firstWhere((l) => l.name == 'Bob Bomb');
      expect(Scoring.total(jane), 370);
      expect(Scoring.total(smith), 590); // squat 3 not taken = a pass
      expect(Scoring.isBombedOut(bob), isTrue);
      feed.dispose();
    });

    test('results-only pages are not replayable', () {
      const html = '<h1 id="meet">Old Meet</h1><p>2017-03-04, USA</p><table><thead><tr><th>Place</th><th>Lifter</th>'
          '<th>Sex</th><th>Equip</th><th>Class</th><th>Weight</th><th>Squat</th><th>Bench</th><th>Deadlift</th>'
          '<th>Total</th><th>Wilks</th></tr></thead><tbody><tr><td>1</td><td><a href="/u/al">Al Ott</a></td>'
          '<td>M</td><td>Raw</td><td>93</td><td>92</td><td>200</td><td>140</td><td>250</td><td>590</td><td>380</td></tr></tbody></table>';
      final page = OplMeetsClient.parseMeetPage(html, 'uspa/1701');
      expect(page.hasAttempts, isFalse);
      expect(page.entries.single.best[Lift.deadlift], 250);
      expect(page.entries.single.total, 590);
    });
  });

  group('meet list with a decade of meets', () {
    final now = DateTime(2026, 11, 18, 9);

    test('merges LiftingCast and OpenPowerlifting, filters by year and federation', () async {
      SharedPreferences.setMockInitialValues({});
      // The first top-up (when the list opens) is the baseline, not "new".
      var recent = OplMeetsClient.parseMeetList(mlistHtml);
      final dir = MeetDirectory(
        fetch: () async => [
          LcMeetSummary(id: 'mlc1', name: '2026 USA Powerlifting Piney Woods Open TX-2026-40', date: DateTime(2026, 11, 14)),
          LcMeetSummary(id: 'mlc2', name: 'Sheffield V Powerlifting Championships', date: DateTime(2026, 11, 21)),
        ],
        loadIndex: () async => OplMeetIndex([
          const OplMeetRef(date: '2026-11-14', fed: 'USAPL', name: 'Piney Woods Open', location: 'USA-TX', lifters: 57, hasAttempts: true),
          const OplMeetRef(date: '2026-01-31', fed: 'IPF', name: 'Sheffield Powerlifting Championships', location: 'UK', lifters: 24, hasAttempts: true),
          const OplMeetRef(date: '2017-05-06', fed: 'USPA', name: 'Spring Classic', location: 'USA-CA', lifters: 30),
        ], snapshot: '2026-11-14', since: '2016-01-01'),
        fetchOplRecent: () async => recent,
        prefs: await SharedPreferences.getInstance(),
        clock: () => now,
      );
      await dir.start();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final past = dir.list(bucket: MeetBucket.past);
      expect(past.map((m) => m.name), [
        'Bayou & Barbell Classic', // Nov 15, from the latest-meets list
        '2026 USA Powerlifting Piney Woods Open TX-2026-40', // one row for both sources
        'Sheffield Powerlifting Championships',
        'Spring Classic',
      ]);
      expect(past[1].lc?.id, 'mlc1');
      expect(past[1].opl?.lifters, 57);
      expect(past[1].opl?.path, 'usapl/TX-2026-40');
      expect(past[3].oplReplayable, isFalse);
      expect(dir.list(bucket: MeetBucket.upcoming).single.name, contains('Sheffield V'));
      expect(dir.years, [2026, 2017]);
      expect(dir.list(bucket: MeetBucket.past, year: 2017).single.name, 'Spring Classic');
      expect(dir.list(filter: MeetFilter.ipf).map((m) => m.name),
          ['Sheffield V Powerlifting Championships', 'Sheffield Powerlifting Championships']);
      expect(dir.list(filter: MeetFilter.uspa).single.federation, 'USPA');
      expect(dir.list(query: 'usa-ca').single.name, 'Spring Classic');
      expect(dir.oplCount, 4);

      // Later top-ups add meets OpenPowerlifting has published since.
      final bayou = dir.list().firstWhere((m) => m.name == 'Bayou & Barbell Classic');
      expect(dir.isNew(bayou), isFalse); // the first top-up is the baseline
      recent = [...recent, const OplMeetRef(date: '2026-11-16', fed: 'PLU', name: 'K-Town Throwdown', path: 'plu/2661', hasAttempts: true)];
      await dir.refreshOpl();
      final ktown = dir.list().firstWhere((m) => m.name == 'K-Town Throwdown');
      expect(dir.isNew(ktown), isTrue);
      expect(ktown.opl?.path, 'plu/2661');
      // Paths learned from the list are kept for the bundled meets too.
      expect(dir.list().firstWhere((m) => m.name.startsWith('Sheffield P')).opl?.path, 'ipf/2601');
      dir.dispose();
    });

    test('name matching ignores years, sanction numbers and federation words', () {
      expect(MeetDirectory.nameSimilarity('2026 USA Powerlifting Piney Woods Open TX-2026-40', 'Piney Woods Open'), 1);
      expect(MeetDirectory.nameSimilarity('PLU Strength Union Powerlifting Fall Classic (26)', 'Strength Union Powerlifting Fall Classic'), 1);
      expect(MeetDirectory.nameSimilarity('Winter Classic 2026 (AK-2026-03)', 'Spring Classic'), lessThan(0.5));
    });
  });

  group('scoring formulas', () {
    Lifter lifter(String g, double? bw, {String cls = ''}) =>
        Lifter(id: 'x', name: 'X', gender: g, bodyweight: bw, weightClass: cls, platformId: 'p');
    MeetState meet(Lifter l, ScoringFormula f, {Map<String, double> wr = const {}, Map<String, ScoutLine> scout = const {}}) =>
        MeetState(id: 's', name: 'S', source: MeetSource.liftingCast, lifters: {l.id: l}, platforms: const [], scoring: f, worldRecords: wr, scouting: scout);

    test('IPF GL points and their inverse', () {
      expect(Scoring.gl(927.5, 93, 'M', 'Raw'), closeTo(121.3, 0.2));
      expect(Scoring.gl(451.5, 46.9, 'F', 'Raw'), closeTo(125.2, 0.3)); // OpenPowerlifting shows 125.21
      final l = lifter('M', 93);
      final m = meet(l, ScoringFormula.gl);
      final t = Scoring.totalToOutscore(m, l, 121.3);
      expect(Scoring.points(m, l, t), greaterThan(121.3));
      expect(Scoring.points(m, l, t - 2.5), lessThanOrEqualTo(121.3));
    });

    test('Sheffield: % of the world record in the class', () {
      const wr = {'M|Raw|93': 927.5, 'M|Raw|105': 980.0, 'F|Raw|63': 582.5};
      final weighed = lifter('M', 92.8);
      expect(Scoring.points(meet(weighed, ScoringFormula.recordPct, wr: wr), weighed, 927.5), closeTo(100, 1e-9));
      // Before weigh-ins the class comes from their latest meet.
      final pre = lifter('M', null, cls: 'All');
      const s = ScoutLine(oplName: 'X', username: 'x', weightClass: '105', bodyweight: 104);
      final m = meet(pre, ScoringFormula.recordPct, wr: wr, scout: {'x': s});
      expect(Scoring.points(m, pre, 980), closeTo(100, 1e-9));
      expect(Scoring.totalToOutscore(m, pre, 100), 982.5);
      expect(Scoring.canScore(meet(pre, ScoringFormula.recordPct, wr: wr), pre), isFalse);
      expect(Scoring.ipfClassFor(120.4, 'M'), '120+');
      expect(Scoring.ipfClassFor(84, 'F'), '84');
    });

    test('formula per meet and LiftingCast record tables', () {
      expect(ScoringFormulaX.forMeet('Sheffield V Powerlifting Championships', 'IPF', hasRecords: true), ScoringFormula.recordPct);
      expect(ScoringFormulaX.forMeet('2026 IPF Sheffield Powerlifting Championships', 'IPF'), ScoringFormula.gl);
      expect(ScoringFormulaX.forMeet('Ever Greenville Classic', 'Powerlifting America'), ScoringFormula.gl);
      expect(ScoringFormulaX.forMeet('2026 USAPL Longhorn Open', 'USAPL'), ScoringFormula.dots);
      final wr = LiftingCastMapper.worldRecordTotals({
        'MALE': {
          'RAW': {
            'T': {
              'O': {'74': {'FP': {'T': {'W': 891.5}}}, '120+': {'FP': {'T': {'W': 1152.5}}}},
              'J': {'74': {'FP': {'T': {'W': 800}}}, '53': {'FP': {'T': {'W': 500}}}},
            },
          },
        },
        'FEMALE': {'EQUIPPED': {'T': {'O': {'84+': {'FP': {'T': {'W': 900}}}}}}},
      });
      expect(wr, {'M|Raw|74': 891.5, 'M|Raw|120+': 1152.5, 'M|Raw|53': 500, 'F|Equipped|84+': 900});
      final meet = LiftingCastMapper.map('mshef', {
        'mshef': {'name': 'Sheffield V Powerlifting Championships', 'federation': 'IPF', 'date': '11/21/2026', 'units': 'KG'},
        'crecords': {'data': {'MALE': {'RAW': {'T': {'O': {'74': {'FP': {'T': {'W': 891.5}}}}}}}}},
      });
      expect(meet.scoring, ScoringFormula.recordPct);
      expect(meet.worldRecords, {'M|Raw|74': 891.5});
    });
  });

  group('scouting', () {
    test('sums up recent results from before the meet', () {
      final h = _history('Cranon Worford', 'F', [
        ('2026-11-30', 160, 120, 240, 75, '76'), // after the meet: ignored
        ('2026-06-10', 230, 135, 260.5, 75.6, '76'),
        ('2026-03-01', 232.5, 130, 266.5, 75.2, '76'),
        ('2023-01-01', 250, 150, 280, 83, '84'), // over two years old
      ]);
      final s = RosterScout.summarize(h, gender: 'F', equipment: 'Raw', before: DateTime(2026, 11, 21))!;
      expect(s.squat, 232.5);
      expect(s.deadlift, 266.5);
      expect(s.total, 629);
      expect(s.totalDate, '2026-03-01');
      expect(s.weightClass, '76');
      expect(s.bodyweight, 75.6);
      expect(s.meets, 3);
      expect(s.recent, isTrue);
      expect(RosterScout.summarize(h, gender: 'M', equipment: 'Raw', before: DateTime(2026, 11, 21)), isNull);
      expect(RosterScout.normalize('Amélie Picher-Plante'), 'amelie picher plante');
      expect(RosterScout.normalize('Alba Boström #2'), 'alba bostrom');
    });

    test('lookups run once, skip near-miss names and are cached', () async {
      SharedPreferences.setMockInitialValues({});
      final calls = <String>[];
      final scout = RosterScout(
        prefs: await SharedPreferences.getInstance(),
        lookup: (name) async {
          calls.add(name);
          final found = name == 'Will Ball' ? 'Will Ballard' : name;
          return [_history(found, 'M', [('2026-03-01', 330, 220, 380, 92.5, '93')])];
        },
      );
      await scout.scout(['Will Ball', 'Jesus Olivares', 'Jesus Olivares']);
      while (scout.busy) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(calls, ['Will Ball', 'Jesus Olivares']);
      expect(scout.lineFor('Will Ball', gender: 'M', equipment: 'Raw'), isNull);
      expect(scout.lineFor('Jesus Olivares', gender: 'M', equipment: 'Raw')?.total, 930);
      await scout.scout(['Jesus Olivares']);
      expect(calls.length, 2);
      // A handler can link the right lifter by hand.
      scout.assign('Will Ball', _history('Will Ball', 'M', [('2026-06-01', 340, 225, 365, 92.8, '93')]));
      expect(scout.lineFor('Will Ball', gender: 'M', equipment: 'Raw')?.total, 930);
    });

    test('reads profile pages, including a name several lifters share', () async {
      const single = '''
<h1><span class="">Tiffany Chapon</span> (F)<a href="https://instagram.com/x/" class="instagram"><i class="iglogo"></i></a></h1>
<h2>Personal Bests</h2><table><thead><tr><th>Equip</th><th>Squat</th><th>Bench</th><th>Deadlift</th><th>Total</th><th>Dots</th><th></th></tr></thead>
<tbody><tr><td>Raw</td><td class="squat">172</td><td class="bench">107.5</td><td class="deadlift">177.5</td><td>454.5</td><td>600</td><td></td></tr></tbody></table>
<h2>Competition Results <a href="/api/liftercsv/tiffanychapon"><button>Download CSV</button></a></h2>
<table><thead><tr><th>Place</th><th>Fed</th><th>Date</th><th>Location</th><th>Competition</th><th>Division</th><th>Age</th><th>Equip</th>
<th>Class</th><th>Weight</th><th colspan="4">Squat</th><th colspan="4">Bench</th><th colspan="4">Deadlift</th><th>Total</th><th>Dots</th></tr></thead>
<tbody>
<tr><td>1</td><td>IPF</td><td>2026-06-13</td><td>Lithuania</td><td><a href="/m/ipf/2603#tiffanychapon">World Classic Powerlifting Championships</a></td>
<td>Open</td><td>24~</td><td>Raw</td><td>47</td><td>46.8</td>
<td class="squat">157.5</td><td class="squat">167.5</td><td class="squat">170.5</td><td class="squat"></td>
<td class="bench">100</td><td class="bench">105</td><td class="bench">-107.5</td><td class="bench"></td>
<td class="deadlift">165</td><td class="deadlift">175</td><td class="deadlift">177.5</td><td class="deadlift"></td><td>453</td><td>5</td></tr>
<tr><td>1</td><td>IPF</td><td>2026-01-31</td><td>UK</td><td><a href="/m/ipf/2601">Sheffield Powerlifting Championships</a></td>
<td>Open</td><td>24</td><td>Raw</td><td></td><td>46.9</td><td class="squat">169</td><td class="bench">107.5</td><td class="deadlift">175</td><td>451.5</td><td>5</td></tr>
</tbody></table>''';
      final one = OpenPowerliftingClient.parseLifterPage(single, 'tiffanychapon');
      expect(one.single.name, 'Tiffany Chapon');
      expect(one.single.results.length, 2);
      final worlds = one.single.results.first;
      expect([worlds.date, worlds.squat, worlds.bench, worlds.deadlift, worlds.total, worlds.weightClass, worlds.sex, worlds.event],
          ['2026-06-13', 170.5, 105, 177.5, 453, '47', 'F', 'SBD']);
      expect(one.single.results[1].squat, 169);

      String section(String user, String name, String sex, String date, String total) =>
          '<h2><a href="/u/$user"><span class="">$name</span> ($sex)</a></h2><table><thead><tr><th>Place</th><th>Fed</th><th>Date</th>'
          '<th>Location</th><th>Competition</th><th>Division</th><th>Age</th><th>Equip</th><th>Class</th><th>Weight</th><th>Squat</th>'
          '<th>Bench</th><th>Deadlift</th><th>Total</th><th>Dots</th></tr></thead><tbody><tr><td>1</td><td>IPF</td><td>$date</td><td>USA</td>'
          '<td><a href="/m/ipf/1">Meet</a></td><td>Open</td><td></td><td>Raw</td><td>74</td><td>73.3</td><td class="squat">340</td>'
          '<td class="bench">207.5</td><td class="deadlift">344</td><td>$total</td><td>649</td></tr></tbody></table>';
      final page = '<h1>Lifter Disambiguation</h1>'
          '${section('austinperkins1', 'Austin Perkins #1', 'M', '2026-06-13', '891.5')}'
          '${section('austinperkins2', 'Austin Perkins #2', 'M', '2025-04-01', '500')}'
          '${section('austinperkins3', 'Austin Perkins #3', 'F', '2026-02-01', '300')}';
      final many = OpenPowerliftingClient.parseLifterPage(page, 'austinperkins');
      expect(many.map((l) => '${l.username} ${l.name} ${l.results.single.sex}'),
          ['austinperkins1 Austin Perkins M', 'austinperkins2 Austin Perkins M', 'austinperkins3 Austin Perkins F']);
      expect(OpenPowerliftingClient.usernameFor('Amélie Picher-Plante'), 'ameliepicherplante');
      expect(RosterScout.nameVariants('Mike Slabic'), ['Mike Slabic', 'michael slabic', 'mikey slabic']);
      expect(RosterScout.nameVariants('Will Ball').length, 4);
      expect(RosterScout.nameVariants('Kjell Bakkelund'), ['Kjell Bakkelund']);

      SharedPreferences.setMockInitialValues({});
      final scout = RosterScout(prefs: await SharedPreferences.getInstance(), lookup: (_) async => many);
      await scout.scout(['Austin Perkins']);
      while (scout.busy) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      final line = scout.lineFor('Austin Perkins', gender: 'M', equipment: 'Raw', meetDate: DateTime(2026, 11, 21))!;
      expect(line.username, 'austinperkins1'); // the man with the latest meet
      expect(line.total, 891.5);
      expect(line.namesakes, 1); // #2 also competed in the last three years (#3 is a woman)
    });

    test('forecasts and orders a meet that has not started', () {
      Lifter pre(String id, String name) =>
          Lifter(id: id, name: name, gender: 'M', division: 'Men', weightClass: 'All', platformId: 'p', lot: id.codeUnitAt(0));
      const a = ScoutLine(oplName: 'A', username: 'a', weightClass: '93', bodyweight: 92.5, squat: 330, bench: 220, deadlift: 380, total: 930);
      const b = ScoutLine(oplName: 'B', username: 'b', weightClass: '93', bodyweight: 92.9, squat: 300, bench: 200, deadlift: 350, total: 850);
      final meet = MeetState(
        id: 'pre',
        name: 'Pre',
        source: MeetSource.liftingCast,
        lifters: {'a': pre('a', 'A'), 'b': pre('b', 'B'), 'c': pre('c', 'C')},
        platforms: const [PlatformState(id: 'p', name: 'Platform 1')],
        scoring: ScoringFormula.gl,
        scouting: {'a': a, 'b': b},
      );
      expect(meet.notStarted, isTrue);
      final f = Forecast.of(meet);
      final fa = f.lifter(meet.lifter('a')!);
      expect(fa.hasData, isTrue);
      expect(fa.ceiling, greaterThan(850));
      expect(fa.expected, inInclusiveRange(820, 930));
      expect(f.lifter(meet.lifter('c')!).hasData, isFalse);
      final race = f.race(const RaceFilter(gender: 'M'));
      expect(race.entries.length, 2); // C has no history and no attempts
      expect(race.leader!.forecast.lifter.id, 'a');
      // Openers come from 91% of their best until declared.
      final order = LiftingOrder.build(meet, 'p');
      expect(order.queue.first.lifter.id, 'b');
      expect(order.queue.first.weight, 272.5); // 300 × 0.91 = 273 → 272.5
      expect(Scoring.bodyweightIsEstimate(meet, meet.lifter('a')!), isTrue);
    });
  });

  group('roster import', () {
    test('reads pasted lists in several shapes', () {
      final e = RosterParser.parse('''
1. Will Ball, 93, M, USA
2. Cranon Worford 76kg
• JESUS OLIVARES (USA) 120+
Austin Perkins\t74\tMale
Sign in to see more
Anthony McNaughton - 105
''');
      expect(e.map((x) => x.name), ['Will Ball', 'Cranon Worford', 'Jesus Olivares', 'Austin Perkins', 'Anthony McNaughton']);
      expect(e.map((x) => x.weightClass), ['93', '76', '120+', '74', '105']);
      expect(e.first.gender, 'M');
      expect(e.first.team, 'USA');
      expect(e[2].team, 'USA');
    });

    test('reads a CSV with a header and an HTML table', () {
      final csv = RosterParser.parse('Name,Sex,Weight Class,Team\nTiffany Chapon,F,47,FRA\nSara Naldi,F,57,ITA\n');
      expect(csv.map((x) => '${x.name}|${x.gender}|${x.weightClass}|${x.team}'), ['Tiffany Chapon|F|47|FRA', 'Sara Naldi|F|57|ITA']);
      final html = RosterParser.htmlToText('<html><head><title>x</title></head><body><nav><a>Home</a></nav>'
          '<table><tr><th>Athlete</th><th>Class</th></tr><tr><td>Gustav Hedlund</td><td>105</td></tr>'
          '<tr><td>Kjell Bakkelund</td><td>66</td></tr></table><script>var a=1;</script></body></html>');
      final rows = RosterParser.parse(html);
      expect(rows.map((x) => '${x.name} ${x.weightClass}'), ['Gustav Hedlund 105', 'Kjell Bakkelund 66']);
    });
  });

  group('controller', () {
    test('opens an imported roster, scouts it and fills in sex', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final scout = RosterScout(
        prefs: prefs,
        lookup: (name) async => name == 'Tiffany Chapon'
            ? [_history('Tiffany Chapon', 'F', [('2026-06-01', 170, 108, 177, 46.9, '47')])]
            : const [],
      );
      final c = MeetController(prefs, scout);
      await c.openRoster(const RosterDraft(
        id: 'roster-1',
        name: 'Sheffield V line-up',
        federation: 'IPF',
        entries: [RosterEntry(name: 'Tiffany Chapon'), RosterEntry(name: 'Nobody Known', gender: 'M')],
      ));
      while (scout.busy) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      final meet = c.meet!;
      expect(meet.source, MeetSource.roster);
      expect(meet.scoring, ScoringFormula.gl);
      expect(meet.scouting.length, 1);
      final tiff = meet.lifters.values.firstWhere((l) => l.name == 'Tiffany Chapon');
      expect(tiff.gender, 'F');
      expect(c.scoutMissing(meet.lifters.values.firstWhere((l) => l.name == 'Nobody Known')), isTrue);
      expect(Forecast.of(meet).race(const RaceFilter(gender: 'F')).leader?.forecast.lifter.name, 'Tiffany Chapon');
      expect(c.savedRosters.single.name, 'Sheffield V line-up');

      // Adding names to an open meet; duplicates are skipped.
      await c.importRoster(const [RosterEntry(name: 'Tiffany Chapon'), RosterEntry(name: 'Sara Naldi', gender: 'F')]);
      expect(c.meet!.lifters.length, 3);
      expect(c.meet!.lifters.values.where((l) => l.imported).length, 3);
      c.setScoring(ScoringFormula.dots);
      expect(c.meet!.scoring, ScoringFormula.dots);
      c.dispose();
    });
  });
}
