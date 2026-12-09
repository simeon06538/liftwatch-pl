import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../engine/forecast.dart';
import '../engine/head_to_head.dart';
import '../engine/lifting_order.dart';
import '../engine/scoring.dart';
import '../models/card_rules.dart';
import '../models/meet_models.dart';
import '../state/meet_controller.dart';
import '../state/app_settings.dart';
import 'app.dart';
import 'format.dart';
import 'theme.dart';
import 'widgets.dart';

import '../l10n/l10n.dart';

/// Opens the head-to-head tool. [meId] defaults to the followed lifter and
/// [themId] to the closest rival in their class.
void showCompareSheet(BuildContext context, {String? meId, String? themId, CompareMode? mode}) {
  Haptic.tap();
  final c = MeetScope.read(context);
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => MeetScope(
      controller: c,
      child: CompareSheet(meId: meId, themId: themId, mode: mode),
    ),
  );
}

/// The lifter closest to [me]'s declared total in their class, preferring
/// lifters on the watchlist.
Lifter? defaultOpponent(MeetController c, Lifter me) {
  final meet = c.meet!;
  final mine = Scoring.projected(me);
  final pool = meet.lifters.values
      .where((l) => l.id != me.id && Scoring.groupKey(l) == Scoring.groupKey(me) && Scoring.projected(l) > 0)
      .toList();
  final watched = pool.where((l) => c.watched.contains(l.id)).toList();
  final list = watched.isNotEmpty ? watched : pool;
  if (list.isEmpty) {
    final others = c.watchedLifters.where((l) => l.id != me.id).toList();
    return others.isEmpty ? null : others.first;
  }
  list.sort((a, b) => (Scoring.projected(a) - mine).abs().compareTo((Scoring.projected(b) - mine).abs()));
  return list.first;
}

class CompareSheet extends StatefulWidget {
  const CompareSheet({super.key, this.meId, this.themId, this.mode});
  final String? meId;
  final String? themId;
  final CompareMode? mode;

  @override
  State<CompareSheet> createState() => _CompareSheetState();
}

class _CompareSheetState extends State<CompareSheet> {
  late String? _me = widget.meId;
  late String? _them = widget.themId;
  late CompareMode? _mode = widget.mode;

  /// Picked by the user; until then Declared, or Forecast when they have
  /// declared nothing yet (before the meet).
  Scenario? _scenario;

  /// Weight dialled into the what-if stepper; null = suggested weight.
  double? _call;

  Future<void> _pick({required bool mine}) async {
    final c = MeetScope.read(context);
    final near = c.meet?.lifter(mine ? _them : _me);
    final id = await pickLifter(
      context,
      c,
      title: mine ? tr('Your lifter') : tr('Compare against'),
      near: near,
      exclude: mine ? _them : _me,
    );
    if (id == null || !mounted) return;
    setState(() {
      if (mine) {
        _me = id;
      } else {
        _them = id;
      }
      _call = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = MeetScope.of(context);
    final meet = c.meet;
    if (meet == null) return const SizedBox(height: 200);
    final me = meet.lifter(_me ?? c.primaryId);
    final them = me == null ? null : (meet.lifter(_them) ?? defaultOpponent(c, me));

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.93,
      minChildSize: 0.5,
      maxChildSize: 0.96,
      builder: (context, scroll) {
        if (me == null || them == null) {
          return ListView(
            controller: scroll,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
            children: [
              Text(tr('Head to head'), style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
              const SizedBox(height: 12),
              Glass(
                child: Column(
                  children: [
                    Text(
                      me == null ? tr('Pick the lifter you are handling.') : tr('Pick who to compare against.'),
                      style: TextStyle(color: LW.text2),
                    ),
                    const SizedBox(height: 10),
                    FilledButton.icon(
                      onPressed: () => _pick(mine: me == null),
                      icon: const Icon(Icons.person_search_rounded),
                      label: Text(tr('Choose lifter')),
                    ),
                  ],
                ),
              ),
            ],
          );
        }
        final mode = _mode ?? (Scoring.groupKey(me) == Scoring.groupKey(them) ? CompareMode.placing : CompareMode.bestLifter);
        final h = HeadToHead.of(meet, me, them, mode);
        final scenario = _scenario ?? (them.attempts.values.any((l) => l.any((a) => a.declared)) ? Scenario.declared : Scenario.forecast);
        final target = h.scenario(scenario);
        final next = c.nextFor(me);
        return ListView(
          controller: scroll,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 40),
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(tr('Head to head'), style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
                ),
                Text(
                  meet.source == MeetSource.liftingCast ? tr('LIVE') : meet.source.name.toUpperCase(),
                  style: TextStyle(color: LW.text3, fontSize: 10.5, fontWeight: FontWeight.w800, letterSpacing: 1.2),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _Side(lifter: me, mine: true, onTap: () => _pick(mine: true)),
                ),
                SizedBox(
                  width: 40,
                  child: IconButton(
                    tooltip: tr('Swap'),
                    onPressed: () => setState(() {
                      _me = them.id;
                      _them = me.id;
                      _call = null;
                    }),
                    icon: const Icon(Icons.swap_horiz_rounded),
                  ),
                ),
                Expanded(
                  child: _Side(lifter: them, mine: false, onTap: () => _pick(mine: false)),
                ),
              ],
            ),
            const SizedBox(height: 10),
            SegmentedButton<CompareMode>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(
                  value: CompareMode.placing,
                  label: Text(tr('Placing · total')),
                  icon: Icon(Icons.leaderboard_rounded, size: 18),
                ),
                ButtonSegment(
                  value: CompareMode.bestLifter,
                  label: Text(tr('Best Lifter · {0}', [meet.scoring.label])),
                  icon: const Icon(Icons.military_tech_rounded, size: 18),
                ),
              ],
              selected: {mode},
              onSelectionChanged: (s) => setState(() {
                _mode = s.first;
                _call = null;
              }),
            ),
            if (mode == CompareMode.placing && !h.sameClass)
              Padding(
                padding: EdgeInsets.only(top: 6, left: 4),
                child: Text(
                  tr('Different classes: a total only decides placing within a class.'),
                  style: TextStyle(color: LW.text3, fontSize: 11.5),
                ),
              ),
            if (mode == CompareMode.bestLifter && (!Scoring.canScore(meet, me) || !Scoring.canScore(meet, them)))
              Padding(
                padding: const EdgeInsets.only(top: 6, left: 4),
                child: Text(
                  meet.scoring == ScoringFormula.recordPct
                      ? tr('No class or world record known yet, so % of WR cannot be compared.')
                      : tr('No bodyweight recorded yet, so {0} cannot be compared.', [meet.scoring.label]),
                  style: TextStyle(color: LW.yellow, fontSize: 11.5),
                ),
              )
            else if (mode == CompareMode.bestLifter && (Scoring.bodyweightIsEstimate(meet, me) || Scoring.bodyweightIsEstimate(meet, them)))
              Padding(
                padding: EdgeInsets.only(top: 6, left: 4),
                child: Text(
                  tr('Before weigh-ins: bodyweight from their latest OpenPowerlifting meet.'),
                  style: TextStyle(color: LW.text3, fontSize: 11.5),
                ),
              ),
            const SizedBox(height: 8),
            _OrderLine(me: me, them: them),
            const SizedBox(height: 10),
            _Hero(h: h, target: target, next: next),
            SectionTitle(tr('If they finish with…')),
            for (final s in h.scenarios)
              _ScenarioRow(
                h: h,
                s: s,
                selected: s.scenario == scenario,
                onTap: () => setState(() {
                  _scenario = s.scenario;
                  _call = null;
                }),
              ),
            SectionTitle(tr('What if I call…')),
            _WhatIf(h: h, next: next, target: target, call: _call, onCall: (w) => setState(() => _call = w)),
            const SizedBox(height: 12),
            Text(
              [
                if (mode == CompareMode.placing)
                  tr('Placing: higher total wins; a tied total goes to the lighter lifter.')
                else
                  tr('Best Lifter: higher score wins ({0}).', [meet.scoring.explain]),
                tr('Forecast and Max use declared attempts, then this meet\'s make rates and usual jumps for attempts not declared yet.'),
              ].join(' '),
              style: TextStyle(color: LW.text3, fontSize: 11.5),
            ),
            // Tie-breaks and attempt changes here are the IPF rules; say so
            // where the meet's federation may judge differently.
            if (!CardRules.usesIpfCards(meet.federation)) ...[
              const SizedBox(height: 6),
              Text(
                meet.federation.isEmpty
                    ? tr('Tie-breaks and attempt changes here follow the IPF rules; this meet\'s federation is not known.')
                    : tr('{0} may use different rules: tie-breaks and attempt changes here follow the IPF rules.', [meet.federation]),
                style: TextStyle(color: LW.yellow, fontSize: 11.5, fontWeight: FontWeight.w700),
              ),
            ],
          ],
        );
      },
    );
  }
}

class _Side extends StatelessWidget {
  const _Side({required this.lifter, required this.mine, required this.onTap});
  final Lifter lifter;
  final bool mine;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = MeetScope.of(context);
    final meet = c.meet;
    if (meet == null) return const SizedBox.shrink();
    final next = c.nextFor(lifter);
    final total = Scoring.total(lifter);
    return GestureDetector(
      onTap: onTap,
      child: Glass(
        tint: mine ? LW.accent : LW.red,
        padding: const EdgeInsets.all(10),
        radius: 16,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                LifterAvatar(lifter: lifter, size: 30, watched: c.watched.contains(lifter.id)),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    mine ? tr('YOU') : tr('THEM'),
                    style: TextStyle(color: mine ? LW.accent2 : LW.red, fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: 1.2),
                  ),
                ),
                Icon(Icons.unfold_more_rounded, size: 16, color: LW.text3),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              lifter.shortName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15),
            ),
            Text(
              [
                if (lifter.weightClass.isNotEmpty) tr('{0} kg', [lifter.weightClass]),
                if (lifter.bodyweight != null) tr('bw {0}', [fmtNum(lifter.bodyweight!)]),
              ].join(' · '),
              maxLines: 1,
              style: TextStyle(color: LW.text3, fontSize: 11),
            ),
            const SizedBox(height: 6),
            Text(
              total > 0 ? fmtW(meet, total) : (Scoring.isBombedOut(lifter) ? tr('Bombed out') : '—'),
              style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17, fontFeatures: LW.tabular),
            ),
            Text(
              next == null
                  ? tr('Finished')
                  : '${next.lift.short}${next.round} ${next.weight == null ? tr('TBD') : fmtNum(next.weight!)}${next.estimated ? '?' : ''} · ${outText(c.liftersOut(lifter), estimated: c.orderFor(lifter.platformId).isEstimate(lifter.id))}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: LW.text2, fontSize: 11.5),
            ),
          ],
        ),
      ),
    );
  }
}

/// Who takes the platform first, which decides who can react to whom.
class _OrderLine extends StatelessWidget {
  const _OrderLine({required this.me, required this.them});
  final Lifter me;
  final Lifter them;

  @override
  Widget build(BuildContext context) {
    final c = MeetScope.of(context);
    final a = c.liftersOut(me);
    final b = c.liftersOut(them);
    final String text;
    var icon = Icons.schedule_rounded;
    if (b == null && a == null) {
      text = tr('Both finished: these totals are final.');
      icon = Icons.flag_rounded;
    } else if (b == null) {
      text = tr('They are finished: their total is final, so call exactly what beats it.');
      icon = Icons.flag_rounded;
    } else if (a == null) {
      text = tr('You are finished; they still have attempts left.');
    } else if (me.platformId != them.platformId) {
      text = tr('Different platforms: you are {0}, they are {1} on theirs.', [outText(a), outText(b)]);
    } else if (a < b) {
      text = tr('You lift first ({0} vs {1}): they will see your result before they go.', [outText(a), outText(b)]);
      icon = Icons.looks_one_rounded;
    } else {
      text = tr('They lift first ({0} vs {1}): you will see their result before you go.', [outText(b), outText(a)]);
      icon = Icons.visibility_rounded;
    }
    return Row(
      children: [
        Icon(icon, size: 18, color: LW.accent2),
        const SizedBox(width: 8),
        Expanded(
          child: Text(text, style: TextStyle(color: LW.text2, fontSize: 12.5)),
        ),
      ],
    );
  }
}

/// The one number a handler needs: what to take to beat them.
class _Hero extends StatelessWidget {
  const _Hero({required this.h, required this.target, required this.next});
  final HeadToHead h;
  final ScenarioTarget target;
  final QueueEntry? next;

  @override
  Widget build(BuildContext context) {
    final meet = h.meet;
    final me = h.me;
    final n = target.need;
    final bl = h.mode == CompareMode.bestLifter;
    final theirs = bl ? '${meet.scoring.format(target.theirScore)} (${fmtW(meet, target.theirTotal)})' : fmtW(meet, target.theirTotal);

    String headline;
    String unit = '';
    Color color;
    final lines = <String>[];
    if (h.noTotalYet(target)) {
      headline = tr('NO TOTAL');
      color = LW.text2;
      lines.add(tr('They have not made an attempt on every lift yet. Pick Declared or Forecast.'));
    } else if (target.theirTotal <= 0) {
      headline = tr('AHEAD');
      color = LW.good;
      lines.add(tr('They bomb out in this case: any total beats them.'));
    } else if (n.reached) {
      headline = tr('AHEAD');
      color = LW.good;
      lines.add(tr('Your {0} already beats their {1}.', [fmtW(meet, Scoring.total(me)), theirs]));
    } else if (n.remainingLabel.isEmpty) {
      headline = tr('BEHIND');
      color = LW.red;
      lines.add(tr('Your meet is over: {0} short of {1}.', [fmtW(meet, target.target - Scoring.total(me)), theirs]));
    } else {
      headline = fmtNum(n.remaining);
      unit = '${meet.unitLabel} ${tr(n.remainingLabel)}';
      color = LW.yellow;
      lines.add(
        '${tr('Beats their {0}, {1}', [theirs, target.scenario.explain])}'
        '${bl
            ? ''
            : h.tieWins
            ? ' · ${tr('a tie goes to you (lighter)')}'
            : ' · ${tr('they win a tie')}'}.',
      );
      final add = target.target - Scoring.total(me);
      if (n.remainingLabel == 'deadlift') {
        final best = Scoring.best(me, Lift.deadlift);
        if (best > 0) lines.add(tr('+{0} on your total (best deadlift {1})', [fmtNum(add), fmtNum(best)]));
        final nx = next;
        if (nx != null && nx.lift == Lift.deadlift && nx.weight != null && !nx.estimated) {
          final delta = n.remaining - nx.weight!;
          lines.add(
            delta <= 0
                ? '${tr('Your declared D{0} {1} is enough', [nx.round, fmtNum(nx.weight!)])}${delta < 0 ? ' (${tr('{0} spare', [fmtNum(-delta)])})' : ''}.'
                : tr('Your declared D{0} {1} is {2} short: raise it.', [nx.round, fmtNum(nx.weight!), fmtNum(delta)]),
          );
        }
        final base = best > 0 ? best : (nx?.weight ?? 0);
        if (base > 0 && n.remaining > base * 1.08) {
          lines.add((best > 0
            ? tr('Big jump: {0}% over your best.', [((n.remaining / base - 1) * 100).round()])
            : tr('Big jump: {0}% over your opener.', [((n.remaining / base - 1) * 100).round()])));
        }
      } else {
        final bench = h.benchWithForecastDeadlift(n);
        if (bench != null) {
          lines.add(tr('≈ {0} bench if your deadlift lands at the forecast {1}.', [fmtNum(bench), fmtNum(h.myForecastDeadlift)]));
        }
      }
    }
    final nx = next;
    if (nx != null) {
      final model = Forecast.of(meet).model;
      final rate = (model.make(nx.lift, nx.round) * 100).round();
      lines.add(
        '${nx.round == 1 ? tr('This meet: {0}% of opening {1} attempts are good', [rate, nx.lift.label.toLowerCase()]) : nx.round == 2 ? tr('This meet: {0}% of second {1} attempts are good', [rate, nx.lift.label.toLowerCase()]) : tr('This meet: {0}% of third {1} attempts are good', [rate, nx.lift.label.toLowerCase()])}'
        '${model.samples(nx.lift, nx.round) > 0 ? ' (${tr('{0} taken', [model.samples(nx.lift, nx.round)])})' : ''}.',
      );
    }

    return Glass(
      tint: color,
      borderColor: color.withValues(alpha: 0.5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${target.scenario.label.toUpperCase()} · ${bl ? tr('TO OUT-SCORE') : tr('TO BEAT')} ${h.them.shortName.toUpperCase()}',
            style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 1.2),
          ),
          const SizedBox(height: 2),
          Text.rich(
            TextSpan(
              children: [
                if (unit.isNotEmpty)
                  TextSpan(
                    text: tr('NEED '),
                    style: TextStyle(color: LW.text2, fontSize: 16, fontWeight: FontWeight.w900),
                  ),
                TextSpan(
                  text: headline,
                  style: TextStyle(color: color, fontSize: 52, fontWeight: FontWeight.w900, height: 1.05, fontFeatures: LW.tabular),
                ),
                if (unit.isNotEmpty)
                  TextSpan(
                    text: '  $unit',
                    style: TextStyle(color: LW.text, fontSize: 16, fontWeight: FontWeight.w800),
                  ),
              ],
            ),
          ).animate(key: ValueKey('$headline$unit')).fadeIn(duration: 200.ms),
          if (n.remainingLabel.isNotEmpty && !n.reached && target.theirTotal > 0)
            Text(
              tr('= {0} total', [fmtW(meet, target.target)]),
              style: TextStyle(color: LW.text2, fontWeight: FontWeight.w700),
            ),
          const SizedBox(height: 6),
          for (final l in lines)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(l, style: TextStyle(color: LW.text2, fontSize: 12.5)),
            ),
        ],
      ),
    );
  }
}

class _ScenarioRow extends StatelessWidget {
  const _ScenarioRow({required this.h, required this.s, required this.selected, required this.onTap});
  final HeadToHead h;
  final ScenarioTarget s;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final meet = h.meet;
    final n = s.need;
    final (String text, Color color) = h.noTotalYet(s)
        ? (tr('no total yet'), LW.text3)
        : s.theirTotal <= 0 || n.reached
        ? (tr('Ahead'), LW.good)
        : n.remainingLabel.isEmpty
        ? (tr('Behind'), LW.red)
        : ('${fmtNum(n.remaining)} ${_short(n.remainingLabel)}', LW.yellow);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: GestureDetector(
        onTap: onTap,
        child: Glass(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          radius: 14,
          tint: selected ? LW.accent : null,
          borderColor: selected ? LW.accent2.withValues(alpha: 0.6) : null,
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(s.scenario.label, style: const TextStyle(fontWeight: FontWeight.w900)),
                    Text(s.scenario.explain, style: TextStyle(color: LW.text3, fontSize: 11)),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    s.theirTotal > 0 ? fmtW(meet, s.theirTotal) : (h.noTotalYet(s) ? '—' : tr('Bomb')),
                    style: const TextStyle(fontWeight: FontWeight.w800, fontFeatures: LW.tabular),
                  ),
                  if (h.mode == CompareMode.bestLifter && s.theirTotal > 0)
                    Text(meet.scoring.format(s.theirScore), style: TextStyle(color: LW.text3, fontSize: 11)),
                ],
              ),
              const SizedBox(width: 12),
              SizedBox(
                width: 92,
                child: Text(
                  text,
                  textAlign: TextAlign.right,
                  style: TextStyle(color: color, fontWeight: FontWeight.w900, fontSize: 15, fontFeatures: LW.tabular),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _short(String label) => switch (label) {
    'deadlift' => tr('DL'),
    'bench + deadlift' => tr('B+D'),
    _ => tr('total'),
  };
}

/// Dial a weight for the next attempt and see the verdict against each
/// scenario at once.
class _WhatIf extends StatelessWidget {
  const _WhatIf({required this.h, required this.next, required this.target, required this.call, required this.onCall});
  final HeadToHead h;
  final QueueEntry? next;
  final ScenarioTarget target;
  final double? call;
  final ValueChanged<double> onCall;

  @override
  Widget build(BuildContext context) {
    final meet = h.meet;
    final me = h.me;
    final lift = next?.lift ?? Scoring.currentLift(me);
    if (lift == null) {
      final total = Scoring.total(me);
      return Glass(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr('Your total is final: {0}', [fmtW(meet, total)]), style: const TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            _Verdicts(h: h, myTotal: total),
          ],
        ),
      );
    }
    final round = next?.round ?? 1;
    final step = h.step;
    final declared = next?.weight;
    final n = target.need;
    final needed = n.remainingLabel == 'deadlift' && !n.reached && n.remaining > 0 ? n.remaining : null;
    final w = call ?? needed ?? declared ?? Scoring.best(me, lift);
    final total = h.myTotalIf(lift, w);
    final later = Lift.values.where((x) => x.index > lift.index).toList();

    Widget stepBtn(IconData icon, double delta) => SizedBox(
      width: 52,
      height: 52,
      child: IconButton.filledTonal(onPressed: w + delta <= 0 ? null : () => onCall(w + delta), icon: Icon(icon)),
    );

    return Glass(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              stepBtn(Icons.remove_rounded, -step),
              Expanded(
                child: Column(
                  children: [
                    Text(
                      '${lift.label} $round',
                      style: TextStyle(color: LW.text2, fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                    Text(
                      '${fmtNum(w)} ${meet.unitLabel}',
                      style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w900, fontFeatures: LW.tabular),
                    ),
                  ],
                ),
              ),
              stepBtn(Icons.add_rounded, step),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            children: [
              if (declared != null)
                ActionChip(label: Text('${next!.estimated ? tr('Est.') : tr('Declared')} ${fmtNum(declared)}'), onPressed: () => onCall(declared)),
              if (needed != null) ActionChip(label: Text(tr('Needed {0}', [fmtNum(needed)])), onPressed: () => onCall(needed)),
              ActionChip(label: Text('+${fmtNum(step * 2)}'), onPressed: () => onCall(w + step * 2)),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '${tr('If it\'s good: total {0}', [fmtW(meet, total)])}'
            '${later.isEmpty ? '' : ' (${tr('{0} at your forecast', [later.map((x) => x.label.toLowerCase()).join(' + ')])})'}'
            '${h.mode == CompareMode.bestLifter ? ' · ${meet.scoring.format(Scoring.points(meet, me, total))}' : ''}',
            style: TextStyle(color: LW.text2, fontSize: 12.5),
          ),
          const SizedBox(height: 8),
          _Verdicts(h: h, myTotal: total),
          if (next != null && lift == Lift.deadlift && round == 3)
            Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                tr('3rd deadlift: the weight can be changed twice before you are called.'),
                style: TextStyle(color: LW.text3, fontSize: 11.5),
              ),
            )
          else if (next != null && round > 1)
            Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                tr('Next attempts are due within 1 minute of the last decision.'),
                style: TextStyle(color: LW.text3, fontSize: 11.5),
              ),
            ),
        ],
      ),
    );
  }
}

class _Verdicts extends StatelessWidget {
  const _Verdicts({required this.h, required this.myTotal});
  final HeadToHead h;
  final double myTotal;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (final s in h.scenarios)
          Expanded(
            child: Builder(
              builder: (context) {
                final v = h.verdict(myTotal, s);
                final none = h.noTotalYet(s);
                final color = none
                    ? LW.text3
                    : v.wins
                    ? LW.good
                    : (v == Verdict.tieLoses ? LW.yellow : LW.red);
                return Container(
                  margin: const EdgeInsets.symmetric(horizontal: 2),
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: color.withValues(alpha: 0.5)),
                  ),
                  child: Column(
                    children: [
                      Text(
                        s.scenario.label,
                        style: TextStyle(color: LW.text2, fontSize: 10.5, fontWeight: FontWeight.w700),
                      ),
                      Text(
                        none ? '—' : v.label,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: color,
                          fontWeight: FontWeight.w900,
                          fontSize: v == Verdict.win || v == Verdict.lose ? 14 : 10.5,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
      ],
    );
  }
}



/// Bottom sheet to choose a lifter. Lifters in [near]'s class come first,
/// closest total first.
Future<String?> pickLifter(BuildContext context, MeetController c, {required String title, Lifter? near, String? exclude}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => MeetScope(
      controller: c,
      child: _LifterChooser(title: title, near: near, exclude: exclude),
    ),
  );
}

class _LifterChooser extends StatefulWidget {
  const _LifterChooser({required this.title, this.near, this.exclude});
  final String title;
  final Lifter? near;
  final String? exclude;

  @override
  State<_LifterChooser> createState() => _LifterChooserState();
}

class _LifterChooserState extends State<_LifterChooser> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final c = MeetScope.of(context);
    final meet = c.meet;
    if (meet == null) return const SizedBox.shrink();
    final near = widget.near;
    final ref = near == null ? 0.0 : Scoring.projected(near);
    final list =
        meet.lifters.values
            .where((l) => l.id != widget.exclude)
            .where((l) => _q.isEmpty || '${l.name} ${l.team}'.toLowerCase().contains(_q))
            .toList()
          ..sort((a, b) {
            if (near != null) {
              final sa = Scoring.groupKey(a) == Scoring.groupKey(near) ? 0 : 1;
              final sb = Scoring.groupKey(b) == Scoring.groupKey(near) ? 0 : 1;
              if (sa != sb) return sa - sb;
              return (Scoring.projected(a) - ref).abs().compareTo((Scoring.projected(b) - ref).abs());
            }
            final wa = c.watched.contains(a.id) ? 0 : 1;
            final wb = c.watched.contains(b.id) ? 0 : 1;
            return wa != wb ? wa - wb : a.name.compareTo(b.name);
          });
    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.8,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Row(
              children: [
                Text(widget.title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
                const Spacer(),
                if (near != null) Text(tr('Same class first'), style: TextStyle(color: LW.text3, fontSize: 11.5)),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              decoration: InputDecoration(
                prefixIcon: Icon(Icons.search_rounded),
                hintText: tr('Search lifters or teams'),
                border: OutlineInputBorder(),
                isDense: true,
              ),
              onChanged: (v) => setState(() => _q = v.trim().toLowerCase()),
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: list.length,
              itemBuilder: (context, i) {
                final l = list[i];
                final p = Scoring.projected(l);
                return ListTile(
                  leading: LifterAvatar(lifter: l, size: 34, watched: c.watched.contains(l.id)),
                  title: Text(l.name),
                  subtitle: Text(
                    '${l.team.isEmpty ? tr('Unattached') : l.team} · ${l.gender} ${l.weightClass} · ${p > 0 ? tr('up to {0}', [fmtW(meet, p)]) : tr('no total yet')}',
                  ),
                  onTap: () => Navigator.of(context).pop(l.id),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
