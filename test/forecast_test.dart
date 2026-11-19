import 'package:flutter_test/flutter_test.dart';
import 'package:liftwatch/data/liftingcast_client.dart';
import 'package:liftwatch/data/meet_directory.dart';
import 'package:liftwatch/engine/forecast.dart';
import 'package:liftwatch/engine/head_to_head.dart';
import 'package:liftwatch/engine/scoring.dart';
import 'package:liftwatch/models/meet_models.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _p = 'p1';

/// [lifts]: for each lift, a list of (weight, result) with null result = declared only.
Lifter _l(String id, double bw, Map<Lift, List<(double, LiftResult)>> lifts,
        {String gender = 'M', String cls = '83', int lot = 1, String equipment = 'Raw'}) =>
    Lifter(
      id: id,
      name: 'Lifter $id',
      gender: gender,
      equipment: equipment,
      weightClass: cls,
      bodyweight: bw,
      lot: lot,
      platformId: _p,
      attempts: {
        for (final e in lifts.entries)
          e.key: [
            for (var i = 0; i < e.value.length; i++)
              Attempt(lift: e.key, number: i + 1, weight: e.value[i].$1, result: e.value[i].$2),
          ],
      },
    );

const _g = LiftResult.good;
const _b = LiftResult.bad;
const _d = LiftResult.pending;

MeetState _meet(List<Lifter> ls) => MeetState(
      id: 'm${ls.map((l) => l.id).join()}${ls.hashCode}',
      name: 'Test',
      source: MeetSource.liftingCast,
      lifters: {for (final l in ls) l.id: l},
      platforms: const [PlatformState(id: _p, name: 'Platform 1')],
    );

/// Squat and bench done, deadlift [d1] good and [d2] good, [d3] declared.
Lifter _onD3(String id, double bw, double s, double b, double d2, double d3, {int lot = 1}) => _l(id, bw, {
      Lift.squat: [(s - 20, _g), (s - 10, _g), (s, _g)],
      Lift.bench: [(b - 10, _g), (b - 5, _g), (b, _g)],
      Lift.deadlift: [(d2 - 15, _g), (d2, _g), (d3, _d)],
    }, lot: lot);

void main() {
  group('forecast', () {
    test('a finished lifter has one outcome: their total', () {
      final a = _onD3('a', 82, 200, 130, 240, 250);
      final done = a.copyWith(attempts: {
        ...a.attempts,
        Lift.deadlift: [
          const Attempt(lift: Lift.deadlift, number: 1, weight: 225, result: _g),
          const Attempt(lift: Lift.deadlift, number: 2, weight: 240, result: _g),
          const Attempt(lift: Lift.deadlift, number: 3, weight: 250, result: _b),
        ],
      });
      final f = Forecast.of(_meet([done])).lifter(done);
      expect(f.finished, isTrue);
      expect(f.outcomes, hasLength(1));
      expect(f.floor, 570);
      expect(f.ceiling, 570);
      expect(f.expected, 570);
    });

    test('one attempt left splits into make and miss at the meet make rate', () {
      final a = _onD3('a', 82, 200, 130, 240, 250);
      final fc = Forecast.of(_meet([a]));
      final f = fc.lifter(a);
      final p = fc.model.make(Lift.deadlift, 3);
      expect(f.outcomes.map((o) => o.total), [570, 580]);
      expect(f.outcomes.last.p, closeTo(p, 1e-9));
      expect(f.outcomes.fold(0.0, (s, o) => s + o.p), closeTo(1, 1e-9));
      expect(f.floor, 570);
      expect(f.ceiling, 580);
      expect(f.bombChance, 0);
    });

    test('two misses on squat leave a bomb-out risk on the third', () {
      final a = _l('a', 82, {
        Lift.squat: [(200, _b), (200, _b), (200, _d)],
        Lift.bench: [(130, _d)],
        Lift.deadlift: [(240, _d)],
      });
      final fc = Forecast.of(_meet([a]));
      final f = fc.lifter(a);
      // Mostly the third squat; three missed benches or deadlifts add a little.
      final squatMiss = 1 - fc.model.make(Lift.squat, 3);
      expect(f.bombChance, greaterThan(squatMiss));
      expect(f.bombChance, lessThan(squatMiss + 0.02));
      expect(f.floor, 0);
      // Undeclared 2nd/3rd attempts are forecast from the usual jumps.
      expect(f.ceiling, greaterThan(200 + 130 + 240));
    });

    test('make rates lean on the meet data as it comes in', () {
      final lifters = [
        for (var i = 0; i < 30; i++)
          _l('x$i', 82, {
            Lift.squat: [(200, _g), (210, _g), (220, _b)],
          }, lot: i),
      ];
      final m = Forecast.of(_meet(lifters)).model;
      expect(m.make(Lift.squat, 3), lessThan(0.3)); // 0 of 30 made, prior 58%
      expect(m.make(Lift.squat, 1), greaterThan(0.95));
      expect(m.samples(Lift.squat, 3), 30);
    });

    test('opener for a lift not declared yet is estimated from other openers', () {
      final a = _l('a', 82, {
        Lift.squat: [(200, _d)],
      });
      // Someone else in the division has openers on all three lifts.
      final b = _l('b', 82, {
        Lift.squat: [(200, _d)],
        Lift.bench: [(130, _d)],
        Lift.deadlift: [(240, _d)],
      }, lot: 2);
      final f = Forecast.of(_meet([a, b])).lifter(a);
      expect(f.hasData, isTrue);
      expect(f.liftForecast[Lift.bench], greaterThan(100));
      expect(f.liftForecast[Lift.deadlift], greaterThan(200));
    });
  });

  test('a bench-only division totals just the bench', () {
    final a = _l('a', 82, {
      Lift.bench: [(140, _g), (150, _g), (155, _d)],
    });
    final b = _l('b', 82, {
      Lift.bench: [(130, _g), (140, _b), (140, _d)],
    }, lot: 2);
    final fc = Forecast.of(_meet([a, b]));
    final f = fc.lifter(a);
    expect(f.floor, 150);
    expect(f.ceiling, 155);
    expect(fc.race(const RaceFilter(gender: 'M')).leader!.lifter.id, 'a');
    expect(fc.race(const RaceFilter(gender: 'M')).leader!.status, RaceStatus.clinched);
  });

  test('attempts the lifting order has moved past are forfeited', () {
    // b withdrew after squats: bench and deadlift openers declared, never taken,
    // and the platform has moved on to deadlifts.
    final a = _onD3('a', 82, 200, 130, 240, 250);
    final b = _l('b', 82, {
      Lift.squat: [(190, _g), (200, _g), (210, _g)],
      Lift.bench: [(120, _d)],
      Lift.deadlift: [(230, _d)],
    }, lot: 2);
    final f = Forecast.of(_meet([a, b])).lifter(b);
    // The bench rounds are gone, so there is no way to post a total.
    expect(f.ceiling, 0);
    expect(f.bombChance, closeTo(1, 1e-9));
  });

  group('best lifter race', () {
    test('raw and equipped are separate awards', () {
      final raw = _l('r', 82, {Lift.squat: [(200, _d)], Lift.bench: [(130, _d)], Lift.deadlift: [(240, _d)]});
      final eq = _l('e', 82, {Lift.squat: [(260, _d)], Lift.bench: [(180, _d)], Lift.deadlift: [(260, _d)]},
          lot: 2, equipment: 'Equipped');
      final fc = Forecast.of(_meet([raw, eq]));
      expect(fc.filterFor(raw).equipment, 'Raw');
      expect(fc.race(fc.filterFor(raw)).entries.map((e) => e.lifter.id), ['r']);
      final solo = Forecast.of(_meet([raw]));
      expect(solo.filterFor(raw).equipment, isNull); // one kind only: no split
    });

    test('win chances add up to 100% and the favourite leads', () {
      final ls = [
        _onD3('a', 82, 220, 150, 260, 270, lot: 1),
        _onD3('b', 82, 200, 130, 240, 250, lot: 2),
        _onD3('c', 90, 230, 150, 270, 280, lot: 3),
      ];
      final race = Forecast.of(_meet(ls)).race(const RaceFilter(gender: 'M'));
      expect(race.entries.fold(0.0, (s, e) => s + e.winChance), closeTo(1, 1e-6));
      expect(race.leader!.lifter.id, 'a'); // lighter than c with nearly the same total
      expect(race.entryFor('b')!.status, RaceStatus.out); // 580 max can't reach a's banked 620
    });

    test('a lifter whose banked total beats every best case has clinched', () {
      final ls = [
        _onD3('a', 82, 250, 170, 290, 300, lot: 1),
        _onD3('b', 82, 200, 130, 240, 250, lot: 2),
      ];
      final race = Forecast.of(_meet(ls)).race(const RaceFilter(gender: 'M'));
      expect(race.leader!.status, RaceStatus.clinched);
      expect(race.leader!.winChance, closeTo(1, 1e-9));
    });

    test('contenders get the total that passes the favourite\'s forecast', () {
      final ls = [
        _onD3('a', 82, 220, 150, 260, 272.5, lot: 1),
        _onD3('b', 82, 220, 150, 255, 280, lot: 2),
      ];
      final meet = _meet(ls);
      final race = Forecast.of(meet).race(const RaceFilter(gender: 'M'));
      final other = race.entries.firstWhere((e) => !identical(e, race.leader));
      expect(other.status.alive, isTrue);
      final t = other.target!;
      expect(Scoring.dotsIn(meet, other.lifter, t), greaterThan(race.leader!.forecast.expectedScore));
      expect(Scoring.dotsIn(meet, other.lifter, t - 2.5), lessThanOrEqualTo(race.leader!.forecast.expectedScore));
    });
  });

  group('head to head', () {
    test('placing: a tie goes to the lighter lifter', () {
      final me = _onD3('me', 81.2, 200, 130, 240, 250, lot: 1);
      final them = _onD3('them', 82.5, 200, 130, 240, 250, lot: 2);
      final meet = _meet([me, them]);
      final h = HeadToHead.of(meet, me, them, CompareMode.placing);
      expect(h.tieWins, isTrue);
      final declared = h.scenario(Scenario.declared);
      expect(declared.theirTotal, 580);
      expect(declared.need.remainingLabel, 'deadlift');
      expect(declared.need.remaining, 250); // a tie is enough
      expect(h.verdict(h.myTotalIf(Lift.deadlift, 250), declared), Verdict.winOnBodyweight);
      expect(h.verdict(h.myTotalIf(Lift.deadlift, 247.5), declared), Verdict.lose);

      final reverse = HeadToHead.of(meet, them, me, CompareMode.placing);
      expect(reverse.scenario(Scenario.declared).need.remaining, 252.5);
      expect(reverse.verdict(reverse.myTotalIf(Lift.deadlift, 250), reverse.scenario(Scenario.declared)),
          Verdict.tieLoses);
    });

    test('now / declared / max targets step up with what they could still do', () {
      final me = _onD3('me', 82, 200, 130, 240, 250, lot: 1);
      final them = _onD3('them', 82, 205, 130, 240, 255, lot: 2);
      final h = HeadToHead.of(_meet([me, them]), me, them, CompareMode.placing);
      final now = h.scenario(Scenario.now).theirTotal;
      final declared = h.scenario(Scenario.declared).theirTotal;
      final forecast = h.scenario(Scenario.forecast).theirTotal;
      final max = h.scenario(Scenario.max).theirTotal;
      expect(now, 575);
      expect(declared, 590);
      expect(max, 590);
      expect(forecast, inInclusiveRange(now, max));
    });

    test('best lifter: needs a total that out-scores their DOTS', () {
      final me = _onD3('me', 74, 190, 125, 230, 240, lot: 1);
      final them = _onD3('them', 93, 220, 140, 260, 270, lot: 2);
      final meet = _meet([me, them]);
      final h = HeadToHead.of(meet, me, them, CompareMode.bestLifter);
      final s = h.scenario(Scenario.declared);
      expect(Scoring.dotsIn(meet, me, s.target), greaterThan(s.theirScore));
      expect(Scoring.dotsIn(meet, me, s.target - 2.5), lessThanOrEqualTo(s.theirScore));
      expect(s.need.remaining, s.target - 190 - 125);
    });

    test('a rival with no deadlift yet has no banked total', () {
      final me = _onD3('me', 82, 200, 130, 240, 250, lot: 1);
      final them = _l('them', 82, {
        Lift.squat: [(200, _g), (210, _g), (220, _g)],
        Lift.bench: [(130, _g), (135, _g), (140, _b)],
        Lift.deadlift: [(240, _d)],
      }, lot: 2);
      final h = HeadToHead.of(_meet([me, them]), me, them, CompareMode.placing);
      final banked = h.scenario(Scenario.now);
      expect(banked.scenario.label, 'Banked');
      expect(h.noTotalYet(banked), isTrue);
      expect(h.noTotalYet(h.scenario(Scenario.declared)), isFalse);
      expect(h.scenario(Scenario.declared).theirTotal, 595); // 220 + 135 + 240
    });

    test('a bombed-out rival is beaten by any total', () {
      final me = _onD3('me', 82, 200, 130, 240, 250, lot: 1);
      final them = _l('them', 82, {
        Lift.squat: [(200, _b), (200, _b), (200, _b)],
      }, lot: 2);
      final h = HeadToHead.of(_meet([me, them]), me, them, CompareMode.placing);
      expect(h.scenario(Scenario.max).theirTotal, 0);
      expect(h.scenario(Scenario.max).need.reached, isTrue);
    });
  });

  group('meet directory', () {
    final now = DateTime(2026, 11, 17, 12);
    LcMeetSummary m(String id, DateTime? d, [String name = 'Meet']) => LcMeetSummary(id: id, name: '$name $id', date: d);

    test('sorts meets into today, past and upcoming', () async {
      SharedPreferences.setMockInitialValues({});
      final dir = MeetDirectory(
        fetch: () async => [
          m('a', DateTime(2026, 11, 17)),
          m('b', DateTime(2026, 11, 14), '2026 USA Powerlifting Collegiate Cup'),
          m('c', DateTime(2026, 10, 1)),
          m('d', DateTime(2026, 12, 5)),
          m('e', null),
        ],
        prefs: await SharedPreferences.getInstance(),
        clock: () => now,
      );
      await dir.refresh();
      expect(dir.list(bucket: MeetBucket.today).map((x) => x.id), ['a']);
      expect(dir.list(bucket: MeetBucket.past).map((x) => x.id), ['b', 'c']); // newest first
      expect(dir.list(bucket: MeetBucket.upcoming).map((x) => x.id), ['d', 'e']);
      expect(dir.list(filter: MeetFilter.collegiate).map((x) => x.id), ['b']);
      expect(dir.list(filter: MeetFilter.usapl).map((x) => x.id), ['b']);
      expect(dir.list(query: 'meet c').map((x) => x.id), ['c']);
      expect(dir.newCount, 0); // the first list is the baseline
      dir.dispose();
    });

    test('keeps meets that drop off LiftingCast and flags new ones', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      var listing = [m('a', DateTime(2026, 11, 1)), m('b', DateTime(2026, 11, 10))];
      final dir = MeetDirectory(fetch: () async => listing, prefs: prefs, clock: () => now);
      await dir.refresh();
      listing = [m('b', DateTime(2026, 11, 10)), m('c', DateTime(2026, 11, 16))];
      await dir.refresh();
      expect(dir.count, 3);
      MeetListing at(MeetDirectory d, String id) => d.list().firstWhere((x) => x.id == id);
      expect(dir.isSavedOnly(at(dir, 'a')), isTrue);
      expect(dir.isNew(at(dir, 'c')), isTrue);
      expect(dir.isNew(at(dir, 'b')), isFalse);
      dir.dispose();

      // A new session starts from the saved archive, even offline.
      final offline = MeetDirectory(fetch: () async => throw Exception('offline'), prefs: prefs, clock: () => now);
      await offline.start();
      expect(offline.loaded, isTrue);
      expect(offline.error, isNotNull);
      expect(offline.list(bucket: MeetBucket.past).map((x) => x.id), ['c', 'b', 'a']);
      expect(offline.isNew(at(offline, 'c')), isTrue);
      offline.dispose();
    });
  });
}
