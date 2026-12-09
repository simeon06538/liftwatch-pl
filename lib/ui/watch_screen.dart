import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_slidable/flutter_slidable.dart';

import '../engine/forecast.dart';
import '../engine/lifting_order.dart';
import '../engine/scoring.dart';
import '../models/meet_models.dart';
import '../state/meet_controller.dart';
import 'app.dart';
import 'compare_sheet.dart';
import 'format.dart';
import 'roster_sheet.dart';
import 'lock_preview_screen.dart';
import 'theme.dart';
import 'widgets.dart';

import '../l10n/l10n.dart';

class WatchScreen extends StatelessWidget {
  const WatchScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final c = MeetScope.of(context);
    final me = c.primary;
    final rivals = c.rivalNeeds;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 120),
      children: [
        MeetHeader(title: tr('Watch')),
        const PreMeetBanner(),
        const SizedBox(height: 8),
        if (me == null)
          Glass(
            child: Column(
              children: [
                Text(tr('Pick the lifter you are following.'), style: TextStyle(color: LW.text2)),
                const SizedBox(height: 10),
                FilledButton.icon(
                  onPressed: () => _pickLifters(context),
                  icon: const Icon(Icons.person_add_alt_1_rounded),
                  label: Text(tr('Choose lifters')),
                ),
              ],
            ),
          )
        else ...[
          _PrimaryCard(lifter: me),
          const SizedBox(height: 10),
          SizedBox(
            height: 52,
            child: FilledButton.icon(
              onPressed: () => showCompareSheet(context, meId: me.id),
              icon: const Icon(Icons.compare_arrows_rounded),
              label: Text(tr('Compare head to head'), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
            ),
          ),
        ],
        SectionTitle(
          tr('Rivals · total needed to beat them'),
          trailing: TextButton.icon(
            onPressed: () => _pickLifters(context),
            icon: const Icon(Icons.add_rounded, size: 18),
            label: Text(tr('Add')),
          ),
        ),
        if (me != null && rivals.isEmpty)
          Glass(
            child: Text(tr('Add rivals to see the total your lifter needs to pass them.'), style: TextStyle(color: LW.text2)),
          ),
        for (final r in rivals)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _RivalTile(need: r),
          ),
        if (c.lockScreenAvailable) ...[
        SectionTitle(tr('Lock screen')),
        Glass(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: Column(
            children: [
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                value: c.lockScreenEnabled,
                onChanged: c.setLockScreen,
                title: Text(tr('Show on lock screen')),
                subtitle: Text(
                  // Each phone names only its own lock-screen features.
                  defaultTargetPlatform == TargetPlatform.iOS
                      ? tr('Lock-screen widget and a Live Activity that updates while the phone is locked.')
                      : tr('Lock-screen widget and a notification that keeps updating while the phone is locked.'),
                  style: TextStyle(color: LW.text2, fontSize: 12),
                ),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => MeetScope(controller: c, child: const LockPreviewScreen()),
                    ),
                  ),
                  icon: const Icon(Icons.phonelink_lock_rounded, size: 18),
                  label: Text(tr('Preview lock screen')),
                ),
              ),
            ],
          ),
        ),
        ],
      ],
    );
  }
}

class _PrimaryCard extends StatelessWidget {
  const _PrimaryCard({required this.lifter});
  final Lifter lifter;

  @override
  Widget build(BuildContext context) {
    final c = MeetScope.of(context);
    final meet = c.meet;
    if (meet == null) return const SizedBox.shrink();
    final out = c.liftersOut(lifter);
    final next = c.nextFor(lifter);
    final est = c.orderFor(lifter.platformId).isEstimate(lifter.id);
    final later = c.laterSession(lifter);
    final qt = c.qtNeed(lifter);
    final total = Scoring.total(lifter);
    final projected = Scoring.projected(lifter);

    return GestureDetector(
      onTap: () => openLifter(context, lifter),
      child: Glass(
        tint: LW.accent,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                LifterAvatar(lifter: lifter, size: 50, watched: true),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr('MY LIFTER'),
                        style: TextStyle(color: LW.accent2, fontSize: 10.5, fontWeight: FontWeight.w800, letterSpacing: 1.3),
                      ),
                      Text(lifter.name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
                      Text(
                        tr('{0} · {1} kg {2} · {3}', [lifter.team, lifter.weightClass, lifter.equipment, lifter.division]),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: LW.text2, fontSize: 12.5),
                      ),
                      if (lifter.platformId.isNotEmpty)
                        Text(
                          c.placeLabel(lifter),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: LW.text3, fontSize: 12),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                OutBadge(
                  out: out,
                  estimated: est,
                  big: true,
                  session: later?.label,
                ).animate(key: ValueKey(out)).scale(begin: const Offset(0.9, 0.9), duration: 250.ms, curve: Curves.easeOutBack),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        next == null ? tr('Finished') : tr('Next: {0} · {1}', [next.label, next.weight == null ? tr('TBD') : fmtW(meet, next.weight!)]),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      if (later != null)
                        Text(later.detail, style: TextStyle(color: LW.text2, fontSize: 12.5))
                      else if (out != null && out > 0)
                        Text(
                          tr('About {0} min away', [LiftingOrder.estimateWait(out).inMinutes]),
                          style: TextStyle(color: LW.text2, fontSize: 12.5),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                _Stat(tr('Total'), total > 0 ? fmtW(meet, total) : '—'),
                _Stat(tr('If all good'), projected > 0 ? fmtW(meet, projected) : '—'),
                _Stat(
                  tr('Best S/B/D'),
                  '${fmtNum(Scoring.best(lifter, Lift.squat))}/${fmtNum(Scoring.best(lifter, Lift.bench))}/${fmtNum(Scoring.best(lifter, Lift.deadlift))}',
                ),
              ],
            ),
            const SizedBox(height: 12),
            _BestLifterLine(lifter: lifter),
            if (qt != null) ...[
              const SizedBox(height: 14),
              _QtProgress(lifter: lifter, need: qt, meetName: c.qtTarget.meet, category: c.qtCategoryFor(lifter)),
            ],
          ],
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label.toUpperCase(),
          style: TextStyle(color: LW.text3, fontSize: 10, fontWeight: FontWeight.w800),
        ),
        Text(
          value,
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15, fontFeatures: LW.tabular),
        ),
      ],
    ),
  );
}

/// "Best Lifter (Men): 14% · #3 · forecast 402.1 DOTS" (or GL / % of WR).
class _BestLifterLine extends StatelessWidget {
  const _BestLifterLine({required this.lifter});
  final Lifter lifter;

  @override
  Widget build(BuildContext context) {
    final meet = MeetScope.of(context).meet!;
    final f = Forecast.of(meet);
    final race = f.race(f.filterFor(lifter));
    final e = race.entryFor(lifter.id);
    if (e == null) return const SizedBox.shrink();
    final rank = race.entries.indexOf(e) + 1;
    final pct = e.winChance >= 0.995
        ? '100%'
        : e.winChance > 0 && e.winChance < 0.01
        ? '<1%'
        : '${(e.winChance * 100).round()}%';
    return Row(
      children: [
        Icon(Icons.military_tech_rounded, size: 18, color: LW.accent2),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            '${tr('Best Lifter ({0})', [race.filter.title])}: ${e.status.alive ? '$pct · #$rank' : tr('out of reach')} · '
            '${tr('forecast {0}', [f.meet.scoring.format(e.forecast.expectedScore)])}',
            style: TextStyle(color: LW.text2, fontSize: 12.5, fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
  }
}

class _QtProgress extends StatelessWidget {
  const _QtProgress({required this.lifter, required this.need, required this.meetName, required this.category});
  final Lifter lifter;
  final TargetNeed need;
  final String meetName;
  final String category;

  @override
  Widget build(BuildContext context) {
    final meet = MeetScope.of(context).meet!;
    final projected = Scoring.projected(lifter);
    final frac = need.target == 0 ? 0.0 : (Scoring.total(lifter) / need.target).clamp(0.0, 1.0);
    final projFrac = need.target == 0 ? 0.0 : (projected / need.target).clamp(0.0, 1.0);
    final color = need.reached ? LW.good : LW.yellow;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(tr('QT · {0} · {1}', [meetName, category]), style: TextStyle(color: LW.text2, fontSize: 12)),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: SizedBox(
            height: 10,
            child: Stack(
              children: [
                Container(color: LW.faint(0.13)),
                FractionallySizedBox(
                  widthFactor: projFrac,
                  child: Container(color: color.withValues(alpha: 0.3)),
                ),
                FractionallySizedBox(
                  widthFactor: frac,
                  child: Container(color: color),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          need.reached
              ? tr('Qualified · {0} reached', [fmtW(meet, need.target)])
              : need.remainingLabel.isEmpty
              ? tr('Missed the {0} QT', [fmtW(meet, need.target)])
              : tr('QT {0} → needs {1} {2}', [fmtW(meet, need.target), fmtW(meet, need.remaining), need.remainingLabel]),
          style: TextStyle(color: color, fontWeight: FontWeight.w800),
        ),
      ],
    );
  }
}

class _RivalTile extends StatelessWidget {
  const _RivalTile({required this.need});
  final RivalNeed need;

  @override
  Widget build(BuildContext context) {
    final c = MeetScope.of(context);
    final meet = c.meet;
    if (meet == null) return const SizedBox.shrink();
    final r = need.rival;
    final n = need.need;
    final out = c.liftersOut(r);
    final verdict = n.reached
        ? tr('Ahead · already past {0}', [fmtW(meet, need.rivalTotal)])
        : n.remainingLabel.isEmpty
        ? tr('Finished behind')
        : tr('Needs {0} {1}', [fmtW(meet, n.remaining), n.remainingLabel]);
    final color = n.reached ? LW.good : (n.remainingLabel.isEmpty ? LW.red : LW.yellow);

    return Slidable(
      key: ValueKey(r.id),
      endActionPane: ActionPane(
        motion: const DrawerMotion(),
        extentRatio: 0.5,
        children: [
          SlidableAction(
            onPressed: (_) => c.setPrimary(r.id),
            backgroundColor: LW.accent,
            foregroundColor: Colors.white,
            icon: Icons.person_pin_rounded,
            label: tr('Follow'),
          ),
          SlidableAction(
            onPressed: (_) => c.toggleWatch(r.id),
            backgroundColor: LW.red,
            foregroundColor: Colors.white,
            icon: Icons.star_border_rounded,
            label: tr('Unwatch'),
          ),
        ],
      ),
      child: GestureDetector(
        onTap: () => openLifter(context, r),
        child: Glass(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  LifterAvatar(lifter: r, size: 36, watched: true),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(r.name, style: const TextStyle(fontWeight: FontWeight.w800)),
                        Text(
                          '${r.team} · ${tr('{0} kg', [r.weightClass])} · ${r.bodyweight == null ? '' : tr('{0} bw', [fmtNum(r.bodyweight!)])}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: LW.text3, fontSize: 11.5),
                        ),
                      ],
                    ),
                  ),
                  OutBadge(out: out, estimated: c.orderFor(r.platformId).isEstimate(r.id), session: c.laterSession(r)?.label),
                  IconButton(
                    tooltip: tr('Compare head to head'),
                    visualDensity: VisualDensity.compact,
                    icon: Icon(Icons.compare_arrows_rounded, color: LW.accent2),
                    onPressed: () => showCompareSheet(context, meId: c.primaryId, themId: r.id),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${need.rivalProjected ? tr('Could reach') : tr('Total')} ${fmtW(meet, need.rivalTotal)}'
                      '${need.tieWins ? ' · ${tr('a tie goes to you (lighter)')}' : ''}',
                      style: TextStyle(color: LW.text2, fontSize: 12.5),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                verdict,
                style: TextStyle(color: color, fontWeight: FontWeight.w900, fontSize: 16),
              ),
              if (!n.reached && n.remainingLabel == 'deadlift' && n.currentBestOnRemaining > 0)
                Text(
                  tr('Current best deadlift {0}', [fmtW(meet, n.currentBestOnRemaining)]),
                  style: TextStyle(color: LW.text3, fontSize: 11.5),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

void _pickLifters(BuildContext context) {
  final c = MeetScope.read(context);
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => MeetScope(controller: c, child: const _LifterPicker()),
  );
}

class _LifterPicker extends StatefulWidget {
  const _LifterPicker();

  @override
  State<_LifterPicker> createState() => _LifterPickerState();
}

class _LifterPickerState extends State<_LifterPicker> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final MeetController c = MeetScope.of(context);
    final lifters =
        (c.meet?.lifters ?? const <String, Lifter>{}).values
            .where((l) => _q.isEmpty || '${l.name} ${l.team}'.toLowerCase().contains(_q))
            .toList()
          ..sort((a, b) => a.name.compareTo(b.name));
    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.8,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              autofocus: false,
              decoration: InputDecoration(
                prefixIcon: Icon(Icons.search_rounded),
                hintText: tr('Search lifters or teams'),
                border: OutlineInputBorder(),
              ),
              onChanged: (v) => setState(() => _q = v.trim().toLowerCase()),
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: lifters.length,
              itemBuilder: (context, i) {
                final l = lifters[i];
                final watched = c.watched.contains(l.id);
                return ListTile(
                  leading: LifterAvatar(lifter: l, size: 34, watched: watched),
                  title: Text(l.name),
                  subtitle: Text('${l.team.isEmpty ? tr('Unattached') : l.team} · ${l.weightClass} · ${c.placeLabel(l)}'),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: tr('Make my lifter'),
                        icon: Icon(Icons.person_pin_rounded, color: c.primaryId == l.id ? LW.accent2 : LW.text3),
                        onPressed: () => c.setPrimary(l.id),
                      ),
                      IconButton(
                        tooltip: watched ? tr('Stop watching') : tr('Watch'),
                        icon: Icon(watched ? Icons.star_rounded : Icons.star_outline_rounded, color: watched ? LW.yellow : LW.text3),
                        onPressed: () => c.toggleWatch(l.id),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
