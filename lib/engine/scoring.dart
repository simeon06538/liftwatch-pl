import 'dart:math' as math;

import '../models/meet_models.dart';

/// What a lifter needs from their remaining lift(s) to reach a target total.
class TargetNeed {
  const TargetNeed({
    required this.target,
    required this.locked,
    required this.remaining,
    required this.remainingLabel,
    required this.reached,
    this.currentBestOnRemaining = 0,
  });

  /// Total to reach (already rounded to a loadable weight).
  final double target;

  /// Points already banked from finished lifts.
  final double locked;

  /// Weight needed from the remaining lift(s); 0 when already reached.
  final double remaining;

  /// 'deadlift', 'bench + deadlift', 'total' or '' when the meet is over.
  final String remainingLabel;
  final bool reached;
  final double currentBestOnRemaining;
}

class RivalNeed {
  const RivalNeed({
    required this.rival,
    required this.rivalTotal,
    required this.rivalProjected,
    required this.tieWins,
    required this.need,
  });

  final Lifter rival;

  /// Rival's total if every declared attempt they have left is good.
  final double rivalTotal;
  final bool rivalProjected;

  /// Lifter is lighter, so a tied total wins.
  final bool tieWins;
  final TargetNeed need;
}

class Scoring {
  Scoring._();

  /// Team points by place: 12-9-8-7-6-5-4-3-2-1 (LiftingCast default).
  static const placePoints = {
    1: 12, 2: 9, 3: 8, 4: 7, 5: 6, 6: 5, 7: 4, 8: 3, 9: 2, 10: 1, //
  };

  static double best(Lifter l, Lift lift) {
    var b = 0.0;
    for (final a in l.attemptsFor(lift)) {
      if (a.number <= 3 && a.isGood && (a.weight ?? 0) > b) b = a.weight!;
    }
    return b;
  }

  /// All three attempts on a lift are done and none was good.
  static bool bombed(Lifter l, Lift lift) {
    final taken =
        l.attemptsFor(lift).where((a) => a.number <= 3 && a.done).toList();
    return taken.length >= 3 && taken.every((a) => !a.isGood);
  }

  static bool isBombedOut(Lifter l) => Lift.values.any((x) => bombed(l, x));

  static double total(Lifter l) =>
      isBombedOut(l) ? 0 : Lift.values.fold(0.0, (s, x) => s + best(l, x));

  static bool hasFullTotal(Lifter l) =>
      !isBombedOut(l) && Lift.values.every((x) => best(l, x) > 0);

  /// Best possible total if every declared, untaken attempt is good.
  static double projected(Lifter l) {
    if (isBombedOut(l)) return 0;
    var sum = 0.0;
    for (final lift in Lift.values) {
      var b = best(l, lift);
      for (final a in l.attemptsFor(lift)) {
        if (a.number <= 3 && !a.done && a.declared && a.weight! > b) {
          b = a.weight!;
        }
      }
      sum += b;
    }
    return sum;
  }

  static bool hasPendingDeclared(Lifter l) => l.attempts.values
      .expand((x) => x)
      .any((a) => a.number <= 3 && !a.done && a.declared);

  /// First lift the lifter still has attempts left on, or `null` if finished.
  static Lift? currentLift(Lifter l) {
    for (final lift in Lift.values) {
      final done = l
          .attemptsFor(lift)
          .where((a) => a.number <= 3 && a.done)
          .length;
      if (done < 3) return lift;
    }
    return null;
  }

  /// DOTS score (bodyweight-adjusted total).
  static double dots(double totalKg, double? bodyweightKg, String gender) {
    if (totalKg <= 0 || bodyweightKg == null || bodyweightKg <= 0) return 0;
    return totalKg * 500 / _dotsDenominator(bodyweightKg, gender);
  }

  /// Total (kg) that scores exactly [score] DOTS at [bodyweightKg].
  static double totalForDots(double score, double bodyweightKg, String gender) =>
      score * _dotsDenominator(bodyweightKg, gender) / 500;

  static double _dotsDenominator(double bodyweightKg, String gender) {
    final male = gender.toUpperCase().startsWith('M');
    final bw = bodyweightKg.clamp(40.0, male ? 210.0 : 150.0);
    final c = male
        ? const [-0.0000010930, 0.0007391293, -0.1918759221, 24.0900756, -307.75076]
        : const [-0.0000010706, 0.0005158568, -0.1126655495, 13.6175032, -57.96288];
    return c[0] * math.pow(bw, 4) +
        c[1] * math.pow(bw, 3) +
        c[2] * math.pow(bw, 2) +
        c[3] * bw +
        c[4];
  }

  /// DOTS for a total in the meet's units.
  static double dotsIn(MeetState meet, Lifter l, double total) => dots(
        meet.toKg(total),
        l.bodyweight == null ? null : meet.toKg(l.bodyweight!),
        l.gender,
      );

  /// Smallest loadable total (meet units) that scores more than [score] DOTS.
  static double totalToOutscore(MeetState meet, Lifter l, double score) {
    final step = meet.isKg ? 2.5 : 5.0;
    if (l.bodyweight == null || score <= 0) return step;
    final kg = totalForDots(score, meet.toKg(l.bodyweight!), l.gender);
    var t = roundUp(meet.isKg ? kg : kg * 2.20462, kg: meet.isKg);
    while (dotsIn(meet, l, t) <= score) {
      t += step;
    }
    return t;
  }

  static String groupKey(Lifter l) =>
      '${l.gender}|${l.division}|${l.equipment}|${l.weightClass}';

  /// Place inside each division / equipment / weight class.
  /// Ties go to the lighter lifter, then the lower lot number.
  static Map<String, int> places(MeetState meet) {
    final groups = <String, List<Lifter>>{};
    for (final l in meet.lifters.values) {
      groups.putIfAbsent(groupKey(l), () => []).add(l);
    }
    final out = <String, int>{};
    for (final list in groups.values) {
      list.sort((a, b) {
        final byTotal = total(b).compareTo(total(a));
        if (byTotal != 0) return byTotal;
        final byBw = (a.bodyweight ?? 999).compareTo(b.bodyweight ?? 999);
        if (byBw != 0) return byBw;
        return a.lot.compareTo(b.lot);
      });
      var place = 1;
      for (final l in list) {
        if (total(l) > 0) out[l.id] = place++;
      }
    }
    return out;
  }

  /// Team points from places (12-9-8-…), highest first.
  static List<MapEntry<String, int>> teamPoints(MeetState meet) {
    final placeMap = places(meet);
    final pts = <String, int>{};
    for (final l in meet.lifters.values) {
      final team = l.team.trim();
      if (team.isEmpty) continue;
      pts[team] = (pts[team] ?? 0) + (placePoints[placeMap[l.id]] ?? 0);
    }
    return pts.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
  }

  /// Rounds up to the next loadable total (2.5 kg or 5 lb).
  static double roundUp(double w, {bool kg = true}) {
    final step = kg ? 2.5 : 5.0;
    return (w / step - 1e-9).ceil() * step;
  }

  /// What [l] needs from the lift(s) they have left to reach [target]
  /// (in the meet's units).
  static TargetNeed need(MeetState meet, Lifter l, double target) {
    final t = roundUp(target, kg: meet.isKg);
    final lift = currentLift(l);
    final now = total(l);
    if (lift == null) {
      return TargetNeed(
        target: t,
        locked: now,
        remaining: 0,
        remainingLabel: '',
        reached: hasFullTotal(l) && now >= t,
      );
    }
    final lockedLifts = Lift.values.takeWhile((x) => x != lift).toList();
    final locked = lockedLifts.fold(0.0, (s, x) => s + best(l, x));
    final label = switch (lift) {
      Lift.deadlift => 'deadlift',
      Lift.bench => 'bench + deadlift',
      Lift.squat => 'total',
    };
    final remaining = math.max(0.0, t - locked);
    final bestNow = lift == Lift.deadlift ? best(l, Lift.deadlift) : 0.0;
    final reached = hasFullTotal(l) && now >= t;
    return TargetNeed(
      target: t,
      locked: locked,
      remaining: reached ? 0 : remaining,
      remainingLabel: label,
      reached: reached,
      currentBestOnRemaining: bestNow,
    );
  }

  /// What [me] needs to finish ahead of [rival].
  static RivalNeed neededToBeat(MeetState meet, Lifter me, Lifter rival) {
    final rivalTotal = projected(rival);
    final tieWins = me.bodyweight != null &&
        rival.bodyweight != null &&
        me.bodyweight! < rival.bodyweight!;
    final step = meet.isKg ? 2.5 : 5.0;
    final target = rivalTotal + (tieWins ? 0 : step);
    return RivalNeed(
      rival: rival,
      rivalTotal: rivalTotal,
      rivalProjected: hasPendingDeclared(rival),
      tieWins: tieWins,
      need: need(meet, me, target),
    );
  }
}
