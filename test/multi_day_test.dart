import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:liftwatch/data/liftingcast_client.dart';
import 'package:liftwatch/data/liftingcast_mapper.dart';
import 'package:liftwatch/data/meet_directory.dart';
import 'package:liftwatch/data/meet_schedule.dart';
import 'package:liftwatch/data/roster_scout.dart';
import 'package:liftwatch/models/meet_models.dart';
import 'package:liftwatch/state/meet_controller.dart';
import 'package:liftwatch/state/meet_feed.dart';
import 'package:liftwatch/state/multi_day_feed.dart';
import 'package:shared_preferences/shared_preferences.dart';

// The schedule part of the 2026 Powerlifting America Atlanta Open entry page.
const atlanta = '''
Powerlifting America Atlanta Open

Saturday November 21st, 2026

Venue: Kennesaw Parks and Recreation

Awards: A "best lifter" award will be given for male and female open full power divisions based on IPFGL points.

SCHEDULE
Saturday November 21st

Session 1
Equipment Check - 8:30am
Weigh-ins - 9:00-10:30am
Lifting Begins - 11:00am

Primetime
Equipment Check - 1:30pm
Weigh-ins - 2:00-3:30pm
Lifting Begins - 4:00pm

Sunday November 22nd

Session 3
Equipment Check - 6:30am
Weigh-ins - 7:00-8:30am
Lifting begins - 9:00am

Session 4
Equipment Check - 11:30am
Weigh-ins 12:00-1:30pm
Lifting Begins - 2:00pm

FEES: Early Meet registration is \$175. Registration closes November 1st.
''';

class _Feed implements MeetFeed {
  _Feed(this.state);
  final MeetState state;
  final _c = StreamController<MeetState>.broadcast();
  MeetState? _cur;
  @override
  Stream<MeetState> get states => _c.stream;
  @override
  MeetState? get current => _cur;
  @override
  String get status => 'Live';
  @override
  bool get isLive => true;
  @override
  List<String> get suggestedWatch => const [];
  @override
  String? get suggestedQtMeet => null;
  @override
  Future<void> start() async {
    _cur = state;
    _c.add(state);
  }

  @override
  void dispose() => _c.close();
}

Lifter _l(String id, String platform, int session, {String flight = 'A', int day = 1, double? opener = 200}) => Lifter(
      id: id,
      name: 'Lifter $id',
      gender: 'M',
      platformId: platform,
      session: session,
      flight: flight,
      day: day,
      lot: id.codeUnitAt(0),
      attempts: {
        Lift.squat: [Attempt(lift: Lift.squat, number: 1, weight: opener)],
      },
    );

void main() {
  group('schedules', () {
    test('reads days and session start times from an entry page', () {
      final s = MeetSchedule.parse(atlanta, DateTime(2026, 11, 21));
      expect(s.days, [DateTime(2026, 11, 21), DateTime(2026, 11, 22)]);
      expect(s.endDate, DateTime(2026, 11, 22));
      expect(s.sessions.keys, [1, 2, 3, 4]);
      expect(s.sessions[2]!.label, 'Primetime');
      expect([for (final x in s.sessions.values) '${x.day} ${x.start}'], [
        '1 2026-11-21 11:00:00.000',
        '1 2026-11-21 16:00:00.000',
        '2 2026-11-22 09:00:00.000',
        '2 2026-11-22 14:00:00.000',
      ]);
      // A one-day meet stays one day; deadlines are not days.
      final one = MeetSchedule.parse('Saturday March 7th\nSession 1\nLifting begins 9am\nEntries close February 20th', DateTime(2026, 3, 7));
      expect(one.multiDay, isFalse);
      expect(one.sessions[1]!.start, DateTime(2026, 3, 7, 9));
    });

    test('a LiftingCast meet with that schedule knows its days and sessions', () {
      final meet = LiftingCastMapper.map('matl', {
        'matl': {'_id': 'matl', 'name': 'Atlanta Open 2026', 'date': '11/21/2026', 'dateFormat': 'MM/DD/YYYY', 'units': 'KG'},
        'eatl': {'_id': 'eatl', 'description': atlanta, 'contactEmail': 'ignored@example.com'},
        'l1': {'_id': 'l1', 'name': 'Sat Lifter', 'gender': 'MALE', 'session': 2, 'flight': 'B', 'platformId': 'p1'},
        'l2': {'_id': 'l2', 'name': 'Sun Lifter', 'gender': 'MALE', 'session': 4, 'flight': 'A', 'platformId': 'p1'},
        'p1': {'_id': 'p1', 'name': '1'},
      });
      expect(meet.multiDay, isTrue);
      expect(meet.days.map((d) => d.date), [DateTime(2026, 11, 21), DateTime(2026, 11, 22)]);
      expect(meet.lifter('l1')!.day, 1);
      expect(meet.lifter('l2')!.day, 2);
      expect(meet.sessionLabel(meet.lifter('l1')!), 'Day 1 · Primetime');
      expect(meet.sessionLabel(meet.lifter('l2')!), 'Day 2 · Session 4');
      expect(meet.sessionInfo(2, 4)!.start, DateTime(2026, 11, 22, 14));
    });
  });

  group('meet list', () {
    test('recognizes day numbers in meet names', () {
      expect(MeetDirectory.dayOf('2026 IDFPA World Championships - Day 2'), ('2026 IDFPA World Championships', 2));
      expect(MeetDirectory.dayOf('2026 USA Powerlifting Washington State Championship Day 1 (WA-2026-07)'),
          ('2026 USA Powerlifting Washington State Championship (WA-2026-07)', 1));
      expect(MeetDirectory.dayOf('Scitec Only Dots 2 - DAY 1'), ('Scitec Only Dots 2', 1));
      expect(MeetDirectory.dayOf('2026 USAPL MD Naval Academy Veterans Day Classic'), isNull);
    });

    test('a meet named like the event joins its "Day 2" as day 1', () async {
      SharedPreferences.setMockInitialValues({});
      final dir = MeetDirectory(
        fetch: () async => [
          LcMeetSummary(id: 'mtx', name: '2026 Texas Collegiate State Championships', date: DateTime(2026, 11, 22)),
          LcMeetSummary(id: 'mtx2', name: 'Texas Collegiate State Championships -  Day 2', date: DateTime(2026, 11, 22)),
          LcMeetSummary(id: 'mpre', name: '2026 USAPL Texas Collegiate State Championships - ROSTER PREVIEW', date: DateTime(2026, 11, 21)),
        ],
        prefs: await SharedPreferences.getInstance(),
        clock: () => DateTime(2026, 11, 22, 9),
      );
      await dir.refresh();
      final tx = dir.list().firstWhere((m) => m.days.isNotEmpty);
      expect(tx.name, '2026 Texas Collegiate State Championships');
      expect(tx.days.map((d) => d.id), ['mtx', 'mtx2']);
      expect(dir.list().where((m) => m.id == 'mpre'), hasLength(1)); // a different meet
      dir.dispose();
    });

    test('groups day meets, and multi-day meets are "today" on every day', () async {
      SharedPreferences.setMockInitialValues({});
      final now = DateTime(2026, 11, 22, 10);
      final probed = <String>[];
      final dir = MeetDirectory(
        fetch: () async => [
          LcMeetSummary(id: 'mipl1', name: 'IPL World Championship Day 1', date: DateTime(2026, 11, 20)),
          LcMeetSummary(id: 'mipl2', name: 'IPL World Championship Day 2', date: DateTime(2026, 11, 21)),
          LcMeetSummary(id: 'mipl3', name: 'IPL World Championship Day 3', date: DateTime(2026, 11, 22)),
          LcMeetSummary(id: 'matl', name: 'Atlanta Open 2026', date: DateTime(2026, 11, 21)),
          LcMeetSummary(id: 'mone', name: 'One Day Classic', date: DateTime(2026, 11, 21)),
          LcMeetSummary(id: 'mold', name: 'Old Day 1', date: DateTime(2026, 10, 1)),
        ],
        prefs: await SharedPreferences.getInstance(),
        clock: () => now,
        probeEndDate: (id, start) async {
          probed.add(id);
          return id == 'matl' ? DateTime(2026, 11, 22) : null;
        },
      );
      await dir.refresh();
      await Future<void>.delayed(const Duration(milliseconds: 20)); // probes
      final today = dir.list(bucket: MeetBucket.today);
      expect(today.map((m) => m.name), unorderedEquals(['IPL World Championship', 'Atlanta Open 2026']));
      final ipl = today.firstWhere((m) => m.name == 'IPL World Championship');
      expect(ipl.days.map((d) => d.id), ['mipl1', 'mipl2', 'mipl3']);
      expect(ipl.dayCount, 3);
      expect(ipl.date, DateTime(2026, 11, 20));
      expect(ipl.endDate, DateTime(2026, 11, 22));
      expect(today.firstWhere((m) => m.name.startsWith('Atlanta')).dayCount, 2);
      expect(dir.list(bucket: MeetBucket.past).map((m) => m.name), ['One Day Classic', 'Old Day 1']);
      // Only recent single meets are looked up, once each.
      expect(probed, unorderedEquals(['matl', 'mone']));
      await dir.refresh();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(probed.length, 2);
      dir.dispose();
    });
  });

  group('following every day as one meet', () {
    test('merges the days, tags each lifter with their day and follows today first', () async {
      MeetState day(String id, List<Lifter> ls) => MeetState(
            id: id,
            name: 'Collegiate Nationals $id',
            source: MeetSource.liftingCast,
            lifters: {for (final l in ls) l.id: l},
            platforms: [PlatformState(id: 'p-$id', name: 'Platform 1')],
            sessions: {SessionInfo.key(1, 1): const SessionInfo(day: 1, number: 1, label: 'Morning')},
          );
      final primaries = <int, bool>{};
      final feed = MultiDayFeed(
        id: 'days:d1',
        name: 'Collegiate Nationals',
        clock: () => DateTime(2026, 4, 10, 12),
        days: [
          DaySource(meetId: 'd1', number: 1, date: DateTime(2026, 4, 9)),
          DaySource(meetId: 'd2', number: 2, date: DateTime(2026, 4, 10)),
          DaySource(meetId: 'd3', number: 3, date: DateTime(2026, 4, 11)),
        ],
        feedFor: (d, {required primary}) {
          primaries[d.number] = primary;
          return _Feed(day(d.meetId, [_l('a${d.number}', 'p-${d.meetId}', 1)]));
        },
      );
      await feed.start();
      expect(primaries, {1: false, 2: true, 3: false}); // today is day 2
      final m = feed.current!;
      expect(m.name, 'Collegiate Nationals');
      expect(m.multiDay, isTrue);
      expect(m.lifters.values.map((l) => '${l.id}:${l.day}'), ['a1:1', 'a2:2', 'a3:3']);
      expect(m.platforms.map((p) => p.name), ['Day 1 · Platform 1', 'Day 2 · Platform 1', 'Day 3 · Platform 1']);
      expect(m.sessionLabel(m.lifter('a3')!), 'Day 3 · Morning');
      feed.dispose();
    });
  });

  group('sessions and flights', () {
    test('a lifter in a later session or on a later day shows the session, not lifters out', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final c = MeetController(prefs, RosterScout(prefs: prefs, lookup: (_) async => const []));
      final tomorrow = DateTime.now().add(const Duration(days: 1));
      final feed = _Feed(MeetState(
        id: 'sess',
        name: 'Session Test',
        source: MeetSource.liftingCast,
        lifters: {
          for (final l in [
            _l('a', 'p1', 1),
            _l('b', 'p1', 1, flight: 'B'),
            _l('c', 'p1', 2),
            _l('d', 'p2', 1, day: 2),
          ])
            l.id: l,
        },
        platforms: const [PlatformState(id: 'p1', name: 'Platform 1'), PlatformState(id: 'p2', name: 'Platform 2')],
        days: [MeetDay(number: 1, date: DateTime.now()), MeetDay(number: 2, date: tomorrow)],
        sessions: {SessionInfo.key(1, 2): SessionInfo(day: 1, number: 2, label: 'Primetime', start: DateTime(2026, 11, 21, 16))},
      ));
      await c.openFeed(feed, 'sess');
      await Future<void>.delayed(const Duration(milliseconds: 5));
      final m = c.meet!;
      expect(c.laterSession(m.lifter('a')!), isNull); // lifting now
      expect(c.laterSession(m.lifter('b')!), isNull); // same session, next flight
      final primetime = c.laterSession(m.lifter('c')!)!;
      expect(primetime.label, 'Day 1 · Primetime');
      expect(primetime.detail, 'Starts Sat 4:00 PM');
      final tomorrowLifter = c.laterSession(m.lifter('d')!)!;
      expect(tomorrowLifter.label, 'Day 2 · Session 1');
      expect(tomorrowLifter.detail, startsWith(const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][tomorrow.weekday - 1]));
      expect(c.sessionAndFlight(m.lifter('b')!), 'Day 1 · Session 1 · Flight B');
      expect(c.hasSessions('p1'), isTrue);
      c.dispose();
    });
  });
}
