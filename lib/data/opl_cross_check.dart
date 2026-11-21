import '../engine/scoring.dart';
import '../models/meet_models.dart';
import 'opl_meets.dart';
import 'roster_scout.dart';

/// One lift (or total) that differs between this meet and OpenPowerlifting.
class CrossCheckLine {
  const CrossCheckLine({required this.lifter, required this.what, required this.ours, required this.theirs});

  final String lifter;

  /// 'Squat', 'Bench', 'Deadlift' or 'Total'.
  final String what;

  /// Kilograms; null = no result.
  final double? ours;
  final double? theirs;
}

class CrossCheckResult {
  const CrossCheckResult({
    required this.page,
    required this.compared,
    required this.matching,
    required this.differences,
    required this.onlyHere,
    required this.onlyOnOpl,
    this.renamed = const [],
  });

  final OplMeetPage page;

  /// Lifters found on both sides, and how many of them match exactly.
  final int compared;
  final int matching;
  final List<CrossCheckLine> differences;

  /// Lifters with a result here and none on OpenPowerlifting, and the other way.
  final List<String> onlyHere;
  final List<String> onlyOnOpl;

  /// (name here, name on OpenPowerlifting) for lifters whose lifts match
  /// exactly under a different name (a name change or a typo).
  final List<(String, String)> renamed;

  bool get allMatch => differences.isEmpty && onlyHere.isEmpty;
}

/// Compares a meet's results with its OpenPowerlifting page, an
/// independent record (results are entered there from the official
/// results, weeks after the meet). Lifters are matched by name; best lifts
/// and totals are compared in kilograms.
class OplCrossCheck {
  OplCrossCheck._();

  static CrossCheckResult compare(MeetState meet, OplMeetPage page) {
    final theirs = <String, OplEntry>{};
    for (final e in page.entries) {
      theirs.putIfAbsent(RosterScout.normalize(e.name), () => e);
    }
    final seen = <String>{};
    final diffs = <CrossCheckLine>[];
    final onlyHere = <String>[];
    var compared = 0, matching = 0;
    double? kg(double w) => w <= 0 ? null : (meet.isKg ? w : w / 2.20462);
    bool same(double? a, double? b) => (a == null && b == null) || (a != null && b != null && (a - b).abs() < (meet.isKg ? 0.01 : 0.3));

    for (final l in meet.lifters.values) {
      final lifted = l.attempts.values.any((list) => list.any((a) => a.done && a.declared));
      if (!lifted) continue;
      final key = RosterScout.normalize(l.name);
      final o = theirs[key];
      if (o == null) {
        onlyHere.add(l.name);
        continue;
      }
      seen.add(key);
      compared++;
      final rows = <CrossCheckLine>[];
      for (final (lift, label) in [(Lift.squat, 'Squat'), (Lift.bench, 'Bench'), (Lift.deadlift, 'Deadlift')]) {
        final ours = kg(Scoring.best(l, lift));
        final their = o.best[lift];
        if (!same(ours, their)) rows.add(CrossCheckLine(lifter: l.name, what: label, ours: ours, theirs: their));
      }
      final ourTotal = Scoring.hasFullTotal(l) || l.attempts.length < 3 ? kg(Scoring.total(l)) : null;
      if (!same(ourTotal, o.total) && !(ourTotal == null && (o.total ?? 0) == 0)) {
        rows.add(CrossCheckLine(lifter: l.name, what: 'Total', ours: ourTotal, theirs: o.total));
      }
      if (rows.isEmpty) matching++;
      diffs.addAll(rows);
    }
    // Same lifts under another name: the same lifter, listed differently.
    final renamed = <(String, String)>[];
    String sig(double? s, double? b, double? d, double? t) => [s, b, d, t].map((v) => v?.toStringAsFixed(1) ?? '-').join('|');
    for (final name in [...onlyHere]) {
      final l = meet.lifters.values.firstWhere((x) => x.name == name);
      final mine = sig(kg(Scoring.best(l, Lift.squat)), kg(Scoring.best(l, Lift.bench)), kg(Scoring.best(l, Lift.deadlift)),
          kg(Scoring.total(l)));
      for (final e in theirs.entries) {
        if (seen.contains(e.key) || (e.value.total ?? 0) <= 0) continue;
        final o = e.value;
        if (sig(o.best[Lift.squat], o.best[Lift.bench], o.best[Lift.deadlift], o.total) == mine) {
          seen.add(e.key);
          onlyHere.remove(name);
          renamed.add((name, o.name));
          compared++;
          matching++;
          break;
        }
      }
    }
    final onlyOnOpl = [
      for (final e in theirs.entries)
        if (!seen.contains(e.key) && (e.value.total ?? 0) > 0) e.value.name,
    ];
    return CrossCheckResult(
      page: page,
      compared: compared,
      matching: matching,
      differences: diffs,
      onlyHere: onlyHere,
      onlyOnOpl: onlyOnOpl,
      renamed: renamed,
    );
  }
}
