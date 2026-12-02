import '../models/meet_models.dart';
import 'forecast.dart';
import 'scoring.dart';

import '../l10n/l10n.dart';
/// Placing: higher total wins, a tie goes to the lighter lifter.
/// Best lifter: higher DOTS wins.
enum CompareMode { placing, bestLifter }

/// What the other lifter ends up with.
enum Scenario { now, declared, forecast, max }

extension ScenarioX on Scenario {
  String get label => switch (this) {
        Scenario.now => tr('Banked'),
        Scenario.declared => tr('Declared'),
        Scenario.forecast => tr('Forecast'),
        Scenario.max => tr('Max'),
      };

  String get explain => switch (this) {
        Scenario.now => tr('if every attempt they have left misses'),
        Scenario.declared => tr('if they make what they have declared'),
        Scenario.forecast => tr('their likely finish'),
        Scenario.max => tr('if every attempt they have left is good'),
      };
}

enum Verdict { win, winOnBodyweight, tieLoses, lose }

extension VerdictX on Verdict {
  bool get wins => this == Verdict.win || this == Verdict.winOnBodyweight;

  String get label => switch (this) {
        Verdict.win => tr('WIN'),
        Verdict.winOnBodyweight => tr('WIN · lighter'),
        Verdict.tieLoses => tr('TIE · loses'),
        Verdict.lose => tr('LOSE'),
      };
}

class ScenarioTarget {
  const ScenarioTarget({
    required this.scenario,
    required this.theirTotal,
    required this.theirScore,
    required this.target,
    required this.need,
  });

  final Scenario scenario;

  /// Their total in the meet's units (0 = bombed out).
  final double theirTotal;

  /// Their total (placing) or DOTS (best lifter).
  final double theirScore;

  /// My total that beats it (loadable).
  final double target;

  /// What I need from the lift(s) I have left to reach [target].
  final TargetNeed need;
}

/// Head-to-head between the lifter you handle ([me]) and anyone else.
class HeadToHead {
  HeadToHead._(this.meet, this.me, this.them, this.mode, this.mine, this.theirs, this.tieWins, this.scenarios);

  factory HeadToHead.of(MeetState meet, Lifter me, Lifter them, CompareMode mode) {
    final f = Forecast.of(meet);
    final mine = f.lifter(me);
    final theirs = f.lifter(them);
    final tieWins = me.bodyweight != null && them.bodyweight != null && me.bodyweight! < them.bodyweight!;
    final step = meet.isKg ? 2.5 : 5.0;

    double round(double w) => (w / step).round() * step;
    final totals = <Scenario, double>{
      Scenario.now: theirs.finished ? Scoring.total(them) : theirs.floor,
      Scenario.declared: Scoring.projected(them),
      Scenario.forecast: theirs.finished ? Scoring.total(them) : round(theirs.expected),
      Scenario.max: theirs.finished ? Scoring.total(them) : theirs.ceiling,
    };
    final scenarios = [
      for (final e in totals.entries)
        () {
          final theirScore = mode == CompareMode.placing ? e.value : Scoring.points(meet, them, e.value);
          // A bombed-out lifter is beaten by any total.
          final target = e.value <= 0
              ? step
              : mode == CompareMode.placing
                  ? e.value + (tieWins ? 0 : step)
                  : Scoring.totalToOutscore(meet, me, theirScore);
          return ScenarioTarget(
            scenario: e.key,
            theirTotal: e.value,
            theirScore: theirScore,
            target: target,
            need: Scoring.need(meet, me, target),
          );
        }(),
    ];
    return HeadToHead._(meet, me, them, mode, mine, theirs, tieWins, scenarios);
  }

  final MeetState meet;
  final Lifter me;
  final Lifter them;
  final CompareMode mode;
  final LifterForecast mine;
  final LifterForecast theirs;

  /// I'm lighter, so a tied total goes to me (placing only).
  final bool tieWins;
  final List<ScenarioTarget> scenarios;

  ScenarioTarget scenario(Scenario s) => scenarios.firstWhere((x) => x.scenario == s);

  /// They have not made an attempt on every lift yet, so in this scenario
  /// they have no total (but have not bombed out either).
  bool noTotalYet(ScenarioTarget s) => s.theirTotal <= 0 && !Scoring.isBombedOut(them) && !theirs.finished;

  bool get sameClass => Scoring.groupKey(me) == Scoring.groupKey(them);

  /// Their total is final.
  bool get theyAreDone => theirs.finished;

  double get step => meet.isKg ? 2.5 : 5.0;

  /// My total if I make [weight] on [lift]: lifts before it as they stand,
  /// lifts after it at my forecast.
  double myTotalIf(Lift lift, double weight) {
    var sum = 0.0;
    for (final x in Lift.values) {
      if (x.index < lift.index) {
        sum += Scoring.best(me, x);
      } else if (x == lift) {
        sum += weight > Scoring.best(me, x) ? weight : Scoring.best(me, x);
      } else {
        sum += _round(mine.liftForecast[x] ?? 0);
      }
    }
    return sum;
  }

  /// True when [myTotalIf] for [lift] leans on a forecast of later lifts.
  bool usesForecast(Lift lift) => lift != Lift.deadlift;

  Verdict verdict(double myTotal, ScenarioTarget s) {
    if (mode == CompareMode.bestLifter) {
      return Scoring.points(meet, me, myTotal) > s.theirScore ? Verdict.win : Verdict.lose;
    }
    if (myTotal > s.theirTotal) return Verdict.win;
    if (myTotal == s.theirTotal) return tieWins ? Verdict.winOnBodyweight : Verdict.tieLoses;
    return Verdict.lose;
  }

  /// The same lift-by-lift split for bench + deadlift: the bench needed if
  /// the deadlift lands at my forecast.
  double? benchWithForecastDeadlift(TargetNeed need) {
    if (need.remainingLabel != 'bench + deadlift') return null;
    final dl = myForecastDeadlift;
    if (dl <= 0) return null;
    final bench = need.remaining - dl;
    return bench > 0 ? Scoring.roundUp(bench, kg: meet.isKg) : null;
  }

  /// My likely best deadlift, rounded to a loadable weight.
  double get myForecastDeadlift => _round(mine.liftForecast[Lift.deadlift] ?? 0);

  double _round(double w) => (w / step).round() * step;
}
