import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../data/openpowerlifting_client.dart';
import '../engine/forecast.dart';
import '../engine/scoring.dart';
import '../engine/scoring_checks.dart';
import '../models/card_rules.dart';
import '../models/meet_models.dart';
import '../state/meet_controller.dart';
import 'app.dart';
import 'compare_sheet.dart';
import 'format.dart';
import 'theme.dart';
import 'widgets.dart';

final _opl = OpenPowerliftingClient();

void showLifterSheet(BuildContext context, MeetController c, Lifter lifter) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => MeetScope(controller: c, child: _LifterSheet(lifterId: lifter.id)),
  );
}

class _LifterSheet extends StatelessWidget {
  const _LifterSheet({required this.lifterId});
  final String lifterId;

  @override
  Widget build(BuildContext context) {
    final c = MeetScope.of(context);
    final meet = c.meet;
    final l = meet?.lifter(lifterId);
    if (meet == null || l == null) return const SizedBox(height: 200);
    final out = c.liftersOut(l);
    final watched = c.watched.contains(l.id);
    final qt = c.qtNeed(l);
    final total = Scoring.total(l);

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.82,
      maxChildSize: 0.95,
      builder: (context, scroll) => ListView(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
        children: [
          Row(
            children: [
              LifterAvatar(lifter: l, size: 52, watched: watched),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l.name, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w900)),
                    Text(l.team.isEmpty ? 'Unattached' : l.team, style: const TextStyle(color: LW.text2)),
                  ],
                ),
              ),
              OutBadge(out: out, estimated: c.orderFor(l.platformId).isEstimate(l.id), session: c.laterSession(l)?.label),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final t in [
                l.division,
                l.equipment,
                if (l.weightClass.isNotEmpty) '${l.weightClass} kg class',
                if (l.bodyweight != null) 'BW ${fmtW(meet, l.bodyweight!)}',
                'Lot ${l.lot}',
                'Session ${l.session} · Flight ${l.flight}',
              ])
                Chip(label: Text(t), visualDensity: VisualDensity.compact),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: () => c.toggleWatch(l.id),
                  icon: Icon(watched ? Icons.star_rounded : Icons.star_outline_rounded),
                  label: Text(watched ? 'Watching' : 'Watch'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: c.primaryId == l.id ? null : () => c.setPrimary(l.id),
                  icon: const Icon(Icons.person_pin_rounded),
                  label: Text(c.primaryId == l.id ? 'My lifter' : 'Make my lifter'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: () => c.primaryId == null || c.primaryId == l.id
                  ? showCompareSheet(context, meId: l.id)
                  : showCompareSheet(context, meId: c.primaryId, themId: l.id),
              icon: const Icon(Icons.compare_arrows_rounded),
              label: Text(c.primaryId == null || c.primaryId == l.id
                  ? 'Compare head to head'
                  : 'Compare with ${c.primary?.shortName ?? 'my lifter'}'),
            ),
          ),
          const SectionTitle('Attempts'),
          for (final lift in Lift.values)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Glass(
                padding: const EdgeInsets.all(12),
                radius: 16,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        SizedBox(width: 76, child: Text(lift.label, style: const TextStyle(fontWeight: FontWeight.w800))),
                        for (var n = 1; n <= 3; n++)
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 3),
                              child: AttemptCell(attempt: l.attempt(lift, n)),
                            ),
                          ),
                        SizedBox(
                          width: 52,
                          child: Text(
                            Scoring.best(l, lift) > 0 ? fmtNum(Scoring.best(l, lift)) : '–',
                            textAlign: TextAlign.right,
                            style: const TextStyle(fontWeight: FontWeight.w900, fontFeatures: LW.tabular),
                          ),
                        ),
                      ],
                    ),
                    for (final a in l.attemptsFor(lift).where((a) => a.done && (a.cards.isNotEmpty || a.juryOverride)))
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Row(
                          children: [
                            Text('${lift.short}${a.number}  ', style: const TextStyle(color: LW.text3, fontSize: 12)),
                            for (final card in a.cards) CardChip(card: card, width: 9, height: 12),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                a.juryOverride
                                    ? 'Jury overturned the decision'
                                    : a.cards.map((x) => CardRules.headline(lift, x)).join(' · '),
                                style: const TextStyle(color: LW.text2, fontSize: 12),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          _AttemptChart(lifter: l),
          const SizedBox(height: 8),
          Glass(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                _Num('Total', total > 0 ? fmtW(meet, total) : '–'),
                _Num('If all good', fmtW(meet, Scoring.projected(l))),
                _Num(
                  meet.scoring.label,
                  Scoring.hasFullTotal(l) ? Scoring.points(meet, l, total).toStringAsFixed(1) : '–',
                ),
              ],
            ),
          ),
          _ForecastPanel(lifter: l),
          for (final i in ScoringChecks.forLifter(meet, l))
            Padding(
              padding: const EdgeInsets.only(top: 6, left: 4),
              child: Text('${i.level == IssueLevel.warning ? '⚠' : 'ⓘ'} ${i.text}',
                  style: TextStyle(color: i.level == IssueLevel.warning ? LW.yellow : LW.text3, fontSize: 12.5)),
            ),
          if (meet.scouting[l.id] case final s?) _ScoutPanel(meet: meet, lifter: l, scout: s),
          if (qt != null) ...[
            const SectionTitle('Qualifying total'),
            Glass(
              padding: const EdgeInsets.all(14),
              child: Text(
                qt.reached
                    ? '${c.qtTarget.meet}: qualified (${fmtW(meet, qt.target)})'
                    : qt.remainingLabel.isEmpty
                        ? '${c.qtTarget.meet}: QT ${fmtW(meet, qt.target)} not reached'
                        : '${c.qtTarget.meet}: QT ${fmtW(meet, qt.target)} → needs ${fmtW(meet, qt.remaining)} ${qt.remainingLabel}',
                style: TextStyle(color: qt.reached ? LW.good : LW.yellow, fontWeight: FontWeight.w700),
              ),
            ),
          ],
          const SectionTitle('OpenPowerlifting'),
          _OplSection(lifter: l),
        ],
      ),
    );
  }
}

/// The lifter's OpenPowerlifting history as used before they have lifted.
class _ScoutPanel extends StatelessWidget {
  const _ScoutPanel({required this.meet, required this.lifter, required this.scout});
  final MeetState meet;
  final Lifter lifter;
  final ScoutLine scout;

  @override
  Widget build(BuildContext context) {
    final s = scout;
    String kg(double? v) => v == null ? '—' : '${fmtNum(v)} kg';
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Glass(
        tint: LW.accent2,
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'SCOUTED · ${s.recent ? 'LAST 2 YEARS' : 'OLDER RESULTS'} · ${s.meets} MEETS',
              style: const TextStyle(color: LW.accent2, fontSize: 10.5, fontWeight: FontWeight.w900, letterSpacing: 1.2),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                _Num('Squat', kg(s.squat)),
                _Num('Bench', kg(s.bench)),
                _Num('Deadlift', kg(s.deadlift)),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              [
                if (s.total != null) 'Best total ${kg(s.total)}${s.totalMeet.isEmpty ? '' : ' at ${s.totalMeet} (${s.totalDate})'}',
                if (s.lastMeet.isNotEmpty) 'Latest: ${s.lastMeet} (${s.lastDate})${s.weightClass.isEmpty ? '' : ', class ${s.weightClass}'}'
                    '${s.bodyweight == null ? '' : ', bw ${fmtNum(s.bodyweight!)}'}',
                if (s.namesakes > 0)
                  '${s.namesakes + 1} lifters named ${s.oplName} have competed in the last three years. This is the one '
                      'with the latest meet; if it is the wrong person, look the right one up below and use them instead.',
                if (lifter.attempt(Lift.squat, 1)?.declared != true)
                  'Openers are estimated at ${(Scoring.openerShare * 100).round()}% of these bests until declared.',
              ].join('\n'),
              style: const TextStyle(color: LW.text2, fontSize: 12.5),
            ),
            SelectableText(s.profileUrl, style: const TextStyle(color: LW.text3, fontSize: 11)),
          ],
        ),
      ),
    );
  }
}

/// Forecast total, range, bomb risk and Best Lifter chance.
class _ForecastPanel extends StatelessWidget {
  const _ForecastPanel({required this.lifter});
  final Lifter lifter;

  @override
  Widget build(BuildContext context) {
    final meet = MeetScope.of(context).meet!;
    final f = Forecast.of(meet);
    final fc = f.lifter(lifter);
    if (!fc.hasData || fc.finished) return const SizedBox.shrink();
    final step = meet.isKg ? 2.5 : 5.0;
    final expected = (fc.expected / step).round() * step;
    final race = f.race(f.filterFor(lifter));
    final e = race.entryFor(lifter.id);
    String pct(double p) => p > 0 && p < 0.01 ? '<1%' : '${(p * 100).round()}%';
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Glass(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                _Num('Forecast', fmtW(meet, expected)),
                _Num('Range', '${fmtNum(fc.floor)}–${fmtNum(fc.ceiling)}'),
                _Num('Bomb risk', pct(fc.bombChance)),
              ],
            ),
            if (e != null) ...[
              const SizedBox(height: 8),
              Text(
                'Best Lifter (${race.filter.title}): ${e.status.alive ? '${pct(e.winChance)} to win' : 'out of reach'} · '
                'forecast ${meet.scoring.format(fc.expectedScore)}',
                style: const TextStyle(color: LW.text2, fontSize: 12.5),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Attempt progression: S1–S3, B1–B3, D1–D3 with good (white),
/// no lift (red) and declared-but-not-taken (hollow) points.
class _AttemptChart extends StatelessWidget {
  const _AttemptChart({required this.lifter});
  final Lifter lifter;

  static const _colors = {Lift.squat: LW.accent2, Lift.bench: LW.accent, Lift.deadlift: LW.yellow};

  @override
  Widget build(BuildContext context) {
    final bars = <LineChartBarData>[];
    final attemptsAt = <double, Attempt>{};
    var minY = double.infinity;
    var maxY = 0.0;
    for (final lift in Lift.values) {
      final spots = <FlSpot>[];
      for (final a in lifter.attemptsFor(lift).where((a) => a.number <= 3 && a.declared)) {
        final x = (lift.index * 3 + a.number).toDouble();
        spots.add(FlSpot(x, a.weight!));
        attemptsAt[x] = a;
        minY = a.weight! < minY ? a.weight! : minY;
        maxY = a.weight! > maxY ? a.weight! : maxY;
      }
      if (spots.isEmpty) continue;
      bars.add(LineChartBarData(
        spots: spots,
        color: _colors[lift],
        barWidth: 2.5,
        dotData: FlDotData(
          getDotPainter: (spot, _, _, _) {
            final a = attemptsAt[spot.x];
            return switch (a?.result) {
              LiftResult.good => FlDotCirclePainter(radius: 5, color: LW.white, strokeWidth: 2, strokeColor: _colors[lift]!),
              LiftResult.bad => FlDotCirclePainter(radius: 5, color: LW.red, strokeWidth: 2, strokeColor: _colors[lift]!),
              _ => FlDotCirclePainter(radius: 4, color: LW.bg, strokeWidth: 2, strokeColor: _colors[lift]!),
            };
          },
        ),
      ));
    }
    if (bars.isEmpty) return const SizedBox.shrink();
    final pad = ((maxY - minY) * 0.12).clamp(5.0, 40.0);

    return Glass(
      padding: const EdgeInsets.fromLTRB(8, 14, 16, 6),
      child: SizedBox(
        height: 170,
        child: LineChart(
          LineChartData(
            minX: 0.6,
            maxX: 9.4,
            minY: (minY - pad).floorToDouble(),
            maxY: (maxY + pad).ceilToDouble(),
            lineBarsData: bars,
            borderData: FlBorderData(show: false),
            gridData: FlGridData(
              drawVerticalLine: false,
              getDrawingHorizontalLine: (_) => const FlLine(color: Color(0x14FFFFFF), strokeWidth: 1),
            ),
            lineTouchData: const LineTouchData(enabled: false),
            titlesData: FlTitlesData(
              topTitles: const AxisTitles(),
              rightTitles: const AxisTitles(),
              leftTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 36,
                  getTitlesWidget: (v, meta) => SideTitleWidget(
                    meta: meta,
                    child: Text(fmtNum(v), style: const TextStyle(color: LW.text3, fontSize: 10)),
                  ),
                ),
              ),
              bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  interval: 1,
                  reservedSize: 22,
                  getTitlesWidget: (v, meta) {
                    final i = v.round();
                    if (i < 1 || i > 9 || (v - i).abs() > 0.01) return const SizedBox.shrink();
                    final lift = Lift.values[(i - 1) ~/ 3];
                    return SideTitleWidget(
                      meta: meta,
                      child: Text('${lift.short}${(i - 1) % 3 + 1}',
                          style: TextStyle(color: _colors[lift], fontSize: 10.5, fontWeight: FontWeight.w700)),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Num extends StatelessWidget {
  const _Num(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Expanded(
        child: Column(
          children: [
            Text(label.toUpperCase(), style: const TextStyle(color: LW.text3, fontSize: 10, fontWeight: FontWeight.w800)),
            Text(value, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16, fontFeatures: LW.tabular)),
          ],
        ),
      );
}

class _OplSection extends StatefulWidget {
  const _OplSection({required this.lifter});
  final Lifter lifter;

  @override
  State<_OplSection> createState() => _OplSectionState();
}

class _OplSectionState extends State<_OplSection> {
  late final _query = TextEditingController(text: widget.lifter.isDemo ? '' : widget.lifter.name);
  Future<OplLifter?>? _future;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Glass(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.lifter.isDemo)
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text('This is a fictional demo lifter. Search any lifter by name:',
                  style: TextStyle(color: LW.text2, fontSize: 12.5)),
            ),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _query,
                  decoration: const InputDecoration(isDense: true, hintText: 'Lifter name', border: OutlineInputBorder()),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: () => setState(() => _future = _opl.lookup(_query.text)),
                child: const Text('Look up'),
              ),
            ],
          ),
          if (_future != null)
            FutureBuilder<OplLifter?>(
              future: _future,
              builder: (context, snap) {
                if (snap.connectionState != ConnectionState.done) {
                  return const Padding(padding: EdgeInsets.all(12), child: LinearProgressIndicator());
                }
                if (snap.hasError) {
                  return Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text('Lookup failed: ${snap.error}', style: const TextStyle(color: LW.red)),
                  );
                }
                final r = snap.data;
                if (r == null) {
                  return const Padding(
                    padding: EdgeInsets.only(top: 10),
                    child: Text('No OpenPowerlifting results.', style: TextStyle(color: LW.text2)),
                  );
                }
                final best = r.bestTotal;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 10),
                    Text('${r.name} · ${r.results.length} meets',
                        style: const TextStyle(fontWeight: FontWeight.w800)),
                    if (best != null)
                      Text('Best total ${fmtNum(best.total ?? 0)} kg · ${best.meetName} (${best.date})',
                          style: const TextStyle(color: LW.text2, fontSize: 12.5)),
                    const SizedBox(height: 6),
                    for (final m in r.results.take(5))
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          '${m.date}  ${m.federation}  ${m.meetName} — ${m.total == null ? '–' : '${fmtNum(m.total!)} kg'}',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                    if (MeetScope.of(context).canScout && !widget.lifter.isDemo)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: OutlinedButton.icon(
                          onPressed: () {
                            MeetScope.read(context).scout.assign(widget.lifter.name, r);
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text('Forecast for ${widget.lifter.name} now uses ${r.name}\'s history')),
                            );
                          },
                          icon: const Icon(Icons.link_rounded, size: 18),
                          label: Text('Use ${r.name} for the forecast'),
                        ),
                      ),
                  ],
                );
              },
            ),
        ],
      ),
    );
  }
}
