import 'package:flutter_test/flutter_test.dart';
import 'package:liftwatch/engine/scoring.dart';
import 'package:liftwatch/models/meet_models.dart';
import 'package:liftwatch/state/replay_feed.dart';

const _p = 'p1';
const _good = {RefPosition.left: RefDecision(good: true), RefPosition.head: RefDecision(good: true), RefPosition.right: RefDecision(good: true)};
const _bad = {
  RefPosition.left: RefDecision(good: false, cards: {CardColor.red}),
  RefPosition.head: RefDecision(good: false, cards: {CardColor.red}),
  RefPosition.right: RefDecision(good: true),
};

Lifter _lifter(String id, String team, int lot, double s1) {
  List<Attempt> lift(Lift l, double w) => [
        Attempt(lift: l, number: 1, weight: w, result: LiftResult.good, decisions: _good),
        Attempt(lift: l, number: 2, weight: w + 10, result: LiftResult.bad, decisions: _bad),
        Attempt(lift: l, number: 3, weight: w + 10, result: LiftResult.good, decisions: _good),
      ];
  return Lifter(
    id: id, name: 'Lifter $id', gender: 'M', team: team, weightClass: '82.5', bodyweight: 80,
    lot: lot, platformId: _p,
    attempts: {Lift.squat: lift(Lift.squat, s1), Lift.bench: lift(Lift.bench, s1 - 80), Lift.deadlift: lift(Lift.deadlift, s1 + 40)},
  );
}

MeetState _full() => MeetState(
      id: 'mx', name: 'Test Collegiate Cup', source: MeetSource.liftingCast,
      lifters: {
        for (final l in [_lifter('a', 'LSU Powerlifting', 1, 200), _lifter('b', 'UL Lafayette', 2, 190), _lifter('c', 'ULM Powerlifting', 3, 210)])
          l.id: l,
      },
      platforms: const [PlatformState(id: _p, name: 'Platform 1')],
    );

void main() {
  test('replay starts from the real openers with nothing lifted', () {
    final r = ReplayFeed('mx')..load(_full());
    final s = r.current!;
    expect(r.totalAttempts, 27);
    expect(r.revealedAttempts, 0);
    final b = s.lifter('b')!;
    expect(b.attempt(Lift.squat, 1)!.weight, 190);
    expect(b.attempt(Lift.squat, 1)!.done, isFalse);
    expect(b.attempt(Lift.squat, 2), isNull); // not declared yet
    expect(b.attempt(Lift.deadlift, 1)!.weight, 230); // openers are known
    r.dispose();
  });

  test('each step reveals the real result, lights and next declaration in lifting order', () {
    final r = ReplayFeed('mx')..load(_full());
    expect(r.step(_p), isTrue);
    var s = r.current!;
    // Lightest opener goes first: b's 190.
    final b1 = s.lifter('b')!.attempt(Lift.squat, 1)!;
    expect(b1.result, LiftResult.good);
    expect(b1.whiteLights, 3);
    expect(s.lifter('b')!.attempt(Lift.squat, 2)!.weight, 200); // real 2nd attempt declared
    while (r.step(_p)) {}
    s = r.current!;
    expect(r.revealedAttempts, 27);
    final a2 = s.lifter('a')!.attempt(Lift.squat, 2)!;
    expect(a2.result, LiftResult.bad);
    expect(a2.cards, [CardColor.red]);
    expect(Scoring.total(s.lifter('c')!), _full().lifter('c')!.let(Scoring.total));
    r.dispose();
  });

  test('a result with no weight (a pass) does not stall the replay', () {
    final full = _full();
    final a = full.lifter('a')!;
    // The scorer marked a's opener "bad" without a weight; 2nd and 3rd were lifted.
    final passed = a.copyWith(attempts: {
      ...a.attempts,
      Lift.squat: const [
        Attempt(lift: Lift.squat, number: 1, result: LiftResult.bad),
        Attempt(lift: Lift.squat, number: 2, weight: 210, result: LiftResult.good, decisions: _good),
        Attempt(lift: Lift.squat, number: 3, weight: 220, result: LiftResult.good, decisions: _good),
      ],
    });
    final meet = MeetState(
      id: full.id, name: full.name, source: full.source, platforms: full.platforms,
      lifters: {...full.lifters, 'a': passed},
    );
    final r = ReplayFeed('mx')..load(meet);
    expect(r.totalAttempts, 26); // the pass is not a lift
    expect(r.current!.lifter('a')!.attempt(Lift.squat, 2)!.weight, 210);
    while (r.step(_p)) {}
    expect(r.revealedAttempts, 26);
    expect(Scoring.best(r.current!.lifter('a')!, Lift.squat), 220);
    r.dispose();
  });

  test('startAt shows earlier lifts as done and suggests a UL Lafayette lifter', () {
    final r = ReplayFeed('mx', startAt: Lift.deadlift)..load(_full());
    final s = r.current!;
    expect(s.lifter('a')!.attempt(Lift.bench, 3)!.done, isTrue);
    expect(s.lifter('a')!.attempt(Lift.deadlift, 1)!.done, isFalse);
    expect(r.suggestedWatch.first, 'b');
    expect(r.suggestedWatch, hasLength(3));
    expect(r.suggestedQtMeet, 'USAPL Collegiate Nationals');
    r.dispose();
  });
}

extension<T> on T {
  R let<R>(R Function(T) f) => f(this);
}
