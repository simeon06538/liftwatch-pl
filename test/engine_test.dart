import 'package:flutter_test/flutter_test.dart';
import 'package:liftwatch/engine/lifting_order.dart';
import 'package:liftwatch/engine/scoring.dart';
import 'package:liftwatch/models/meet_models.dart';

const _p = 'p1';

Attempt _a(Lift lift, int n, double? w, [LiftResult r = LiftResult.pending]) =>
    Attempt(lift: lift, number: n, weight: w, result: r);

Lifter _l(
  String id, {
  int lot = 1,
  String flight = 'A',
  int session = 1,
  double bw = 80,
  String cls = '82.5',
  Map<Lift, List<Attempt>> attempts = const {},
}) =>
    Lifter(
      id: id,
      name: 'Lifter $id',
      gender: 'M',
      weightClass: cls,
      bodyweight: bw,
      lot: lot,
      flight: flight,
      session: session,
      platformId: _p,
      attempts: attempts,
    );

MeetState _meet(List<Lifter> lifters, {AttemptRef? current}) => MeetState(
      id: 'm',
      name: 'Test meet',
      source: MeetSource.demo,
      lifters: {for (final l in lifters) l.id: l},
      platforms: [PlatformState(id: _p, name: 'Platform 1', current: current)],
    );

const good = LiftResult.good;
const bad = LiftResult.bad;

void main() {
  group('LiftingOrder', () {
    test('orders a round by weight, then lot number', () {
      final meet = _meet([
        _l('a', lot: 5, attempts: {Lift.squat: [_a(Lift.squat, 1, 100)]}),
        _l('b', lot: 2, attempts: {Lift.squat: [_a(Lift.squat, 1, 100)]}),
        _l('c', lot: 9, attempts: {Lift.squat: [_a(Lift.squat, 1, 90)]}),
        _l('d', lot: 1, attempts: {Lift.squat: [_a(Lift.squat, 1, 110)]}),
      ]);
      final order = LiftingOrder.build(meet, _p);
      expect(order.queue.take(4).map((e) => e.lifter.id), ['c', 'b', 'a', 'd']);
      expect(order.liftersOut('c'), 0);
      expect(order.liftersOut('b'), 1);
      expect(order.liftersOut('a'), 2);
      expect(order.liftersOut('d'), 3);
      expect(LiftingOrder.outLabel(1), 'ON DECK');
      expect(LiftingOrder.outLabel(2), 'IN THE HOLE');
    });

    test('a lifter waits for the whole round before their next attempt', () {
      final meet = _meet([
        _l('a', lot: 1, attempts: {
          Lift.squat: [_a(Lift.squat, 1, 100, good), _a(Lift.squat, 2, 105)],
        }),
        _l('b', lot: 2, attempts: {Lift.squat: [_a(Lift.squat, 1, 120)]}),
      ]);
      final order = LiftingOrder.build(meet, _p);
      // b's opener comes before a's second attempt even though it is heavier.
      expect(order.current!.lifter.id, 'b');
      expect(order.current!.round, 1);
      expect(order.liftersOut('a'), 1);
      expect(order.nextFor('a')!.round, 2);
    });

    test('flight B lifts after flight A finishes all three rounds', () {
      final meet = _meet([
        _l('a1', flight: 'A', attempts: {Lift.squat: [_a(Lift.squat, 1, 200)]}),
        _l('a2', flight: 'A', lot: 2, attempts: {Lift.squat: [_a(Lift.squat, 1, 210)]}),
        _l('b1', flight: 'B', attempts: {Lift.squat: [_a(Lift.squat, 1, 100)]}),
      ]);
      final order = LiftingOrder.build(meet, _p);
      // 2 lifters × 3 squat rounds in flight A come first.
      expect(order.liftersOut('b1'), 6);
      expect(order.isEstimate('b1'), isTrue); // A's rounds 2-3 are not declared
    });

    test('undeclared attempts are estimated from the last attempt', () {
      final meet = _meet([
        _l('a', attempts: {
          Lift.squat: [
            _a(Lift.squat, 1, 200, good),
            _a(Lift.squat, 2, 210, bad),
          ],
        }),
      ]);
      final order = LiftingOrder.build(meet, _p);
      final next = order.nextFor('a')!;
      expect(next.round, 3);
      expect(next.estimated, isTrue);
      expect(next.weight, 210); // a miss is usually repeated
    });

    test('the attempt on the platform goes first and passed blocks drop', () {
      final meet = _meet(
        [
          _l('a', lot: 1, attempts: {Lift.squat: [_a(Lift.squat, 1, 100)]}),
          _l('b', lot: 2, attempts: {
            Lift.squat: [_a(Lift.squat, 1, 150, good), _a(Lift.squat, 2, 160)],
          }),
        ],
        current: const AttemptRef('b', Lift.squat, 2),
      );
      final order = LiftingOrder.build(meet, _p);
      expect(order.current!.ref, const AttemptRef('b', Lift.squat, 2));
      // a's round-1 attempt was passed when the platform moved on.
      expect(order.queue.any((e) => e.lifter.id == 'a' && e.lift == Lift.squat && e.round == 1), isFalse);
      // Their later lifts are still queued.
      expect(order.queue.any((e) => e.lifter.id == 'a' && e.lift == Lift.bench), isTrue);
    });
  });

  test('passed attempts and no-shows leave the queue', () {
    final done3 = [for (var n = 1; n <= 3; n++) _a(Lift.squat, n, 100.0 + n, good)];
    final meet = _meet([
      _l('a', lot: 1, attempts: {Lift.squat: done3}),
      _l('noshow', lot: 2), // never declared anything
      _l('passed', lot: 3, attempts: {Lift.squat: [_a(Lift.squat, 1, 90)]}),
    ]);
    final order = LiftingOrder.build(meet, _p);
    expect(order.liftersOut('noshow'), isNull);
    // 'passed' never took squat 1 and the platform is past it; round 3 is
    // the current block, so they can still take that one.
    expect(order.queue.any((e) => e.lifter.id == 'passed' && e.lift == Lift.squat && e.round == 1), isFalse);
    expect(order.nextFor('passed')!.round, 3);
    expect(order.nextFor('a')!.lift, Lift.bench);
  });

  group('Scoring', () {
    final full = _l('me', bw: 81, attempts: {
      Lift.squat: [_a(Lift.squat, 1, 200, good), _a(Lift.squat, 2, 210, good), _a(Lift.squat, 3, 220, bad)],
      Lift.bench: [_a(Lift.bench, 1, 130, good), _a(Lift.bench, 2, 135, bad), _a(Lift.bench, 3, 135, good)],
      Lift.deadlift: [_a(Lift.deadlift, 1, 250, good), _a(Lift.deadlift, 2, 262.5)],
    });

    test('best lifts, total and projected total', () {
      expect(Scoring.best(full, Lift.squat), 210);
      expect(Scoring.best(full, Lift.bench), 135);
      expect(Scoring.total(full), 210 + 135 + 250);
      expect(Scoring.projected(full), 210 + 135 + 262.5);
      expect(Scoring.currentLift(full), Lift.deadlift);
    });

    test('three misses on a lift is a bomb-out', () {
      final bombed = _l('x', attempts: {
        Lift.squat: [_a(Lift.squat, 1, 200, bad), _a(Lift.squat, 2, 200, bad), _a(Lift.squat, 3, 200, bad)],
      });
      expect(Scoring.bombed(bombed, Lift.squat), isTrue);
      expect(Scoring.total(bombed), 0);
    });

    test('needed to beat: lighter lifter wins a tie', () {
      final rival = _l('r', bw: 82, attempts: {
        Lift.squat: [_a(Lift.squat, 1, 220, good)],
        Lift.bench: [_a(Lift.bench, 1, 140, good)],
        Lift.deadlift: [_a(Lift.deadlift, 1, 255, good)],
      });
      final meet = _meet([full, rival]);
      final r = Scoring.neededToBeat(meet, full, rival);
      expect(r.rivalTotal, 615);
      expect(r.tieWins, isTrue); // 81 kg vs 82 kg
      expect(r.need.remainingLabel, 'deadlift');
      expect(r.need.remaining, 615 - 210 - 135);
    });

    test('needed to beat: heavier lifter needs one more increment', () {
      final heavy = _l('h', bw: 90, attempts: full.attempts);
      final rival = _l('r', bw: 82, attempts: {
        Lift.squat: [_a(Lift.squat, 1, 220, good)],
        Lift.bench: [_a(Lift.bench, 1, 140, good)],
        Lift.deadlift: [_a(Lift.deadlift, 1, 255, good)],
      });
      final r = Scoring.neededToBeat(_meet([heavy, rival]), heavy, rival);
      expect(r.tieWins, isFalse);
      expect(r.need.remaining, 615 + 2.5 - 210 - 135);
    });

    test('targets round up to a loadable weight', () {
      expect(Scoring.roundUp(601), 602.5);
      expect(Scoring.roundUp(600), 600);
      expect(Scoring.roundUp(601, kg: false), 605);
    });

    test('DOTS matches the published formula', () {
      expect(Scoring.dots(800, 100, 'M'), closeTo(492.41, 0.01));
      expect(Scoring.dots(400, 60, 'F'), closeTo(443.42, 0.01));
    });

    test('team points follow places 12-9-8', () {
      Lifter t(String id, String team, double total) => Lifter(
            id: id,
            name: id,
            gender: 'M',
            team: team,
            weightClass: '82.5',
            bodyweight: 80,
            platformId: _p,
            attempts: {
              Lift.squat: [_a(Lift.squat, 1, total / 3, good)],
              Lift.bench: [_a(Lift.bench, 1, total / 3, good)],
              Lift.deadlift: [_a(Lift.deadlift, 1, total / 3, good)],
            },
          );
      final meet = _meet([t('a', 'LSU Powerlifting', 600), t('b', 'Team Challenge', 630), t('c', 'LSU Powerlifting', 570)]);
      final pts = Map.fromEntries(Scoring.teamPoints(meet));
      expect(pts['Team Challenge'], 12);
      expect(pts['LSU Powerlifting'], 9 + 8);
    });
  });
}
