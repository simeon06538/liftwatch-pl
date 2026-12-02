import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:liftwatch/data/liftingcast_client.dart';
import 'package:liftwatch/data/liftingcast_mapper.dart';
import 'package:liftwatch/data/meet_directory.dart';
import 'package:liftwatch/data/meet_parts.dart';
import 'package:liftwatch/data/meet_schedule.dart';
import 'package:liftwatch/data/roster_scout.dart';
import 'package:liftwatch/models/meet_models.dart';
import 'package:liftwatch/state/meet_controller.dart';
import 'package:liftwatch/state/meet_feed.dart';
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
  // Switching parts gives a haptic tap.
  TestWidgetsFlutterBinding.ensureInitialized();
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

    test('each day of an event is its own meet; the one without a number is day 1', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final dir = MeetDirectory(
        fetch: () async => [
          LcMeetSummary(id: 'mtx', name: '2026 Texas Collegiate State Championships', date: DateTime(2026, 11, 22)),
          LcMeetSummary(id: 'mtx2', name: 'Texas Collegiate State Championships -  Day 2', date: DateTime(2026, 11, 22)),
          LcMeetSummary(id: 'mpre', name: '2026 USAPL Texas Collegiate State Championships - ROSTER PREVIEW', date: DateTime(2026, 11, 21)),
        ],
        prefs: prefs,
        parts: MeetPartsMemory(prefs: prefs),
        clock: () => DateTime(2026, 11, 22, 9),
      );
      await dir.refresh();
      final days = dir.list().where((m) => m.dayNumber != null).toList();
      expect(days.map((m) => '${m.id}:${m.dayNumber}/${m.dayTotal}'), ['mtx:1/2', 'mtx2:2/2']);
      expect(days.map((m) => m.name).toSet(), {'2026 Texas Collegiate State Championships'});
      expect(days.map((m) => m.lc!.id), ['mtx', 'mtx2']); // each opens its own LiftingCast meet
      expect(dir.list().where((m) => m.id == 'mpre'), hasLength(1)); // a different meet
      dir.dispose();
    });

    test('days are listed one by one, each on its own date', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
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
        prefs: prefs,
        parts: MeetPartsMemory(prefs: prefs),
        clock: () => now,
        probeEndDate: (id, start) async {
          probed.add(id);
          return id == 'matl' ? DateTime(2026, 11, 22) : null;
        },
      );
      await dir.refresh();
      await Future<void>.delayed(const Duration(milliseconds: 20)); // probes
      final today = dir.list(bucket: MeetBucket.today);
      expect(today.map((m) => m.id), unorderedEquals(['mipl3', 'matl#2']));
      // Atlanta is one LiftingCast meet over two days: day 2 opens that day.
      final atl2 = today.firstWhere((m) => m.id == 'matl#2');
      expect(atl2.lc!.id, 'matl');
      expect(atl2.part, const MeetPart(day: 2));
      expect(atl2.date, DateTime(2026, 11, 22));
      expect('${atl2.dayNumber}/${atl2.dayTotal}', '2/2');
      final past = dir.list(bucket: MeetBucket.past).map((m) => m.id).toList();
      expect(past, containsAll(['mipl1', 'mipl2', 'matl#1', 'mone', 'mold']));
      expect(dir.list().firstWhere((m) => m.id == 'matl#1').part, const MeetPart(day: 1));
      // Only recent single meets are looked up, once each.
      expect(probed, unorderedEquals(['matl', 'mone']));
      await dir.refresh();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(probed.length, 2);
      dir.dispose();
    });

    test('a meet seen with raw and equipped lifters is listed as two meets, raw first', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final memory = MeetPartsMemory(prefs: prefs);
      final dir = MeetDirectory(
        fetch: () async => [
          LcMeetSummary(id: 'mone', name: 'One Day Classic', date: DateTime(2026, 11, 21)),
          LcMeetSummary(id: 'matl', name: 'Atlanta Open 2026', date: DateTime(2026, 11, 21)),
        ],
        prefs: prefs,
        parts: memory,
        clock: () => DateTime(2026, 11, 25),
      );
      await dir.refresh();
      expect(dir.list().map((m) => m.id), unorderedEquals(['mone', 'matl']));

      // Learned when the meets were opened.
      memory.remember('mone', const [MeetPart(equipment: 'Raw'), MeetPart(equipment: 'Equipped')]);
      memory.remember('matl', const [
        MeetPart(day: 1, equipment: 'Raw'),
        MeetPart(day: 1, equipment: 'Equipped'),
        MeetPart(day: 2),
      ]);
      final ids = dir.list().map((m) => m.id).toList();
      expect(ids, containsAllInOrder(['mone~Raw', 'mone~Equipped']));
      expect(ids, containsAll(['matl#1~Raw', 'matl#1~Equipped', 'matl#2']));
      expect(ids, isNot(contains('mone')));
      final eq = dir.list().firstWhere((m) => m.id == 'matl#1~Equipped');
      expect(eq.part, const MeetPart(day: 1, equipment: 'Equipped'));
      expect(eq.date, DateTime(2026, 11, 21));
      expect(dir.list().firstWhere((m) => m.id == 'matl#2').date, DateTime(2026, 11, 22));
      expect(dir.list(query: 'equipped').map((m) => m.id), unorderedEquals(['mone~Equipped', 'matl#1~Equipped']));

      // Remembered on the device.
      final again = MeetPartsMemory(prefs: prefs);
      await again.load();
      expect(again.partsOf('mone'), hasLength(2));
      dir.dispose();
    });
  });

  group('separate meets in one source', () {
    late SharedPreferences prefs;
    late MeetController c;
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      c = MeetController(prefs, RosterScout(prefs: prefs, lookup: (_) async => const []))
        ..partsMemory = MeetPartsMemory(prefs: prefs);
    });
    tearDown(() => c.dispose());

    Lifter kit(String id, String equipment, double opener, {int day = 1, String flight = 'A'}) => Lifter(
          id: id,
          name: 'Lifter $id',
          gender: 'M',
          equipment: equipment,
          platformId: 'p1',
          flight: flight,
          day: day,
          lot: id.codeUnits.last,
          attempts: {
            Lift.squat: [Attempt(lift: Lift.squat, number: 1, weight: opener)],
          },
        );

    MeetState state(List<Lifter> ls, {List<MeetDay> days = const [], AttemptRef? current}) => MeetState(
          id: 'mix',
          name: 'Mixed Open',
          source: MeetSource.liftingCast,
          lifters: {for (final l in ls) l.id: l},
          platforms: [PlatformState(id: 'p1', name: '1', current: current)],
          days: days,
        );

    test('raw and equipped lifters are two meets; lifters out still counts everyone on the platform', () async {
      await c.openFeed(
        _Feed(state([kit('r1', 'Raw', 200), kit('e1', 'Single-ply', 210), kit('r2', 'Raw', 220), kit('w1', 'Raw w/ Wraps', 230)])),
        'mix',
      );
      await Future<void>.delayed(const Duration(milliseconds: 5));
      expect(c.parts, const [MeetPart(equipment: 'Raw'), MeetPart(equipment: 'Equipped')]);
      expect(c.part, const MeetPart(equipment: 'Raw'));
      expect(c.meet!.lifters.keys, unorderedEquals(['r1', 'r2', 'w1'])); // wraps lift raw
      // r1 lifts, then the equipped e1, then r2: r2 is two out.
      expect(c.liftersOut(c.meet!.lifter('r2')!), 2);
      expect(c.order.queue.map((e) => e.lifter.id).take(3), ['r1', 'e1', 'r2']);
      expect(c.inPart(c.platformMeet!.lifter('e1')!), isFalse);
      expect(c.placeLabel(c.meet!.lifter('r2')!), 'Platform 1 · Session 1 · Flight A');

      c.selectPart(const MeetPart(equipment: 'Equipped'));
      expect(c.meet!.lifters.keys, ['e1']);
      expect(c.liftersOut(c.meet!.lifter('e1')!), 1);
      expect(c.partsMemory.partsOf('mix'), hasLength(2));
      expect(prefs.getString('part.mix'), '|Equipped');
    });

    test('opens on whichever of raw and equipped is on the platform', () async {
      await c.openFeed(
        _Feed(state(
          [kit('r1', 'Raw', 200), kit('e1', 'Multi-ply', 210)],
          current: const AttemptRef('e1', Lift.squat, 1),
        )),
        'mix',
      );
      await Future<void>.delayed(const Duration(milliseconds: 5));
      expect(c.part, const MeetPart(equipment: 'Equipped'));
    });

    test('each day is its own meet, split again where a day has raw and equipped lifters', () async {
      final today = DateTime.now();
      final tomorrow = today.add(const Duration(days: 1));
      await c.openFeed(
        _Feed(state(
          [kit('a', 'Raw', 200), kit('b', 'Equipped', 210), kit('c', 'Raw', 220, day: 2)],
          days: [MeetDay(number: 1, date: today), MeetDay(number: 2, date: tomorrow)],
        )),
        'mix',
      );
      await Future<void>.delayed(const Duration(milliseconds: 5));
      expect(c.parts, const [
        MeetPart(day: 1, equipment: 'Raw'),
        MeetPart(day: 1, equipment: 'Equipped'),
        MeetPart(day: 2),
      ]);
      expect(c.parts.map((p) => p.label), ['Day 1 · Raw', 'Day 1 · Equipped', 'Day 2']);
      expect(c.part.day, 1); // today
      expect(c.meet!.lifters.keys, ['a']);
      expect(c.meet!.multiDay, isFalse);

      c.selectPart(const MeetPart(day: 2));
      expect(c.meet!.lifters.keys, ['c']);
      expect(c.platformMeet!.lifters.keys, ['c']); // day 2's platform has only day 2's lifters
    });

    test('a part picked in the list opens that part', () async {
      await c.openFeed(
        _Feed(state([kit('a', 'Raw', 200), kit('c', 'Raw', 220, day: 2)], days: const [MeetDay(number: 1), MeetDay(number: 2)])),
        'mix',
        part: const MeetPart(day: 2),
      );
      await Future<void>.delayed(const Duration(milliseconds: 5));
      expect(c.part, const MeetPart(day: 2));
      expect(c.meet!.lifters.keys, ['c']);
    });
  });

  group('sessions and flights', () {
    test('a lifter in a later session shows the session, not lifters out; another day is its own meet', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final c = MeetController(prefs, RosterScout(prefs: prefs, lookup: (_) async => const []))
        ..partsMemory = MeetPartsMemory(prefs: prefs);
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
      expect(c.parts, const [MeetPart(day: 1), MeetPart(day: 2)]);
      final m = c.meet!;
      expect(m.lifter('d'), isNull); // day 2 is its own meet
      expect(c.laterSession(m.lifter('a')!), isNull); // lifting now
      expect(c.laterSession(m.lifter('b')!), isNull); // same session, next flight
      final primetime = c.laterSession(m.lifter('c')!)!;
      expect(primetime.label, 'Primetime');
      // intl puts a narrow no-break space before AM/PM.
      expect(primetime.detail.replaceAll(' ', ' '), 'Starts Sat 4:00 PM');
      expect(c.sessionAndFlight(m.lifter('b')!), 'Session 1 · Flight B');
      expect(c.placeLabel(m.lifter('b')!), 'Platform 1 · Session 1 · Flight B');
      expect(c.hasSessions('p1'), isTrue);

      c.selectPart(const MeetPart(day: 2));
      final d = c.meet!.lifter('d')!;
      final later = c.laterSession(d)!;
      expect(later.label, 'Session 1');
      expect(later.detail, startsWith(const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][tomorrow.weekday - 1]));
      c.dispose();
    });
  });
}
