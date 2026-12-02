import 'package:flutter/material.dart';

import '../engine/forecast.dart';
import '../engine/head_to_head.dart';
import '../engine/scoring.dart';
import '../models/meet_models.dart';
import 'app.dart';
import 'compare_sheet.dart';
import 'format.dart';
import 'roster_sheet.dart';
import 'theme.dart';
import 'widgets.dart';

import '../l10n/l10n.dart';

/// Best Lifter race: forecast score (DOTS, GL or % of WR) for every lifter, who can still win and
/// what total each contender needs.
class RaceScreen extends StatefulWidget {
  const RaceScreen({super.key});

  @override
  State<RaceScreen> createState() => _RaceScreenState();
}

class _RaceScreenState extends State<RaceScreen> {
  String? _gender;
  String? _division;
  String? _equipment;

  /// False until the user picks an equipment chip: raw and equipped are
  /// separate awards, so the race starts on my lifter's (or the main) one.
  bool _equipChosen = false;
  bool _showOut = false;

  @override
  Widget build(BuildContext context) {
    final c = MeetScope.of(context);
    final meet = c.meet;
    if (meet == null) return const SizedBox.shrink();
    final f = Forecast.of(meet);
    final genders = f.genders;
    if (genders.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 120),
        children: [
          MeetHeader(title: tr('Best Lifter')),
          PreMeetBanner(),
          Glass(child: Text(tr('No lifters yet.'))),
        ],
      );
    }
    final gender = _gender != null && genders.contains(_gender)
        ? _gender!
        : (c.primary != null && genders.contains(c.primary!.gender))
        ? c.primary!.gender
        : (genders.contains('M') ? 'M' : genders.first);
    final divisions = f.divisions(gender);
    final equipment = f.equipment(gender);
    final division = divisions.contains(_division) ? _division : null;
    final String? equip;
    if (equipment.length < 2) {
      equip = null;
    } else if (_equipChosen) {
      equip = equipment.contains(_equipment) ? _equipment : null;
    } else {
      final mine = c.primary;
      equip = mine != null && mine.gender == gender && equipment.contains(mine.equipment) ? mine.equipment : f.mainEquipment(gender);
    }
    final race = f.race(RaceFilter(gender: gender, division: division, equipment: equip));
    final alive = race.entries.where((e) => e.status.alive).toList();
    final out = race.entries.where((e) => !e.status.alive).toList();

    // Shared score axis for the range bars.
    var lo = double.infinity, hi = 0.0;
    for (final e in alive) {
      final fc = e.forecast;
      lo = [lo, fc.expectedScore * 0.92, if (fc.floorScore > 0) fc.floorScore].reduce((a, b) => a < b ? a : b);
      if (fc.ceilingScore > hi) hi = fc.ceilingScore;
    }
    if (!lo.isFinite || hi <= lo) {
      lo = 0;
      hi = hi <= 0 ? 1 : hi;
    }
    final leader = race.leader;
    final mine = c.primary == null ? null : race.entryFor(c.primary!.id);
    final model = f.model;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 120),
      children: [
        MeetHeader(title: tr('Best Lifter')),
        const PreMeetBanner(),
        const SizedBox(height: 8),
        SizedBox(
          height: 36,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              for (final g in genders)
                _Chip(
                  label: switch (g) {
                    'M' => tr('Men'),
                    'F' => tr('Women'),
                    _ => g,
                  },
                  selected: g == gender,
                  onTap: () => setState(() {
                    _gender = g;
                    _division = null;
                  }),
                ),
              const SizedBox(width: 8),
              if (divisions.length > 1) ...[
                _Chip(label: tr('All divisions'), selected: division == null, onTap: () => setState(() => _division = null)),
                for (final d in divisions) _Chip(label: d, selected: d == division, onTap: () => setState(() => _division = d)),
              ],
              if (equipment.length > 1) ...[
                const SizedBox(width: 8),
                for (final e in equipment)
                  _Chip(
                    label: e,
                    selected: e == equip,
                    onTap: () => setState(() {
                      _equipChosen = true;
                      _equipment = e;
                    }),
                  ),
                _Chip(
                  label: tr('Raw + equipped'),
                  selected: equip == null,
                  onTap: () => setState(() {
                    _equipChosen = true;
                    _equipment = null;
                  }),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 8),
        if (leader == null)
          Glass(
            child: Text(
              meet.notStarted
                  ? tr('No forecasts yet: lifters need declared openers, or OpenPowerlifting history (tap Roster above to scout them).')
                  : tr('No declared attempts with a bodyweight yet.'),
              style: TextStyle(color: LW.text2),
            ),
          )
        else
          Glass(
            tint: LW.accent,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${race.filter.title.toUpperCase()} · ${leader.status == RaceStatus.clinched ? tr('WINNER') : tr('FAVOURITE')}',
                  style: TextStyle(color: LW.accent2, fontSize: 10.5, fontWeight: FontWeight.w900, letterSpacing: 1.2),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    LifterAvatar(lifter: leader.lifter, size: 40, watched: c.watched.contains(leader.lifter.id)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(leader.lifter.name, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18)),
                          Text(
                            tr('{0} forecast · {1}', [
                              meet.scoring.format(leader.forecast.expectedScore),
                              fmtW(meet, _round(meet, leader.forecast.expected)),
                            ]),
                            style: TextStyle(color: LW.text2, fontSize: 12.5),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      _pct(leader.winChance),
                      style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w900, fontFeatures: LW.tabular),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  tr('{0} in the running · {1} long shots · {2} out of reach', [
                    race.inTheRunning,
                    alive.length - race.inTheRunning,
                    out.length,
                  ]),
                  style: TextStyle(color: LW.text2, fontSize: 12.5),
                ),
                if (mine != null && !identical(mine, leader)) ...[
                  const SizedBox(height: 6),
                  Text(
                    _mineLine(meet, mine),
                    style: TextStyle(color: LW.yellow, fontWeight: FontWeight.w800),
                  ),
                ],
              ],
            ),
          ),
        if (alive.isNotEmpty) SectionTitle(tr('Who can still win')),
        for (var i = 0; i < alive.length; i++)
          _RaceRow(entry: alive[i], rank: i + 1, lo: lo, hi: hi, leaderScore: leader?.forecast.expectedScore),
        if (out.isNotEmpty)
          SectionTitle(
            tr('Out of reach ({0})', [out.length]),
            trailing: TextButton(onPressed: () => setState(() => _showOut = !_showOut), child: Text(_showOut ? tr('Hide') : tr('Show'))),
          ),
        if (_showOut)
          for (var i = 0; i < out.length; i++)
            _RaceRow(entry: out[i], rank: alive.length + i + 1, lo: lo, hi: hi, leaderScore: leader?.forecast.expectedScore),
        Padding(
          padding: const EdgeInsets.only(top: 8, left: 4),
          child: Text(
            tr(
              'Ranked by {0}. Bars run from what is banked (left) through the forecast (dot) to every attempt good (right); the line is the favourite\'s forecast. Forecasts use declared attempts, then this meet\'s make rates (e.g. {1}% of 3rd deadlifts good) and usual jumps. Every outcome is counted, so win chances add up to 100%.',
              [meet.scoring.explain, (model.make(Lift.deadlift, 3) * 100).round()],
            ),
            style: TextStyle(color: LW.text3, fontSize: 11.5),
          ),
        ),
      ],
    );
  }

  static String _mineLine(MeetState meet, RaceEntry e) {
    final l = e.lifter;
    if (!e.status.alive) return tr('Your lifter is out of reach for Best Lifter.');
    final t = e.target;
    if (t == null) return tr('Your lifter: {0} to win.', [_pct(e.winChance)]);
    final n = Scoring.need(meet, l, t);
    if (n.reached) return tr('Your lifter is already past the favourite\'s forecast.');
    return '${tr('Your lifter: {0} · needs {1} total', [_pct(e.winChance), fmtW(meet, t)])}'
        '${n.remainingLabel.isEmpty ? '' : ' → ${fmtNum(n.remaining)} ${tr(n.remainingLabel)}'} ${tr('to pass the favourite.')}';
  }
}

String _pct(double p) {
  if (p >= 0.995) return '100%';
  if (p > 0 && p < 0.01) return '<1%';
  return '${(p * 100).round()}%';
}

double _round(MeetState meet, double w) {
  final step = meet.isKg ? 2.5 : 5.0;
  return (w / step).round() * step;
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label, required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: 6),
    child: ChoiceChip(label: Text(label), selected: selected, visualDensity: VisualDensity.compact, onSelected: (_) => onTap()),
  );
}

class _RaceRow extends StatelessWidget {
  const _RaceRow({required this.entry, required this.rank, required this.lo, required this.hi, this.leaderScore});
  final RaceEntry entry;
  final int rank;
  final double lo;
  final double hi;
  final double? leaderScore;

  @override
  Widget build(BuildContext context) {
    final c = MeetScope.of(context);
    final meet = c.meet;
    if (meet == null) return const SizedBox.shrink();
    final f = entry.forecast;
    final l = entry.lifter;
    final isMine = c.primaryId == l.id;
    final color = switch (entry.status) {
      RaceStatus.clinched => LW.good,
      RaceStatus.leading => LW.accent2,
      RaceStatus.contender => LW.yellow,
      RaceStatus.longShot => LW.text2,
      RaceStatus.out => LW.text3,
    };
    String? needLine;
    final t = entry.target;
    if (t != null) {
      final n = Scoring.need(meet, l, t);
      if (entry.status == RaceStatus.leading) {
        needLine = n.remainingLabel.isEmpty
            ? null
            : (n.reached ? tr('Locks it with {0}', [fmtW(meet, t)]) : tr('Locks it with {0} → {1} {2}', [fmtW(meet, t), fmtNum(n.remaining), tr(n.remainingLabel)]));
      } else if (n.reached) {
        needLine = tr('Already past the favourite\'s forecast');
      } else if (n.remainingLabel.isNotEmpty) {
        needLine = tr('Passes the favourite with {0} → {1} {2}', [fmtW(meet, t), fmtNum(n.remaining), n.remainingLabel]);
      }
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: GestureDetector(
        onTap: () => openLifter(context, l),
        child: Glass(
          padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
          radius: 16,
          borderColor: isMine ? LW.accent2.withValues(alpha: 0.7) : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  SizedBox(
                    width: 24,
                    child: Text(
                      '$rank',
                      style: TextStyle(color: color, fontWeight: FontWeight.w900, fontFeatures: LW.tabular),
                    ),
                  ),
                  LifterAvatar(lifter: l, size: 32, watched: c.watched.contains(l.id)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        Text(
                          [
                            if (l.team.isNotEmpty) l.team,
                            if (l.weightClass.isNotEmpty) l.weightClass,
                            if (l.bodyweight != null) tr('bw {0}', [fmtNum(l.bodyweight!)]),
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: LW.text3, fontSize: 11.5),
                        ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        _pct(entry.winChance),
                        style: TextStyle(color: color, fontWeight: FontWeight.w900, fontSize: 18, fontFeatures: LW.tabular),
                      ),
                      Text(
                        entry.status.label,
                        style: TextStyle(color: color, fontSize: 9, fontWeight: FontWeight.w900, letterSpacing: 0.8),
                      ),
                    ],
                  ),
                  IconButton(
                    tooltip: tr('Compare head to head'),
                    visualDensity: VisualDensity.compact,
                    icon: Icon(Icons.compare_arrows_rounded, size: 20, color: LW.text2),
                    onPressed: () => showCompareSheet(
                      context,
                      meId: c.primaryId == null || c.primaryId == l.id ? l.id : c.primaryId,
                      themId: c.primaryId == null || c.primaryId == l.id ? null : l.id,
                      mode: CompareMode.bestLifter,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: _RangeBar(
                  lo: lo,
                  hi: hi,
                  floor: f.floorScore,
                  forecast: f.expectedScore,
                  ceiling: f.ceilingScore,
                  marker: leaderScore,
                  color: color,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                [
                  tr('Forecast {0} ({1})', [fmtDec(f.expectedScore, 1), fmtW(meet, _round(meet, f.expected))]),
                  if (!f.finished) tr('max {0}', [fmtDec(f.ceilingScore, 1)]),
                  if (f.finished) 'final' else if (f.bombChance >= 0.01) tr('bomb risk {0}', [_pct(f.bombChance)]),
                ].join(' · '),
                style: TextStyle(color: LW.text2, fontSize: 12, fontFeatures: LW.tabular),
              ),
              if (needLine != null)
                Text(
                  needLine,
                  style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w800),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Floor → forecast → ceiling on a shared score axis.
class _RangeBar extends StatelessWidget {
  const _RangeBar({
    required this.lo,
    required this.hi,
    required this.floor,
    required this.forecast,
    required this.ceiling,
    required this.color,
    this.marker,
  });

  final double lo, hi, floor, forecast, ceiling;
  final double? marker;
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 14,
    child: CustomPaint(size: Size.infinite, painter: _RangePainter(lo, hi, floor, forecast, ceiling, marker, color)),
  );
}

class _RangePainter extends CustomPainter {
  _RangePainter(this.lo, this.hi, this.floor, this.forecast, this.ceiling, this.marker, this.color);
  final double lo, hi, floor, forecast, ceiling;
  final double? marker;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    double x(double v) => ((v - lo) / (hi - lo)).clamp(0.0, 1.0) * size.width;
    final mid = size.height / 2;
    final track = Paint()..color = LW.faint(0.12);
    canvas.drawRRect(RRect.fromLTRBR(0, mid - 2, size.width, mid + 2, const Radius.circular(2)), track);
    final start = floor > 0 ? x(floor) : 0.0;
    final range = Paint()..color = color.withValues(alpha: floor > 0 ? 0.45 : 0.25);
    canvas.drawRRect(RRect.fromLTRBR(start, mid - 3, x(ceiling).clamp(start + 2, size.width), mid + 3, const Radius.circular(3)), range);
    if (floor > 0) {
      canvas.drawRRect(
        RRect.fromLTRBR(0, mid - 3, start, mid + 3, const Radius.circular(3)),
        Paint()..color = color.withValues(alpha: 0.12),
      );
    }
    if (marker != null) {
      final mx = x(marker!);
      canvas.drawLine(
        Offset(mx, 0),
        Offset(mx, size.height),
        Paint()
          ..color = LW.text.withValues(alpha: 0.55)
          ..strokeWidth = 1.2,
      );
    }
    if (forecast > 0) {
      canvas.drawCircle(Offset(x(forecast), mid), 5, Paint()..color = color);
      canvas.drawCircle(
        Offset(x(forecast), mid),
        5,
        Paint()
          ..color = LW.bg
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }
  }

  @override
  bool shouldRepaint(_RangePainter old) =>
      old.lo != lo ||
      old.hi != hi ||
      old.floor != floor ||
      old.forecast != forecast ||
      old.ceiling != ceiling ||
      old.marker != marker ||
      old.color != color;
}
