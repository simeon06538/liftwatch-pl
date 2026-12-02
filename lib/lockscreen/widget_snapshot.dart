import '../engine/lifting_order.dart';
import '../engine/scoring.dart';
import '../models/meet_models.dart';
import '../state/meet_controller.dart';
import '../ui/format.dart';

import '../l10n/l10n.dart';
/// Everything the lock-screen surfaces show, flattened to strings so the
/// same data feeds the Android widget, the ongoing notification, the iOS
/// widget / Live Activity and the in-app preview.
class WidgetSnapshot {
  const WidgetSnapshot({
    required this.meetName,
    required this.lifterName,
    required this.out,
    required this.outLabel,
    required this.nextLabel,
    required this.waitLabel,
    required this.nowName,
    required this.nowLabel,
    required this.lights,
    required this.needLabel,
    required this.estimated,
    required this.updated,
  });

  final String meetName;
  final String lifterName;

  /// Lifters out, or -1 when the lifter is done.
  final int out;
  final String outLabel;

  /// e.g. "Deadlift 2 · 182.5 kg"
  final String nextLabel;

  /// e.g. "~3 min"
  final String waitLabel;
  final String nowName;

  /// e.g. "Deadlift 1 · 190 kg"
  final String nowLabel;

  /// Three characters for left/head/right: W white, R red, - pending.
  final String lights;
  final String needLabel;
  final bool estimated;
  final DateTime updated;

  Map<String, Object> toMap() => {
        'meet_name': meetName,
        'lifter_name': lifterName,
        'lifters_out': out,
        'out_label': outLabel,
        'next_label': nextLabel,
        'wait_label': waitLabel,
        'now_name': nowName,
        'now_label': nowLabel,
        'lights': lights,
        'need_label': needLabel,
        'estimated': estimated,
        'updated': updated.toIso8601String(),
      };

  /// One-line text for notifications.
  String get headline => out < 0
      ? tr('{0} is done', [lifterName])
      : '$lifterName · ${estimated && out > 2 ? '~' : ''}$outLabel';

  String get body => [
        if (nextLabel.isNotEmpty) tr('Next: {0}', [nextLabel]),
        if (nowName.isNotEmpty) tr('Now: {0} {1}', [nowName, nowLabel]),
        if (needLabel.isNotEmpty) needLabel,
      ].join('\n');

  static WidgetSnapshot? fromController(MeetController c) {
    final meet = c.meet;
    final me = c.primary;
    if (meet == null || me == null) return null;
    final order = c.orderFor(me.platformId);
    final out = order.liftersOut(me.id);
    final next = order.nextFor(me.id);
    final now = order.current;
    final platform = meet.platform(me.platformId);
    final nowAttempt = meet.attemptFor(now?.ref);

    // Live lights while refs are deciding, else the last result.
    final refs = (platform?.liveRefs.isNotEmpty ?? false) && platform!.current == now?.ref
        ? platform.liveRefs
        : (nowAttempt?.decisions ?? const <RefPosition, RefDecision>{});
    final lights = RefPosition.values.map((p) {
      final g = refs[p]?.good;
      return g == null ? '-' : (g ? 'W' : 'R');
    }).join();

    var need = '';
    final rivals = c.rivalNeeds;
    if (rivals.isNotEmpty) {
      final r = rivals.first;
      need = r.need.reached
          ? tr('Ahead of {0}', [r.rival.firstName])
          : tr('Needs {0} {1} to pass {2}', [fmtW(meet, r.need.remaining), tr(r.need.remainingLabel), r.rival.firstName]);
    } else {
      final q = c.qtNeed(me);
      if (q != null) {
        need = q.reached
            ? tr('QT hit ({0})', [fmtW(meet, q.target)])
            : tr('QT {0}: needs {1} {2}', [fmtW(meet, q.target), fmtW(meet, q.remaining), tr(q.remainingLabel)]);
      }
    }

    return WidgetSnapshot(
      meetName: meet.name,
      lifterName: me.shortName,
      out: out ?? -1,
      outLabel: LiftingOrder.outLabel(out),
      nextLabel: next == null
          ? tr('Total {0}', [fmtW(meet, Scoring.total(me))])
          : '${next.label} · ${next.weight == null ? tr('TBD') : fmtW(meet, next.weight!)}',
      waitLabel: out == null || out == 0
          ? ''
          : tr('~{0} min', [LiftingOrder.estimateWait(out).inMinutes]),
      nowName: now?.lifter.shortName ?? '',
      nowLabel: now == null
          ? ''
          : '${now.label} · ${now.weight == null ? tr('TBD') : fmtW(meet, now.weight!)}',
      lights: lights,
      needLabel: need,
      estimated: order.isEstimate(me.id),
      updated: DateTime.now(),
    );
  }
}
