import '../models/meet_models.dart';

import '../l10n/l10n.dart';
enum IssueLevel { info, warning }

/// Something in the meet's scoring that does not add up.
class ScoringIssue {
  const ScoringIssue({required this.lifterId, required this.text, this.ref, this.level = IssueLevel.warning});

  final String lifterId;
  final AttemptRef? ref;
  final IssueLevel level;
  final String text;
}

/// Checks a meet's results against the rules and against themselves, so a
/// mistyped result or a light that did not reach the scoring table is
/// flagged instead of silently trusted:
///
/// * the saved result disagrees with the referees' lights (2 of 3 decide),
///   unless the jury overturned it
/// * a card on a white light
/// * an attempt lower than the lifter's previous one on that lift
///   (attempts may never go down)
/// * a weight that is not a loadable multiple (0.5 kg / 1 lb)
/// * a bodyweight over the lifter's weight class
class ScoringChecks {
  ScoringChecks._();

  static List<ScoringIssue> run(MeetState meet) => [
        for (final l in meet.lifters.values) ...forLifter(meet, l),
      ];

  static List<ScoringIssue> forAttempt(MeetState meet, AttemptRef ref) {
    final l = meet.lifter(ref.lifterId);
    if (l == null) return const [];
    return [for (final i in forLifter(meet, l)) if (i.ref == ref) i];
  }

  static List<ScoringIssue> forLifter(MeetState meet, Lifter l) {
    final out = <ScoringIssue>[];
    String name(Attempt a) => '${a.lift.label} ${a.number}';
    for (final lift in Lift.values) {
      final list = l.attemptsFor(lift);
      for (final a in list) {
        final ref = AttemptRef(l.id, lift, a.number);
        final decided = a.decisions.values.where((d) => d.decided).toList();
        if (a.done && a.declared && decided.length == 3) {
          final whites = decided.where((d) => d.good == true).length;
          final byLights = whites >= 2;
          if (byLights != a.isGood && !a.juryOverride) {
            out.add(ScoringIssue(
              lifterId: l.id,
              ref: ref,
              text: (a.isGood
                  ? tr('{0} saved as GOOD but the lights were {1} white, {2} red', [name(a), whites, 3 - whites])
                  : tr('{0} saved as NO LIFT but the lights were {1} white, {2} red', [name(a), whites, 3 - whites])),
            ));
          }
          for (final e in a.decisions.entries) {
            if (e.value.good == true && e.value.cards.isNotEmpty) {
              out.add(ScoringIssue(
                lifterId: l.id,
                ref: ref,
                level: IssueLevel.info,
                text: tr('{0}: {1} referee gave a white light with a card', [name(a), e.key.label.toLowerCase()]),
              ));
            }
          }
        }
        if (a.declared && a.number <= 3) {
          final step = meet.isKg ? 0.5 : 1.0;
          final r = a.weight! / step;
          if ((r - r.round()).abs() > 1e-6) {
            out.add(ScoringIssue(
              lifterId: l.id,
              ref: ref,
              text: tr('{0}: {1} {2} is not a loadable weight', [name(a), _w(a.weight!), meet.unitLabel]),
            ));
          }
          if (a.number > 1) {
            final prev = l.attempt(lift, a.number - 1);
            if (prev != null && prev.declared && a.weight! < prev.weight!) {
              out.add(ScoringIssue(
                lifterId: l.id,
                ref: ref,
                text: tr('{0} ({1}) is lower than attempt {2} ({3}): attempts can only go up', [name(a), _w(a.weight!), prev.number, _w(prev.weight!)]),
              ));
            }
          }
        }
      }
    }
    final cls = double.tryParse(l.weightClass);
    final bw = l.bodyweight;
    if (meet.isKg && cls != null && bw != null && !l.weightClass.contains('+') && bw > cls + 1e-9) {
      out.add(ScoringIssue(
        lifterId: l.id,
        text: tr('Bodyweight {0} is over the {1} class', [_w(bw), l.weightClass]),
      ));
    }
    return out;
  }

  static String _w(double w) => w == w.roundToDouble() ? w.toStringAsFixed(0) : '$w';
}
