import 'dart:math' as math;

import '../models/meet_models.dart';
import 'lifting_order.dart';
import 'scoring.dart';

import '../l10n/l10n.dart';
/// How attempts are going in this meet: make rates per attempt, the usual
/// jump after a good lift, and how openers compare between lifts. Each one
/// is blended with typical meet numbers so forecasts work from the first
/// attempt of the day and lean on the meet's own data as it fills in.
class AttemptModel {
  AttemptModel._(this._make, this._samples, this._jump, this._ratio, this.step);

  // [lift.index][attempt - 1]
  final List<List<double>> _make;
  final List<List<int>> _samples;
  // [lift.index][from attempt - 1]: 1→2 and 2→3 after a good lift
  final List<List<double>> _jump;
  // opener ratio [from.index][to.index]
  final List<List<double>> _ratio;

  /// Smallest loadable change: 2.5 kg or 5 lb.
  final double step;

  static const _priorMake = [
    [0.90, 0.82, 0.58], // squat
    [0.90, 0.78, 0.50], // bench
    [0.94, 0.86, 0.60], // deadlift
  ];
  static const _priorJump = [
    [1.045, 1.035],
    [1.045, 1.030],
    [1.050, 1.040],
  ];
  // Openers relative to the squat opener.
  static const _priorRel = [1.0, 0.62, 1.17];

  /// How many attempts the prior counts for.
  static const _priorWeight = 12.0;

  factory AttemptModel.of(MeetState meet) {
    final good = List.generate(3, (_) => List.filled(3, 0));
    final done = List.generate(3, (_) => List.filled(3, 0));
    final jumps = List.generate(3, (_) => [<double>[], <double>[]]);
    final rel = List.generate(3, (_) => List.generate(3, (_) => <double>[]));
    for (final l in meet.lifters.values) {
      final openers = <Lift, double>{};
      for (final lift in Lift.values) {
        for (var n = 1; n <= 3; n++) {
          final a = l.attempt(lift, n);
          if (a == null || !a.declared) continue;
          if (n == 1) openers[lift] = a.weight!;
          if (a.done) {
            done[lift.index][n - 1]++;
            if (a.isGood) good[lift.index][n - 1]++;
          }
          if (n < 3 && a.isGood) {
            final next = l.attempt(lift, n + 1);
            if (next != null && next.declared) {
              final r = next.weight! / a.weight!;
              if (r >= 1.0 && r <= 1.2) jumps[lift.index][n - 1].add(r);
            }
          }
        }
      }
      for (final a in openers.keys) {
        for (final b in openers.keys) {
          if (a != b) rel[a.index][b.index].add(openers[b]! / openers[a]!);
        }
      }
    }
    return AttemptModel._(
      [
        for (var i = 0; i < 3; i++)
          [
            for (var n = 0; n < 3; n++)
              (good[i][n] + _priorMake[i][n] * _priorWeight) / (done[i][n] + _priorWeight),
          ],
      ],
      done,
      [
        for (var i = 0; i < 3; i++)
          [
            for (var n = 0; n < 2; n++)
              jumps[i][n].isEmpty
                  ? _priorJump[i][n]
                  : (_median(jumps[i][n]) * jumps[i][n].length + _priorJump[i][n] * 6) /
                      (jumps[i][n].length + 6),
          ],
      ],
      [
        for (var a = 0; a < 3; a++)
          [
            for (var b = 0; b < 3; b++)
              rel[a][b].length >= 3 ? _median(rel[a][b]) : _priorRel[b] / _priorRel[a],
          ],
      ],
      meet.isKg ? 2.5 : 5.0,
    );
  }

  /// Chance attempt [attempt] (1–3) on [lift] is good.
  double make(Lift lift, int attempt) => _make[lift.index][attempt.clamp(1, 3) - 1];

  /// Attempts already judged in this meet for that lift and attempt number.
  int samples(Lift lift, int attempt) => _samples[lift.index][attempt.clamp(1, 3) - 1];

  /// Usual next attempt after a good [fromAttempt] at [weight].
  double nextAfterGood(Lift lift, int fromAttempt, double weight) =>
      math.max(weight + step, round(weight * _jump[lift.index][fromAttempt.clamp(1, 2) - 1]));

  /// Opener on [to] estimated from an opener of [from].
  double openerFrom(Lift from, double weight, Lift to) => round(weight * _ratio[from.index][to.index]);

  double round(double w) => (w / step).round() * step;

  static double _median(List<double> xs) {
    final s = [...xs]..sort();
    final m = s.length ~/ 2;
    return s.length.isOdd ? s[m] : (s[m - 1] + s[m]) / 2;
  }
}

/// One way a lifter's meet can end.
class Outcome {
  const Outcome(this.total, this.score, this.p);

  /// Total in the meet's units; 0 = bombed out.
  final double total;

  /// Best Lifter score for that total (the meet's formula).
  final double score;
  final double p;
}

/// Where a lifter's total is heading, from their real attempts so far and
/// [AttemptModel] for the attempts they have left. Every branch of the
/// remaining attempts is enumerated (at most 2⁹), so this is exact for the
/// model, with no random sampling.
class LifterForecast {
  LifterForecast._({
    required this.lifter,
    required this.outcomes,
    required this.floor,
    required this.floorScore,
    required this.ceiling,
    required this.liftForecast,
    required this.hasData,
    required this.finished,
  });

  final Lifter lifter;

  /// Outcomes sorted by score, low to high. Probabilities add up to 1.
  final List<Outcome> outcomes;

  /// Total if every remaining attempt misses (0 if that would bomb them).
  final double floor;
  final double floorScore;

  /// Total if every remaining attempt is good at the forecast weights.
  final double ceiling;

  /// Likely best on each lift, given at least one good attempt.
  final Map<Lift, double> liftForecast;

  /// False when nothing is declared (no-show or no openers yet).
  final bool hasData;
  final bool finished;

  double get bombChance => outcomes.where((o) => o.total <= 0).fold(0.0, (s, o) => s + o.p);

  /// Average total over the outcomes where they post a total.
  double get expected {
    var p = 0.0, sum = 0.0;
    for (final o in outcomes) {
      if (o.total > 0) {
        p += o.p;
        sum += o.total * o.p;
      }
    }
    return p == 0 ? 0 : sum / p;
  }

  double get expectedScore {
    var p = 0.0, sum = 0.0;
    for (final o in outcomes) {
      if (o.total > 0) {
        p += o.p;
        sum += o.score * o.p;
      }
    }
    return p == 0 ? 0 : sum / p;
  }

  double get ceilingScore => outcomes.isEmpty ? 0 : outcomes.last.score;

  /// Chance the total is at least [total].
  double chanceAtLeast(double total) =>
      outcomes.where((o) => o.total >= total - 1e-6).fold(0.0, (s, o) => s + o.p);

}

enum RaceStatus { clinched, leading, contender, longShot, out }

extension RaceStatusX on RaceStatus {
  String get label => switch (this) {
        RaceStatus.clinched => tr('CLINCHED'),
        RaceStatus.leading => tr('LEADING'),
        RaceStatus.contender => tr('IN THE RUNNING'),
        RaceStatus.longShot => tr('LONG SHOT'),
        RaceStatus.out => tr('OUT OF REACH'),
      };

  bool get alive => this != RaceStatus.out;
}

class RaceEntry {
  const RaceEntry({
    required this.forecast,
    required this.winChance,
    required this.status,
    this.target,
  });

  final LifterForecast forecast;
  final double winChance;
  final RaceStatus status;

  /// Total that wins it: for the leader, the total that beats everyone's
  /// best case; for the rest, the total that passes the leader's forecast.
  final double? target;

  Lifter get lifter => forecast.lifter;
}

/// Which lifters compete for one Best Lifter award.
class RaceFilter {
  const RaceFilter({required this.gender, this.division, this.equipment});
  final String gender;
  final String? division;
  final String? equipment;

  bool matches(Lifter l) =>
      l.gender == gender &&
      (division == null || l.division == division) &&
      (equipment == null || l.equipment == equipment);

  String get key => '$gender|$division|$equipment';

  String get title {
    final g = switch (gender) { 'M' => tr('Men'), 'F' => tr('Women'), _ => gender };
    return [g, ?equipment, ?division].join(' · ');
  }
}

class BestLifterRace {
  const BestLifterRace(this.filter, this.entries);
  final RaceFilter filter;

  /// Contenders first (by win chance, then forecast DOTS), then the rest.
  final List<RaceEntry> entries;

  RaceEntry? get leader => entries.isEmpty ? null : entries.first;
  Iterable<RaceEntry> get alive => entries.where((e) => e.status.alive);
  int get inTheRunning => entries.where((e) => e.status.index <= RaceStatus.contender.index).length;

  RaceEntry? entryFor(String lifterId) {
    for (final e in entries) {
      if (e.lifter.id == lifterId) return e;
    }
    return null;
  }
}

/// Forecasts for every lifter in a meet, cached per set of attempts.
class Forecast {
  Forecast._(this.meet) : model = AttemptModel.of(meet) {
    for (final p in meet.platforms) {
      _platforms.add(p.id);
      for (final e in LiftingOrder.build(meet, p.id).queue) {
        _pending.add(e.ref);
      }
    }
    for (final l in meet.lifters.values) {
      for (final lift in Lift.values) {
        if (l.attemptsFor(lift).any((a) => a.declared)) {
          _contested.putIfAbsent(l.division, () => {}).add(lift);
        }
      }
    }
  }

  /// Lifts each division actually contests (bench-only and deadlift-only
  /// divisions total just those lifts).
  final _contested = <String, Set<Lift>>{};

  List<Lift> _liftsFor(Lifter l) {
    final set = _contested[l.division];
    if (set == null || set.isEmpty) {
      // Before anyone declares: the lifts in their OpenPowerlifting history
      // (a bench-only lifter is not forecast to squat).
      final scout = meet.scouting[l.id];
      if (scout != null && scout.hasLifts) {
        return [for (final x in Lift.values) if ((scout.best(x) ?? 0) > 0) x];
      }
      return Lift.values;
    }
    return [for (final x in Lift.values) if (set.contains(x)) x];
  }

  final MeetState meet;
  final AttemptModel model;

  /// Attempts still to come by the lifting order. An untaken attempt that
  /// is not in it was passed (withdrawal, scratch, flight moved on).
  final _pending = <AttemptRef>{};
  final _platforms = <String>{};

  bool _forfeited(Lifter l, Lift lift, int n) =>
      _platforms.contains(l.platformId) && !_pending.contains(AttemptRef(l.id, lift, n));

  bool _hasAttemptsLeft(Lifter l) {
    for (final lift in _liftsFor(l)) {
      for (var n = 1; n <= 3; n++) {
        final a = l.attempt(lift, n);
        if (a != null && a.done) continue;
        if (!_forfeited(l, lift, n)) return true;
      }
    }
    return false;
  }
  final _lifters = <String, LifterForecast>{};
  final _races = <String, BestLifterRace>{};

  static int? _cacheKey;
  static Forecast? _cache;

  /// Recomputes only when an attempt, weight, result or bodyweight changed.
  static Forecast of(MeetState meet) {
    final key = _signature(meet);
    if (key != _cacheKey || _cache == null) {
      _cacheKey = key;
      _cache = Forecast._(meet);
    }
    return _cache!;
  }

  static int _signature(MeetState meet) {
    var h = Object.hash(meet.id, meet.scoring, meet.scouting.length, meet.worldRecords.length);
    for (final e in meet.scouting.entries) {
      h = Object.hash(h, e.key, e.value.username, e.value.total, e.value.bodyweight);
    }
    for (final l in meet.lifters.values) {
      h = Object.hash(h, l.id, l.bodyweight);
      for (final lift in Lift.values) {
        for (final a in l.attemptsFor(lift)) {
          h = Object.hash(h, lift.index, a.number, a.weight, a.result.index);
        }
      }
    }
    return h;
  }

  LifterForecast lifter(Lifter l) => _lifters.putIfAbsent(l.id, () => _build(meet.lifter(l.id) ?? l));

  // ---------------------------------------------------------------------------

  LifterForecast _build(Lifter l) {
    final lifts = _liftsFor(l);
    final perLift = <Lift, Map<double, double>>{
      for (final lift in lifts) lift: _liftOutcomes(l, lift, _opener(l, lift)),
    };
    final hasData = perLift.values.any((m) => m.keys.any((w) => w > 0));

    // Combine the lifts; any lift with no good attempt bombs the total.
    var totals = <double, double>{0: 1};
    var first = true;
    for (final dist in perLift.values) {
      final next = <double, double>{};
      for (final a in totals.entries) {
        for (final b in dist.entries) {
          final t = (a.key > 0 || first) && b.key > 0 ? a.key + b.key : 0.0;
          next[t] = (next[t] ?? 0) + a.value * b.value;
        }
      }
      totals = next;
      first = false;
    }
    final outcomes = [
      for (final e in totals.entries) Outcome(e.key, Scoring.points(meet, l, e.key), e.value),
    ]..sort((a, b) {
        final byScore = a.score.compareTo(b.score);
        return byScore != 0 ? byScore : a.total.compareTo(b.total);
      });

    final floorLifts = lifts.map((x) => Scoring.best(l, x)).toList();
    final floor = floorLifts.every((w) => w > 0) ? floorLifts.fold(0.0, (s, w) => s + w) : 0.0;
    final ceiling = perLift.values.every((m) => m.keys.any((w) => w > 0))
        ? perLift.values.fold(0.0, (s, m) => s + m.keys.reduce(math.max))
        : 0.0;

    return LifterForecast._(
      lifter: l,
      outcomes: outcomes,
      floor: floor,
      floorScore: Scoring.points(meet, l, floor),
      ceiling: ceiling,
      liftForecast: {
        for (final e in perLift.entries) e.key: _conditionalMean(e.value),
      },
      hasData: hasData,
      finished: Scoring.isBombedOut(l) || !_hasAttemptsLeft(l),
    );
  }

  /// Declared opener, else one estimated from their OpenPowerlifting best,
  /// else from the lifter's other openers.
  double? _opener(Lifter l, Lift lift) {
    final own = l.attempt(lift, 1);
    if (own != null && own.declared) return own.weight;
    final scouted = Scoring.scoutedOpener(meet, l, lift);
    if (scouted != null) return scouted;
    for (final other in Lift.values) {
      final o = l.attempt(other, 1);
      if (other != lift && o != null && o.declared) return model.openerFrom(other, o.weight!, lift);
    }
    return null;
  }

  /// Best good attempt on [lift] → chance (0 = no good attempt).
  Map<double, double> _liftOutcomes(Lifter l, Lift lift, double? opener) {
    final out = <double, double>{};
    void add(double best, double p) => out[best] = (out[best] ?? 0) + p;

    void walk(int n, double best, double? last, bool lastGood, double p) {
      if (n > 3) return add(best, p);
      final a = l.attempt(lift, n);
      if (a != null && a.done) {
        final w = a.weight ?? last ?? 0;
        return walk(n + 1, a.isGood && w > best ? w : best, w, a.isGood, p);
      }
      if (_forfeited(l, lift, n)) return walk(n + 1, best, last, lastGood, p);
      double? w;
      if (a != null && a.declared) {
        w = a.weight;
      } else if (n == 1) {
        w = opener;
      } else if (last != null && last > 0) {
        // After a miss lifters usually repeat the weight.
        w = lastGood ? model.nextAfterGood(lift, n - 1, last) : last;
      }
      if (w == null || w <= 0) return add(best, p);
      final m = model.make(lift, n);
      walk(n + 1, math.max(best, w), w, true, p * m);
      walk(n + 1, best, w, false, p * (1 - m));
    }

    walk(1, 0, null, false, 1);
    return out;
  }

  static double _conditionalMean(Map<double, double> dist) {
    var p = 0.0, sum = 0.0;
    for (final e in dist.entries) {
      if (e.key > 0) {
        p += e.value;
        sum += e.key * e.value;
      }
    }
    return p == 0 ? 0 : sum / p;
  }

  // ---------------------------------------------------------------------------
  // Best Lifter

  List<String> get genders {
    final g = {for (final l in meet.lifters.values) if (l.gender.isNotEmpty) l.gender}.toList()..sort();
    return g;
  }

  List<String> divisions(String gender) =>
      ({for (final l in meet.lifters.values) if (l.gender == gender && l.division.isNotEmpty) l.division}.toList()..sort());

  List<String> equipment(String gender) =>
      ({for (final l in meet.lifters.values) if (l.gender == gender && l.equipment.isNotEmpty) l.equipment}.toList()..sort());

  /// The award [l] competes for: their gender, and their equipment when the
  /// meet has raw and equipped lifters (those are separate awards).
  RaceFilter filterFor(Lifter l) => RaceFilter(
        gender: l.gender,
        equipment: equipment(l.gender).length > 1 ? l.equipment : null,
      );

  /// Equipment with the most lifters of [gender].
  String? mainEquipment(String gender) {
    final counts = <String, int>{};
    for (final l in meet.lifters.values) {
      if (l.gender == gender && l.equipment.isNotEmpty) counts[l.equipment] = (counts[l.equipment] ?? 0) + 1;
    }
    if (counts.isEmpty) return null;
    return counts.entries.reduce((a, b) => b.value > a.value ? b : a).key;
  }

  /// Who can still win Best Lifter (by the meet's formula) for [filter].
  BestLifterRace race(RaceFilter filter) => _races.putIfAbsent(filter.key, () => _race(filter));

  BestLifterRace _race(RaceFilter filter) {
    final fs = [
      for (final l in meet.lifters.values)
        if (filter.matches(l) && Scoring.canScore(meet, l))
          if (lifter(l) case final f when f.hasData) f,
    ];
    if (fs.isEmpty) return BestLifterRace(filter, const []);

    // Win chance: P(my score beats everyone else's), lifters independent.
    // One sweep up through every outcome score keeps the product of
    // everyone's chance of scoring below it (as a log sum, counting zeros),
    // so each lifter's outcome is answered without looping over the field.
    final events = <(double, int, int, double)>[]; // score, 0 = query / 1 = add, lifter, p
    for (var i = 0; i < fs.length; i++) {
      for (final o in fs[i].outcomes) {
        if (o.score > 0) events.add((o.score, 0, i, o.p));
        events.add((o.score, 1, i, o.p));
      }
    }
    events.sort((a, b) {
      final byScore = a.$1.compareTo(b.$1);
      return byScore != 0 ? byScore : a.$2 - b.$2; // queries see strictly lower scores
    });
    final below = List<double>.filled(fs.length, 0);
    final win = List<double>.filled(fs.length, 0);
    var zeros = fs.length;
    var logSum = 0.0;
    for (final (_, kind, i, p) in events) {
      if (kind == 0) {
        final others = zeros - (below[i] == 0 ? 1 : 0);
        if (others == 0) win[i] += p * math.exp(logSum - (below[i] > 0 ? math.log(below[i]) : 0));
      } else {
        final old = below[i];
        final next = math.min(1.0, old + p);
        if (old == 0) {
          zeros--;
        } else {
          logSum -= math.log(old);
        }
        logSum += math.log(next);
        below[i] = next;
      }
    }
    final wins = <String, double>{for (var i = 0; i < fs.length; i++) fs[i].lifter.id: win[i]};
    final sum = wins.values.fold(0.0, (s, w) => s + w);
    if (sum > 0) wins.updateAll((_, w) => w / sum);

    final floors = [...fs.map((f) => f.floorScore)]..sort((a, b) => b.compareTo(a));
    final ceilings = [...fs.map((f) => f.ceilingScore)]..sort((a, b) => b.compareTo(a));
    double bestOther(List<double> sorted, double mine) =>
        sorted.length < 2 ? 0 : (sorted[0] == mine ? sorted[1] : sorted[0]);

    final ranked = [...fs]..sort((a, b) {
        final byWin = wins[b.lifter.id]!.compareTo(wins[a.lifter.id]!);
        return byWin != 0 ? byWin : b.expectedScore.compareTo(a.expectedScore);
      });
    final leader = ranked.first;
    final entries = <RaceEntry>[];
    for (final f in ranked) {
      final floor = f.floorScore;
      final w = wins[f.lifter.id]!;
      final RaceStatus status;
      if (floor > 0 && floor > bestOther(ceilings, f.ceilingScore)) {
        status = RaceStatus.clinched;
      } else if (f.ceilingScore <= 0 || f.ceilingScore < bestOther(floors, floor)) {
        status = RaceStatus.out;
      } else if (identical(f, leader)) {
        status = RaceStatus.leading;
      } else if (w >= 0.02) {
        status = RaceStatus.contender;
      } else {
        status = RaceStatus.longShot;
      }
      final double? target = switch (status) {
        RaceStatus.clinched => null,
        RaceStatus.leading => Scoring.totalToOutscore(meet, f.lifter, bestOther(ceilings, f.ceilingScore)),
        RaceStatus.out => null,
        _ => Scoring.totalToOutscore(meet, f.lifter, leader.expectedScore),
      };
      entries.add(RaceEntry(forecast: f, winChance: w, status: status, target: target));
    }
    // Out-of-reach lifters go last, keeping the win-chance order.
    return BestLifterRace(filter, [
      ...entries.where((e) => e.status.alive),
      ...entries.where((e) => !e.status.alive),
    ]);
  }
}
