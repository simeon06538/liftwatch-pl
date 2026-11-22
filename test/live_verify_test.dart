import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:liftwatch/data/liftingcast_client.dart';
import 'package:liftwatch/data/liftingcast_mapper.dart';
import 'package:liftwatch/data/opl_cross_check.dart';
import 'package:liftwatch/data/opl_meets.dart';
import 'package:liftwatch/data/roster_scout.dart';
import 'package:liftwatch/engine/scoring_checks.dart';
import 'package:liftwatch/models/meet_models.dart';
import 'package:liftwatch/state/meet_controller.dart';
import 'package:liftwatch/state/meet_feed.dart';
import 'package:liftwatch/ui/app.dart';
import 'package:liftwatch/ui/live_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'history_roster_test.dart' show meetHtml;

/// A feed the test drives by hand.
class ScriptedFeed implements MeetFeed {
  final _states = StreamController<MeetState>.broadcast();
  MeetState? _current;
  void emit(MeetState s) {
    _current = s;
    _states.add(s);
  }

  @override
  Stream<MeetState> get states => _states.stream;
  @override
  MeetState? get current => _current;
  @override
  String get status => 'Live';
  @override
  bool get isLive => true;
  @override
  List<String> get suggestedWatch => const [];
  @override
  String? get suggestedQtMeet => null;
  @override
  Future<void> start() async {}
  @override
  void dispose() => _states.close();
}

const _p = 'p1';
const _white = RefDecision(good: true);
const _red = RefDecision(good: false, cards: {CardColor.red});
const _threeWhite = {RefPosition.left: _white, RefPosition.head: _white, RefPosition.right: _white};

Lifter _lifter(String id, String name, int lot, List<Attempt> squats, {double bw = 82, String cls = '83'}) => Lifter(
      id: id,
      name: name,
      gender: 'M',
      weightClass: cls,
      bodyweight: bw,
      lot: lot,
      platformId: _p,
      attempts: {Lift.squat: squats},
    );

MeetState _state(List<Lifter> ls, {AttemptRef? current, Map<RefPosition, RefDecision> refs = const {}}) => MeetState(
      id: 'live',
      name: 'Live Test',
      source: MeetSource.liftingCast,
      lifters: {for (final l in ls) l.id: l},
      platforms: [PlatformState(id: _p, name: 'Platform 1', current: current, liveRefs: refs)],
    );

const _a1 = Attempt(lift: Lift.squat, number: 1, weight: 200);
const _b1 = Attempt(lift: Lift.squat, number: 1, weight: 210);

Future<(MeetController, ScriptedFeed)> _open() async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final c = MeetController(prefs, RosterScout(prefs: prefs, lookup: (_) async => const []));
  final feed = ScriptedFeed();
  await c.openFeed(feed, 'live');
  return (c, feed);
}

Future<void> _flush() => Future<void>.delayed(const Duration(milliseconds: 5));

void main() {
  group('holding a result on the platform card', () {
    tearDown(() => MeetController.resultHold = const Duration(seconds: 3));

    test('keeps the decided attempt for the hold, then moves on', () async {
      MeetController.resultHold = const Duration(milliseconds: 150);
      final (c, feed) = await _open();
      const ref = AttemptRef('a', Lift.squat, 1);
      feed.emit(_state([_lifter('a', 'Al A', 1, [_a1]), _lifter('b', 'Bo B', 2, [_b1])], current: ref));
      await _flush();
      expect(c.order.current?.ref, ref);
      expect(c.heldResult(_p), isNull);

      // The result is saved and the table moves on in one update.
      feed.emit(_state([
        _lifter('a', 'Al A', 1, [_a1.copyWith(result: LiftResult.good, decisions: _threeWhite)]),
        _lifter('b', 'Bo B', 2, [_b1]),
      ], current: const AttemptRef('b', Lift.squat, 1)));
      await _flush();
      expect(c.order.current?.lifter.id, 'b');
      final held = c.heldResult(_p);
      expect(held?.ref, ref);
      expect(held?.lights, _threeWhite);

      await Future<void>.delayed(const Duration(milliseconds: 220));
      expect(c.heldResult(_p), isNull);
      c.dispose();
    });

    test('ends early when the next attempt gets its first light, and keeps lights seen live', () async {
      final (c, feed) = await _open();
      const a = AttemptRef('a', Lift.squat, 1);
      const b = AttemptRef('b', Lift.squat, 1);
      final lights = {RefPosition.left: _white, RefPosition.head: _red, RefPosition.right: _red};
      // Lights come in live; the saved attempt has no decisions (older documents).
      feed.emit(_state([_lifter('a', 'Al A', 1, [_a1]), _lifter('b', 'Bo B', 2, [_b1])], current: a, refs: lights));
      await _flush();
      feed.emit(_state([
        _lifter('a', 'Al A', 1, [_a1.copyWith(result: LiftResult.bad)]),
        _lifter('b', 'Bo B', 2, [_b1]),
      ], current: b, refs: lights)); // referee docs still show the last decision
      await _flush();
      expect(c.heldResult(_p)?.lights, lights);

      // Referees reset, then the first light for the next attempt.
      feed.emit(_state([
        _lifter('a', 'Al A', 1, [_a1.copyWith(result: LiftResult.bad)]),
        _lifter('b', 'Bo B', 2, [_b1]),
      ], current: b, refs: const {RefPosition.head: RefDecision()}));
      await _flush();
      expect(c.heldResult(_p), isNotNull);
      feed.emit(_state([
        _lifter('a', 'Al A', 1, [_a1.copyWith(result: LiftResult.bad)]),
        _lifter('b', 'Bo B', 2, [_b1]),
      ], current: b, refs: const {RefPosition.head: _white}));
      await _flush();
      expect(c.heldResult(_p), isNull);
      c.dispose();
    });

    testWidgets('the Live tab shows the held result, flashing, and who is next', (tester) async {
      tester.view.physicalSize = const Size(375 * 3, 812 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      MeetController.resultHold = const Duration(milliseconds: 800);
      late MeetController c;
      late ScriptedFeed feed;
      await tester.runAsync(() async {
        (c, feed) = await _open();
        feed.emit(_state([_lifter('a', 'Al A', 1, [_a1]), _lifter('b', 'Bo B', 2, [_b1])],
            current: const AttemptRef('a', Lift.squat, 1)));
        await _flush();
      });
      await tester.pumpWidget(MaterialApp(home: MeetScope(controller: c, child: const Scaffold(body: LiveScreen()))));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Al A'), findsWidgets);
      await tester.runAsync(() async {
        feed.emit(_state([
          _lifter('a', 'Al A', 1, [
            _a1.copyWith(result: LiftResult.bad, decisions: {RefPosition.left: _red, RefPosition.head: _red, RefPosition.right: _white}),
          ]),
          _lifter('b', 'Bo B', 2, [_b1]),
        ], current: const AttemptRef('b', Lift.squat, 1)));
        await _flush();
      });
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
      expect(find.text('RESULT'), findsOneWidget);
      expect(find.text('NO LIFT'), findsOneWidget);
      expect(find.textContaining('Red card'), findsWidgets);
      expect(find.textContaining('Next: Bo B · Squat 1 · 210 kg'), findsOneWidget);
      expect(find.text('UP NEXT'), findsOneWidget);
      // After the hold the card shows the next lifter.
      await tester.runAsync(() => Future<void>.delayed(MeetController.resultHold + const Duration(milliseconds: 100)));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('RESULT'), findsNothing);
      expect(find.text('ON DECK'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 50));
      c.dispose();
    });
  });

  group('scoring checks', () {
    test('flags results that disagree with the lights, attempts that go down and other slips', () {
      final l = Lifter(
        id: 'x',
        name: 'X',
        gender: 'M',
        weightClass: '83',
        bodyweight: 83.4,
        platformId: _p,
        attempts: {
          Lift.squat: [
            const Attempt(lift: Lift.squat, number: 1, weight: 200, result: LiftResult.bad, decisions: _threeWhite),
            const Attempt(lift: Lift.squat, number: 2, weight: 195, result: LiftResult.good, decisions: _threeWhite),
            const Attempt(lift: Lift.squat, number: 3, weight: 202.3),
          ],
          Lift.bench: [
            const Attempt(lift: Lift.bench, number: 1, weight: 130, result: LiftResult.bad, decisions: _threeWhite, juryOverride: true),
            Attempt(lift: Lift.bench, number: 2, weight: 135, result: LiftResult.good, decisions: {
              RefPosition.left: const RefDecision(good: true, cards: {CardColor.blue}),
              RefPosition.head: _white,
              RefPosition.right: _white,
            }),
          ],
        },
      );
      final meet = _state([l]);
      final issues = ScoringChecks.run(meet).map((i) => i.text).toList();
      expect(issues, [
        'Squat 1 saved as NO LIFT but the lights were 3 white, 0 red',
        'Squat 2 (195) is lower than attempt 1 (200): attempts can only go up',
        'Squat 3: 202.3 kg is not a loadable weight',
        'Bench 2: left referee gave a white light with a card',
        'Bodyweight 83.4 is over the 83 class',
      ]);
      expect(ScoringChecks.forAttempt(meet, const AttemptRef('x', Lift.squat, 2)).length, 1);
    });
  });

  group('checking against other sources', () {
    test('compares finished results with OpenPowerlifting', () {
      final page = OplMeetsClient.parseMeetPage(meetHtml, 'usapl/TX-2026-40');
      final meet = page.toMeetState();
      // A clean copy matches everyone who lifted.
      final same = OplCrossCheck.compare(meet, page);
      expect(same.compared, 3);
      expect(same.matching, 3);
      expect(same.allMatch, isTrue);

      // Change one deadlift here: it and the total differ.
      final jane = meet.lifters.values.firstWhere((l) => l.name == 'Jane Doe');
      final edited = meet.copyWith(lifters: {
        ...meet.lifters,
        jane.id: jane.copyWith(attempts: {
          ...jane.attempts,
          Lift.deadlift: [
            for (final a in jane.attempts[Lift.deadlift]!) a.number == 3 ? a.copyWith(result: LiftResult.bad) : a,
          ],
        }),
        'extra': const Lifter(id: 'extra', name: 'Not Listed', gender: 'M', attempts: {
          Lift.bench: [Attempt(lift: Lift.bench, number: 1, weight: 100, result: LiftResult.good)],
        }),
      });
      final diff = OplCrossCheck.compare(edited, page);
      expect(diff.matching, 2);
      expect(diff.differences.map((d) => '${d.lifter} ${d.what} ${d.ours} ${d.theirs}'),
          ['Jane Doe Deadlift 160.0 167.5', 'Jane Doe Total 362.5 370.0']);
      expect(diff.onlyHere, ['Not Listed']);

      // The same lifts under another name count as the same lifter.
      final john = meet.lifters.values.firstWhere((l) => l.name == 'John Smith');
      final renamedMeet = meet.copyWith(lifters: {
        ...meet.lifters,
        john.id: Lifter(id: john.id, name: 'John Smyth', gender: 'M', attempts: john.attempts, platformId: john.platformId),
      });
      final renamed = OplCrossCheck.compare(renamedMeet, page);
      expect(renamed.renamed, [('John Smyth', 'John Smith')]);
      expect(renamed.allMatch, isTrue);
      expect(renamed.matching, 3);
    });

    test('the weigh-in decides the class, not the class declared at entry', () {
      Map<String, Map<String, dynamic>> docs(double? bw) => {
            'mcls': {'_id': 'mcls', 'name': 'Class Test', 'units': 'KG'},
            'dmen': {
              '_id': 'dmen',
              'name': "Men's Raw Open",
              'weightClasses': {
                'w-5': {'name': '82.5', 'maxWeight': 82.5},
                'w-6': {'name': '90', 'maxWeight': 90},
                'w-7': {'name': '100', 'maxWeight': 100},
              },
            },
            'lkh': {
              '_id': 'lkh',
              'name': 'Kevin Hentz',
              'gender': 'MALE',
              'bodyWeight': ?bw,
              'divisions': [
                {'divisionId': 'dmen', 'rawOrEquipped': 'RAW', 'declaredAwardsWeightClassId': 'w-5'},
              ],
            },
          };
      // OpenPowerlifting lists him in the 90s at 86.1 (USAPL MD Death by Iron 2026).
      expect(LiftingCastMapper.map('mcls', docs(86.1)).lifter('lkh')!.weightClass, '90');
      expect(LiftingCastMapper.map('mcls', docs(null)).lifter('lkh')!.weightClass, '82.5');
    });

    test('LiftingCast is asked every second, so a stalled live connection costs at most a second', () async {
      final docs = <Map<String, Object?>>[
        {'_id': 'mq', '_rev': '1-a', 'name': 'Quick Test', 'units': 'KG'},
        {'_id': 'lq', '_rev': '1-a', 'name': 'Quinn Q', 'gender': 'MALE', 'platformId': 'pq'},
        {'_id': 'pq', '_rev': '1-a', 'name': '1'},
        {'_id': 'a1s-lq', '_rev': '1-a', 'lifterId': 'lq', 'liftName': 'squat', 'attemptNumber': '1', 'weight': 180},
      ];
      final quickSince = <String>[];
      var served = false;
      final client = LiftingCastClient(
        couchUrl: 'https://couch.test',
        client: MockClient((r) async {
          if (!r.url.path.endsWith('/_changes')) {
            return http.Response(jsonEncode({'update_seq': '7', 'rows': [for (final d in docs) {'id': d['_id'], 'doc': d}]}), 200);
          }
          if (r.url.queryParameters['feed'] == 'longpoll') {
            // A long poll that never answers (a stalled connection).
            await Future<void>.delayed(const Duration(seconds: 2));
            return http.Response(jsonEncode({'results': [], 'last_seq': '7'}), 200);
          }
          quickSince.add(r.url.queryParameters['since']!);
          final results = served
              ? []
              : [
                  {
                    'id': 'a1s-lq',
                    'doc': {'_id': 'a1s-lq', '_rev': '2-b', 'lifterId': 'lq', 'liftName': 'squat', 'attemptNumber': '1', 'weight': 180, 'result': 'good'},
                  },
                ];
          served = true;
          return http.Response(jsonEncode({'results': results, 'last_seq': '8'}), 200);
        }),
      );
      final feed = LiftingCastFeed('mq', client: client, checkEvery: const Duration(hours: 1), quickEvery: const Duration(milliseconds: 40));
      await feed.start();
      expect(feed.current!.lifter('lq')!.attempt(Lift.squat, 1)!.done, isFalse);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(feed.current!.lifter('lq')!.attempt(Lift.squat, 1)!.isGood, isTrue);
      expect(quickSince.first, '7'); // from the seq of the initial load
      expect(quickSince.skip(1).every((s) => s == '8'), isTrue); // then only what is newer
      expect(feed.lastCheck!.isAfter(feed.lastFullCheck!), isTrue);
      expect(feed.corrections, 0); // caught by the quick check, not a missed update
      feed.dispose();
    });

    test('federation names map to OpenPowerlifting codes', () {
      expect(MeetController.oplFed('USAPL'), 'usapl');
      expect(MeetController.oplFed('Powerlifting America'), 'amp');
      expect(MeetController.oplFed('IPF'), 'ipf');
      expect(MeetController.oplFed('WRPF-UK'), 'wrpf-uk');
    });

    test('the live feed re-checks the whole meet and applies what it missed', () async {
      Map<String, Object?> attempt(int rev, String? result) => {
            '_id': 'a1s-lx',
            '_rev': '$rev-abc',
            'lifterId': 'lx',
            'liftName': 'squat',
            'attemptNumber': '1',
            'weight': 200,
            'result': ?result,
          };
      var snapshotAttempt = attempt(1, null);
      Map<String, Object?> all() => {
            'update_seq': '5',
            'rows': [
              for (final d in [
                {'_id': 'mlive', '_rev': '1-a', 'name': 'Feed Test', 'units': 'KG'},
                {'_id': 'lx', '_rev': '1-a', 'name': 'Lou X', 'gender': 'MALE', 'platformId': 'pp'},
                {'_id': 'pp', '_rev': '1-a', 'name': '1'},
                snapshotAttempt,
              ])
                {'id': d['_id'], 'doc': d},
            ],
          };
      final client = LiftingCastClient(
        couchUrl: 'https://couch.test',
        client: MockClient((r) async {
          if (r.url.path.endsWith('/_changes')) {
            // The long poll never reports the result: it was "missed".
            await Future<void>.delayed(const Duration(milliseconds: 20));
            return http.Response(jsonEncode({'results': [], 'last_seq': '5'}), 200);
          }
          return http.Response(jsonEncode(all()), 200);
        }),
      );
      final feed = LiftingCastFeed('mlive', client: client, checkEvery: const Duration(hours: 1), quickEvery: const Duration(hours: 1));
      final states = <MeetState>[];
      feed.states.listen(states.add);
      await feed.start();
      expect(feed.current!.lifter('lx')!.attempt(Lift.squat, 1)!.done, isFalse);
      expect(feed.corrections, 0);

      snapshotAttempt = attempt(2, 'good');
      await feed.checkNow();
      expect(feed.lastCorrections, 1);
      expect(feed.corrections, 1);
      expect(feed.current!.lifter('lx')!.attempt(Lift.squat, 1)!.isGood, isTrue);

      // Nothing new: nothing to fix.
      await feed.checkNow();
      expect(feed.lastCorrections, 0);
      expect(feed.corrections, 1);
      feed.dispose();
    });
  });
}
