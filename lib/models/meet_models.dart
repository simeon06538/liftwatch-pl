// Core domain model for a powerlifting meet.
//
// Both data sources (the offline simulator and LiftingCast) map into these
// immutable classes, so every screen and the lock-screen widget share one
// shape.

enum Lift { squat, bench, deadlift }

extension LiftX on Lift {
  String get label => switch (this) {
        Lift.squat => 'Squat',
        Lift.bench => 'Bench',
        Lift.deadlift => 'Deadlift',
      };

  String get short => switch (this) {
        Lift.squat => 'S',
        Lift.bench => 'B',
        Lift.deadlift => 'D',
      };

  /// Name LiftingCast uses in its documents.
  String get liftingCastKey => switch (this) {
        Lift.squat => 'squat',
        Lift.bench => 'bench',
        Lift.deadlift => 'dead',
      };

  static Lift? fromLiftingCast(String? key) => switch (key) {
        'squat' => Lift.squat,
        'bench' => Lift.bench,
        'dead' || 'deadlift' => Lift.deadlift,
        _ => null,
      };
}

/// The three referees. "Head" is the centre (chief) referee.
enum RefPosition { left, head, right }

extension RefPositionX on RefPosition {
  String get label => switch (this) {
        RefPosition.left => 'Left',
        RefPosition.head => 'Head',
        RefPosition.right => 'Right',
      };
}

/// Failure cards a referee shows alongside a red light.
enum CardColor { red, blue, yellow }

enum LiftResult { pending, good, bad }

class RefDecision {
  const RefDecision({this.good, this.cards = const {}});

  /// `true` = white light, `false` = red light, `null` = not decided yet.
  final bool? good;
  final Set<CardColor> cards;

  bool get decided => good != null;

  static const empty = RefDecision();

  @override
  bool operator ==(Object other) =>
      other is RefDecision &&
      other.good == good &&
      other.cards.length == cards.length &&
      other.cards.containsAll(cards);

  @override
  int get hashCode => Object.hash(good, Object.hashAllUnordered(cards));
}

class Attempt {
  const Attempt({
    required this.lift,
    required this.number,
    this.weight,
    this.result = LiftResult.pending,
    this.decisions = const {},
    this.juryOverride = false,
  });

  final Lift lift;

  /// 1, 2 or 3. 4 is a record attempt that never counts toward the total.
  final int number;

  /// Declared bar weight in the meet's units, or `null` if not declared yet.
  final double? weight;
  final LiftResult result;
  final Map<RefPosition, RefDecision> decisions;

  /// The jury reversed the referees' decision.
  final bool juryOverride;

  bool get declared => weight != null && weight! > 0;
  bool get done => result != LiftResult.pending;
  bool get isGood => result == LiftResult.good;

  int get whiteLights => decisions.values.where((d) => d.good == true).length;
  int get redLights => decisions.values.where((d) => d.good == false).length;

  /// All cards shown on this attempt, most common first.
  List<CardColor> get cards {
    final counts = <CardColor, int>{};
    for (final d in decisions.values) {
      for (final c in d.cards) {
        counts[c] = (counts[c] ?? 0) + 1;
      }
    }
    final list = counts.keys.toList()
      ..sort((a, b) => counts[b]!.compareTo(counts[a]!));
    return list;
  }

  Attempt copyWith({
    double? weight,
    LiftResult? result,
    Map<RefPosition, RefDecision>? decisions,
    bool? juryOverride,
  }) =>
      Attempt(
        lift: lift,
        number: number,
        weight: weight ?? this.weight,
        result: result ?? this.result,
        decisions: decisions ?? this.decisions,
        juryOverride: juryOverride ?? this.juryOverride,
      );
}

class Lifter {
  const Lifter({
    required this.id,
    required this.name,
    required this.gender,
    this.team = '',
    this.division = 'Open',
    this.equipment = 'Raw',
    this.weightClass = '',
    this.bodyweight,
    this.lot = 0,
    this.session = 1,
    this.flight = 'A',
    this.platformId = '',
    this.state = '',
    this.attempts = const {},
    this.isDemo = false,
  });

  final String id;
  final String name;

  /// 'M' or 'F'.
  final String gender;
  final String team;
  final String division;
  final String equipment;

  /// Weight class label, e.g. `83` or `120+`.
  final String weightClass;
  final double? bodyweight;
  final int lot;
  final int session;
  final String flight;
  final String platformId;
  final String state;

  /// Attempts per lift, ordered by attempt number.
  final Map<Lift, List<Attempt>> attempts;

  /// Fictional lifter from the offline simulator.
  final bool isDemo;

  List<Attempt> attemptsFor(Lift lift) => attempts[lift] ?? const [];

  Attempt? attempt(Lift lift, int number) {
    for (final a in attemptsFor(lift)) {
      if (a.number == number) return a;
    }
    return null;
  }

  String get firstName => name.split(' ').first;

  String get shortName {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.length < 2) return name;
    return '${parts.first} ${parts.last[0]}.';
  }

  String get initials {
    final parts = name.trim().split(RegExp(r'\s+'));
    return parts.take(2).map((p) => p.isEmpty ? '' : p[0]).join().toUpperCase();
  }

  Lifter copyWith({
    Map<Lift, List<Attempt>>? attempts,
    double? bodyweight,
  }) =>
      Lifter(
        id: id,
        name: name,
        gender: gender,
        team: team,
        division: division,
        equipment: equipment,
        weightClass: weightClass,
        bodyweight: bodyweight ?? this.bodyweight,
        lot: lot,
        session: session,
        flight: flight,
        platformId: platformId,
        state: state,
        attempts: attempts ?? this.attempts,
        isDemo: isDemo,
      );
}

/// Identifies one attempt of one lifter.
class AttemptRef {
  const AttemptRef(this.lifterId, this.lift, this.number);

  final String lifterId;
  final Lift lift;
  final int number;

  @override
  bool operator ==(Object other) =>
      other is AttemptRef &&
      other.lifterId == lifterId &&
      other.lift == lift &&
      other.number == number;

  @override
  int get hashCode => Object.hash(lifterId, lift, number);

  @override
  String toString() => '$lifterId ${lift.short}$number';
}

enum ClockState { initial, started, stopped }

class PlatformState {
  const PlatformState({
    required this.id,
    required this.name,
    this.current,
    this.clockState = ClockState.initial,
    this.clockStartedAt,
    this.clockLength = const Duration(seconds: 60),
    this.liveRefs = const {},
    this.barAndCollars = 25,
  });

  final String id;
  final String name;

  /// The attempt on the platform right now.
  final AttemptRef? current;
  final ClockState clockState;
  final DateTime? clockStartedAt;
  final Duration clockLength;

  /// Lights as the referees enter them, before the result is saved.
  final Map<RefPosition, RefDecision> liveRefs;

  /// Bar plus collars, used for the plate-loading picture.
  final double barAndCollars;

  Duration clockRemaining(DateTime now) {
    if (clockState != ClockState.started || clockStartedAt == null) {
      return clockLength;
    }
    final left = clockLength - now.difference(clockStartedAt!);
    return left.isNegative ? Duration.zero : left;
  }
}

enum MeetSource { demo, liftingCast, replay }

class MeetState {
  const MeetState({
    required this.id,
    required this.name,
    required this.source,
    required this.lifters,
    required this.platforms,
    this.date = '',
    this.federation = '',
    this.units = 'KG',
    this.updatedAt,
  });

  final String id;
  final String name;
  final MeetSource source;
  final String date;
  final String federation;

  /// 'KG' or 'LBS'. Weights are stored in these units.
  final String units;
  final Map<String, Lifter> lifters;
  final List<PlatformState> platforms;
  final DateTime? updatedAt;

  bool get isKg => units.toUpperCase() != 'LBS';
  String get unitLabel => isKg ? 'kg' : 'lb';

  /// Converts a weight in the meet's units to kilograms.
  double toKg(double w) => isKg ? w : w / 2.20462;

  Lifter? lifter(String? id) => id == null ? null : lifters[id];

  PlatformState? platform(String? id) {
    for (final p in platforms) {
      if (p.id == id) return p;
    }
    return null;
  }

  Attempt? attemptFor(AttemptRef? ref) {
    if (ref == null) return null;
    return lifters[ref.lifterId]?.attempt(ref.lift, ref.number);
  }

  Set<String> get teams => {
        for (final l in lifters.values)
          if (l.team.trim().isNotEmpty) l.team.trim(),
      };
}
