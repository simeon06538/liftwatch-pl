import '../models/meet_models.dart';
import 'scoring.dart';

import '../l10n/l10n.dart';
/// One attempt waiting to be taken.
class QueueEntry {
  const QueueEntry({
    required this.lifter,
    required this.lift,
    required this.round,
    required this.weight,
    required this.estimated,
    required this.groupIndex,
  });

  final Lifter lifter;
  final Lift lift;
  final int round;

  /// Bar weight; estimated when the lifter has not declared it yet.
  final double? weight;
  final bool estimated;

  /// Position of this entry's (session, lift, flight, round) block.
  final int groupIndex;

  AttemptRef get ref => AttemptRef(lifter.id, lift, round);
  String get label => '${lift.label} $round';
}

/// The order lifters will take the platform, computed with the standard
/// rules: each session runs squat → bench → deadlift; within a lift every
/// flight takes its three rounds in turn; inside a round the bar goes up,
/// so lifters are ordered by weight, then by lot number.
class LiftingOrder {
  LiftingOrder._(this.queue, this.platformId);

  final List<QueueEntry> queue;
  final String platformId;

  static final empty = LiftingOrder._(const [], '');

  QueueEntry? get current => queue.isEmpty ? null : queue[0];
  QueueEntry? get onDeck => queue.length > 1 ? queue[1] : null;
  QueueEntry? get inTheHole => queue.length > 2 ? queue[2] : null;

  /// How many attempts come before this lifter's next attempt.
  /// 0 = on the platform now, 1 = on deck, 2 = in the hole.
  /// `null` when the lifter has nothing left on this platform.
  int? liftersOut(String lifterId) {
    for (var i = 0; i < queue.length; i++) {
      if (queue[i].lifter.id == lifterId) return i;
    }
    return null;
  }

  QueueEntry? nextFor(String lifterId) {
    final i = liftersOut(lifterId);
    return i == null ? null : queue[i];
  }

  /// True when any attempt before this lifter's next one is an estimate.
  bool isEstimate(String lifterId) {
    final i = liftersOut(lifterId);
    if (i == null) return false;
    for (var k = 0; k <= i; k++) {
      if (queue[k].estimated) return true;
    }
    return false;
  }

  static String outLabel(int? out) => switch (out) {
        null => tr('DONE'),
        0 => tr('LIFTING'),
        1 => tr('ON DECK'),
        2 => tr('IN THE HOLE'),
        _ => tr('{0} OUT', [out]),
      };

  /// Rough wait time: about one minute per attempt on the platform.
  static Duration estimateWait(int out,
          {Duration perAttempt = const Duration(seconds: 60)}) =>
      perAttempt * out;

  static LiftingOrder build(MeetState meet, String platformId) {
    final lifters =
        meet.lifters.values.where((l) => l.platformId == platformId).toList();
    if (lifters.isEmpty) return LiftingOrder._(const [], platformId);

    final sessions = lifters.map((l) => l.session).toSet().toList()..sort();
    final entries = <QueueEntry>[];
    var group = 0;
    var furthestDone = -1;
    final startedFlights = <(int, String)>{};

    for (final session in sessions) {
      final inSession = lifters.where((l) => l.session == session).toList();
      final flights = inSession.map((l) => l.flight).toSet().toList()..sort();
      for (final lift in Lift.values) {
        for (final flight in flights) {
          final group0 = inSession.where((l) => l.flight == flight).toList();
          for (var round = 1; round <= 3; round++) {
            final block = <QueueEntry>[];
            for (final l in group0) {
              final a = l.attempt(lift, round);
              if (a != null && a.done) {
                furthestDone = group;
                startedFlights.add((session, flight));
                continue;
              }
              final declared = a != null && a.declared;
              block.add(QueueEntry(
                lifter: l,
                lift: lift,
                round: round,
                weight: declared ? a.weight : _estimate(meet, l, lift, round),
                estimated: !declared,
                groupIndex: group,
              ));
            }
            block.sort(_compare);
            entries.addAll(block);
            group++;
          }
        }
      }
    }

    // The platform has reached `furthestDone`: anything still pending in an
    // earlier block was passed. Lifters who never declared a single weight
    // once their flight has started are no-shows / scratches.
    entries.removeWhere((e) =>
        e.groupIndex < furthestDone ||
        (!_hasDeclared(e.lifter) &&
            startedFlights.contains((e.lifter.session, e.lifter.flight))));

    // Put the attempt on the platform first; drop blocks it has moved past.
    final currentRef = meet.platform(platformId)?.current;
    if (currentRef != null) {
      final idx = entries.indexWhere((e) => e.ref == currentRef);
      if (idx >= 0) {
        final cur = entries.removeAt(idx);
        entries.removeWhere((e) => e.groupIndex < cur.groupIndex);
        entries.insert(0, cur);
      }
    }
    return LiftingOrder._(entries, platformId);
  }

  static int _compare(QueueEntry a, QueueEntry b) {
    final wa = a.weight ?? double.infinity;
    final wb = b.weight ?? double.infinity;
    final byWeight = wa.compareTo(wb);
    if (byWeight != 0) return byWeight;
    return a.lifter.lot.compareTo(b.lifter.lot);
  }

  static bool _hasDeclared(Lifter l) =>
      l.attempts.values.any((list) => list.any((a) => a.declared));

  static double? _estimate(MeetState meet, Lifter l, Lift lift, int round) {
    if (round == 1) return Scoring.scoutedOpener(meet, l, lift);
    for (var n = round - 1; n >= 1; n--) {
      final prev = l.attempt(lift, n);
      if (prev == null || !prev.declared) continue;
      final w = prev.weight!;
      if (prev.result == LiftResult.bad) return w;
      return w + _jump(meet, lift, n);
    }
    return null;
  }

  static double _jump(MeetState meet, Lift lift, int fromRound) {
    final kg = switch (lift) {
      Lift.bench => fromRound == 1 ? 5.0 : 2.5,
      _ => fromRound == 1 ? 10.0 : 7.5,
    };
    return meet.isKg ? kg : (kg * 2.2 / 5).round() * 5.0;
  }
}
