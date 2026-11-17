import 'dart:async';
import 'dart:math' as math;

import '../engine/lifting_order.dart';
import '../models/meet_models.dart';

/// Offline meet simulator.
///
/// Lifters are fictional (team names are real LiftingCast teams). The meet
/// starts at the first deadlift round with squats and benches already done,
/// then runs attempt by attempt: clock, three referee lights with cards,
/// result, next-attempt declaration.
class DemoMeetSimulator {
  DemoMeetSimulator({int seed = 11, this.speed = 1.0})
      : _rng = math.Random(seed) {
    _reset();
  }

  static const meetId = 'demo-collegiate-cup';
  static const platformId = 'p-demo-1';
  static const myLifterId = 'demo-01';
  static const rivalIds = ['demo-02', 'demo-03'];

  final math.Random _rng;
  final _states = StreamController<MeetState>.broadcast();
  Timer? _timer;

  /// 1.0 ≈ 5 s per attempt; 2.0 is twice as fast.
  double speed;

  late List<_SimLifter> _lifters;
  AttemptRef? _current;
  ClockState _clock = ClockState.initial;
  DateTime? _clockStartedAt;
  Map<RefPosition, RefDecision> _liveRefs = {};
  late MeetState _state;

  Stream<MeetState> get states => _states.stream;
  MeetState get state => _state;
  bool get running => _timer != null;

  void start() {
    if (_timer != null) return;
    _schedule(_phaseClock, const Duration(milliseconds: 600));
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  void dispose() {
    stop();
    _states.close();
  }

  // ---------------------------------------------------------------------------
  // Meet setup

  void _reset() {
    _lifters = [
      // Flight A — women, raw, collegiate.
      _SimLifter('demo-01', 'Maya Thibodeaux', 'F', 'LSU Powerlifting', '70', 69.3, 'A', 4, 150, 82.5, 177.5),
      _SimLifter('demo-02', 'Kendall Pryor', 'F', 'Team Challenge', '70', 69.8, 'A', 11, 152.5, 80, 175),
      _SimLifter('demo-03', 'Nia Okafor', 'F', 'Flexx Training Systems', '70', 68.4, 'A', 7, 140, 87.5, 172.5),
      _SimLifter('demo-04', 'Tess Arceneaux', 'F', 'UL Lafayette', '70', 67.9, 'A', 15, 135, 75, 167.5),
      _SimLifter('demo-05', 'Jade Hebert', 'F', 'LSU Powerlifting', '75', 74.2, 'A', 2, 165, 90, 192.5),
      _SimLifter('demo-06', 'Priya Raman', 'F', 'Gator Powerlifting', '75', 73.5, 'A', 9, 160, 95, 187.5),
      _SimLifter('demo-07', 'Dana Whitfield', 'F', 'Team Challenge', '75', 74.8, 'A', 13, 157.5, 85, 195),
      _SimLifter('demo-08', 'Riley Fontenot', 'F', 'Flexx Training Systems', '75', 72.9, 'A', 5, 147.5, 82.5, 182.5),
      // Flight B — men, raw, collegiate.
      _SimLifter('demo-09', 'Elijah Broussard', 'M', 'LSU Powerlifting', '82.5', 81.9, 'B', 3, 245, 160, 282.5),
      _SimLifter('demo-10', 'Marcus Lyle', 'M', 'Team Challenge', '82.5', 82.3, 'B', 10, 240, 167.5, 275),
      _SimLifter('demo-11', 'Owen Castille', 'M', 'Flexx Training Systems', '82.5', 80.7, 'B', 6, 230, 155, 270),
      _SimLifter('demo-12', 'Sam Delacroix', 'M', 'UL Lafayette', '82.5', 81.4, 'B', 14, 225, 150, 265),
      _SimLifter('demo-13', 'Chris Navarro', 'M', 'Ironside', '90', 89.1, 'B', 1, 260, 170, 300),
      _SimLifter('demo-14', 'Leo Guidry', 'M', 'LSU Powerlifting', '90', 88.6, 'B', 8, 255, 175, 295),
      _SimLifter('demo-15', 'Avery Cole', 'M', 'Team Challenge', '90', 89.7, 'B', 12, 250, 165, 305),
      _SimLifter('demo-16', 'Jordan Reyes', 'M', 'Gator Powerlifting', '90', 87.8, 'B', 16, 247.5, 172.5, 290),
    ];

    // Squat and bench are already done for both flights.
    for (final l in _lifters) {
      for (final lift in [Lift.squat, Lift.bench]) {
        for (var round = 1; round <= 3; round++) {
          final w = _choose(l, lift, round);
          final good = _decide(l, lift, w);
          l.attempts[lift]![round - 1] = Attempt(
            lift: lift,
            number: round,
            weight: w,
            result: good ? LiftResult.good : LiftResult.bad,
            decisions: _lights(lift, good),
          );
        }
      }
      // Everyone has declared a deadlift opener.
      l.attempts[Lift.deadlift]![0] = Attempt(
        lift: Lift.deadlift,
        number: 1,
        weight: _choose(l, Lift.deadlift, 1),
      );
    }

    // Keep the story interesting: Maya has to earn it on deadlift.
    _forceResult('demo-01', Lift.squat, 3, good: false);
    _forceResult('demo-02', Lift.bench, 3, good: true);

    _current = null;
    _clock = ClockState.initial;
    _liveRefs = {};
    _emit();
    _current = LiftingOrder.build(_state, platformId).current?.ref;
    _emit();
  }

  void _forceResult(String id, Lift lift, int round, {required bool good}) {
    final l = _lifters.firstWhere((x) => x.id == id);
    final a = l.attempts[lift]![round - 1]!;
    l.attempts[lift]![round - 1] = a.copyWith(
      result: good ? LiftResult.good : LiftResult.bad,
      decisions: _lights(lift, good),
    );
  }

  // ---------------------------------------------------------------------------
  // Attempt phases

  Duration _scaled(int ms) =>
      Duration(milliseconds: (ms / speed.clamp(0.25, 8.0)).round());

  void _schedule(void Function() fn, Duration after) {
    _timer?.cancel();
    _timer = Timer(after, fn);
  }

  void _phaseClock() {
    if (_current == null) {
      _schedule(_restart, _scaled(4000));
      return;
    }
    _clock = ClockState.started;
    _clockStartedAt = DateTime.now().subtract(const Duration(seconds: 22));
    _liveRefs = {};
    _emit();
    _schedule(() => _phaseRef(0), _scaled(2000));
  }

  late bool _pendingGood;
  late bool _jury;

  void _phaseRef(int index) {
    final ref = _current!;
    final lifter = _lifters.firstWhere((l) => l.id == ref.lifterId);
    final weight = lifter.attempts[ref.lift]![ref.number - 1]!.weight!;
    if (index == 0) {
      _clock = ClockState.stopped;
      _pendingGood = _decide(lifter, ref.lift, weight);
      _jury = false;
      final lights = _lights(ref.lift, _pendingGood);
      // A rare jury reversal of a 2–1 no-lift.
      if (!_pendingGood &&
          lights.values.where((d) => d.good == true).length == 1 &&
          _rng.nextDouble() < 0.25) {
        _jury = true;
      }
      _pendingLights = lights;
    }
    final pos = RefPosition.values[index];
    _liveRefs = {..._liveRefs, pos: _pendingLights[pos]!};
    _emit();
    if (index < 2) {
      _schedule(() => _phaseRef(index + 1), _scaled(350));
    } else {
      _schedule(_phaseResult, _scaled(900));
    }
  }

  Map<RefPosition, RefDecision> _pendingLights = {};

  void _phaseResult() {
    final ref = _current!;
    final lifter = _lifters.firstWhere((l) => l.id == ref.lifterId);
    final slot = lifter.attempts[ref.lift]!;
    final good = _pendingGood || _jury;
    slot[ref.number - 1] = slot[ref.number - 1]!.copyWith(
      result: good ? LiftResult.good : LiftResult.bad,
      decisions: _pendingLights,
      juryOverride: _jury,
    );
    // Declare the next attempt.
    if (ref.number < 3) {
      slot[ref.number] = Attempt(
        lift: ref.lift,
        number: ref.number + 1,
        weight: _choose(lifter, ref.lift, ref.number + 1),
      );
    }
    _emit();
    _schedule(_advance, _scaled(1500));
  }

  void _advance() {
    _clock = ClockState.initial;
    _clockStartedAt = null;
    _liveRefs = {};
    _current = null;
    _emit();
    _current = LiftingOrder.build(_state, platformId).current?.ref;
    _emit();
    _schedule(_phaseClock, _scaled(600));
  }

  void _restart() {
    _reset();
    _schedule(_phaseClock, _scaled(800));
  }

  // ---------------------------------------------------------------------------
  // Lifter behaviour

  double _round(double w) => (w / 2.5).round() * 2.5;

  double _choose(_SimLifter l, Lift lift, int round) {
    final max = l.max(lift);
    if (round == 1) return _round(max * 0.90);
    final prev = l.attempts[lift]![round - 2]!;
    final w = prev.weight!;
    if (!prev.isGood) return w; // repeat a missed weight
    final target = round == 2 ? max * 0.955 : max * (0.995 + _rng.nextDouble() * 0.03);
    return math.max(w + 2.5, _round(target));
  }

  bool _decide(_SimLifter l, Lift lift, double w) {
    final ratio = w / l.max(lift);
    final p = 1 / (1 + math.exp((ratio - 0.995) * 40));
    return _rng.nextDouble() < p;
  }

  Map<RefPosition, RefDecision> _lights(Lift lift, bool good) {
    if (good) {
      // Occasionally a 2–1 good lift.
      final split = _rng.nextDouble() < 0.18;
      final dissent = RefPosition.values[_rng.nextInt(3)];
      return {
        for (final p in RefPosition.values)
          p: split && p == dissent
              ? RefDecision(good: false, cards: {_card(lift)})
              : const RefDecision(good: true),
      };
    }
    final reason = _card(lift);
    final reds = _rng.nextDouble() < 0.7 ? 3 : 2;
    final whites = RefPosition.values.toList()..shuffle(_rng);
    final whiteRef = reds == 2 ? whites.first : null;
    return {
      for (final p in RefPosition.values)
        p: p == whiteRef
            ? const RefDecision(good: true)
            : RefDecision(
                good: false,
                cards: {_rng.nextDouble() < 0.85 ? reason : _card(lift)},
              ),
    };
  }

  CardColor _card(Lift lift) {
    final r = _rng.nextDouble();
    return switch (lift) {
      Lift.squat => r < 0.6 ? CardColor.red : (r < 0.85 ? CardColor.blue : CardColor.yellow),
      Lift.bench => r < 0.35 ? CardColor.red : (r < 0.65 ? CardColor.blue : CardColor.yellow),
      Lift.deadlift => r < 0.55 ? CardColor.red : (r < 0.85 ? CardColor.blue : CardColor.yellow),
    };
  }

  // ---------------------------------------------------------------------------

  void _emit() {
    _state = MeetState(
      id: meetId,
      name: 'Bayou Collegiate Cup (Demo)',
      source: MeetSource.demo,
      date: 'Simulated · offline',
      federation: 'USAPL',
      units: 'KG',
      lifters: {for (final l in _lifters) l.id: l.toLifter()},
      platforms: [
        PlatformState(
          id: platformId,
          name: 'Platform 1',
          current: _current,
          clockState: _clock,
          clockStartedAt: _clockStartedAt,
          liveRefs: _liveRefs,
        ),
      ],
      updatedAt: DateTime.now(),
    );
    if (!_states.isClosed) _states.add(_state);
  }
}

class _SimLifter {
  _SimLifter(this.id, this.name, this.gender, this.team, this.weightClass,
      this.bodyweight, this.flight, this.lot, this.squatMax, this.benchMax,
      this.deadMax)
      : attempts = {
          for (final lift in Lift.values) lift: List<Attempt?>.filled(3, null),
        };

  final String id;
  final String name;
  final String gender;
  final String team;
  final String weightClass;
  final double bodyweight;
  final String flight;
  final int lot;
  final double squatMax;
  final double benchMax;
  final double deadMax;
  final Map<Lift, List<Attempt?>> attempts;

  double max(Lift lift) => switch (lift) {
        Lift.squat => squatMax,
        Lift.bench => benchMax,
        Lift.deadlift => deadMax,
      };

  Lifter toLifter() => Lifter(
        id: id,
        name: name,
        gender: gender,
        team: team,
        division: 'Collegiate',
        equipment: 'Raw',
        weightClass: weightClass,
        bodyweight: bodyweight,
        lot: lot,
        session: 1,
        flight: flight,
        platformId: DemoMeetSimulator.platformId,
        attempts: {
          for (final e in attempts.entries)
            e.key: [for (final a in e.value) ?a],
        },
        isDemo: true,
      );
}
