import 'package:flutter/material.dart';
import 'package:toastification/toastification.dart';

import '../data/qualifying_totals.dart';
import '../state/app_settings.dart';
import '../state/meet_controller.dart';
import 'app.dart';
import 'format.dart';
import 'theme.dart';
import 'widgets.dart';

import '../l10n/l10n.dart';

class QtScreen extends StatefulWidget {
  const QtScreen({super.key});

  @override
  State<QtScreen> createState() => _QtScreenState();
}

class _QtScreenState extends State<QtScreen> {
  String _fed = 'USAPL';
  String? _meet;
  String _sex = 'F';
  String _equipment = 'Raw';

  @override
  Widget build(BuildContext context) {
    final c = MeetScope.of(context);
    final qts = c.qts;
    if (qts == null) return const Center(child: CircularProgressIndicator.adaptive());
    final meets = qts.meetNames(_fed);
    final meetName = meets.contains(_meet) ? _meet! : (meets.contains(c.qtTarget.meet) ? c.qtTarget.meet : meets.first);
    final info = qts.meetInfo(meetName);
    final rows = qts.forMeet(meetName).where((s) {
      final sexOk = s.sex.isEmpty || s.sex == _sex;
      final eqOk = s.equipment.isEmpty || s.equipment == 'Raw/Equipped' || s.equipment == _equipment;
      return sexOk && eqOk;
    }).toList();
    final me = c.primary;
    final isTarget = c.qtTarget.meet == meetName;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 120),
      children: [
        MeetHeader(title: tr('Qualifying totals')),
        const SizedBox(height: 8),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'USAPL', label: Text('USAPL')),
            ButtonSegment(value: 'Powerlifting America', label: Text('Powerlifting America')),
          ],
          selected: {_fed},
          onSelectionChanged: (s) => setState(() {
            _fed = s.first;
            _meet = null;
          }),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final m in meets) ChoiceChip(label: Text(m), selected: m == meetName, onSelected: (_) => setState(() => _meet = m)),
          ],
        ),
        const SizedBox(height: 12),
        Glass(
          tint: isTarget ? LW.accent : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(meetName, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
              if (info?.when != null || info?.where != null)
                Text([info?.when, info?.where].whereType<String>().join(' · '), style: TextStyle(color: LW.text2)),
              if (info?.window != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(tr('Qualifying window: {0}', [tr(info!.window!)]), style: TextStyle(color: LW.text2, fontSize: 12.5)),
                ),
              const SizedBox(height: 4),
              Text(
                _fed == 'USAPL'
                    ? (qts.live
                          ? tr('Live from the USAPL sheet · fetched {0}', [TimeOfDay.fromDateTime(qts.fetchedAt!).format(context)])
                          : tr('Bundled snapshot of the USAPL sheet (2026-11-17)'))
                    : tr('From powerlifting-america.com (2026-11-17)'),
                style: TextStyle(color: LW.text3, fontSize: 11.5),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  // Already the target: a status, not a button that does nothing.
                  if (isTarget)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.check_circle_rounded, size: 18, color: LW.good),
                          const SizedBox(width: 6),
                          Text(
                            tr('Target for watched lifters'),
                            style: TextStyle(color: LW.good, fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                    )
                  else
                    FilledButton.tonalIcon(
                      onPressed: () {
                        Haptic.tap();
                        c.setQtTarget(QtTarget(meetName, ''));
                      },
                      icon: const Icon(Icons.flag_rounded, size: 18),
                      label: Text(tr('Use as target')),
                    ),
                  if (_fed == 'USAPL')
                    OutlinedButton.icon(
                      onPressed: c.qtRefreshing ? null : () => _refresh(c),
                      icon: c.qtRefreshing
                          ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator.adaptive(strokeWidth: 2))
                          : const Icon(Icons.cloud_sync_rounded, size: 18),
                      label: Text(tr('Refresh from USAPL')),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: SegmentedButton<String>(
                segments: [
                  ButtonSegment(value: 'F', label: Text(tr('Women'))),
                  ButtonSegment(value: 'M', label: Text(tr('Men'))),
                ],
                selected: {_sex},
                onSelectionChanged: (s) => setState(() => _sex = s.first),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: SegmentedButton<String>(
                segments: [
                  ButtonSegment(value: 'Raw', label: Text(tr('Raw'))),
                  ButtonSegment(value: 'Equipped', label: Text(tr('Equipped'))),
                ],
                selected: {_equipment},
                onSelectionChanged: (s) => setState(() => _equipment = s.first),
              ),
            ),
          ],
        ),
        if (rows.isEmpty)
          Padding(
            padding: EdgeInsets.all(20),
            child: Text(tr('No totals for this selection.'), style: TextStyle(color: LW.text2)),
          ),
        for (final s in rows) ...[
          SectionTitle(
            tr(s.category),
            trailing: s.updated == null ? null : Text(tr('updated {0}', [s.updated]), style: TextStyle(color: LW.text3, fontSize: 11)),
          ),
          if (s.totals.isEmpty)
            Glass(
              child: Text(tr(s.note ?? ''), style: TextStyle(color: LW.text)),
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final e in s.totals.entries)
                  _ClassTile(
                    weightClass: e.key,
                    total: e.value,
                    highlight: me != null && me.gender == s.sex && QtStandard.normalizeClass(me.weightClass) == e.key,
                  ),
              ],
            ),
        ],
      ],
    );
  }

  Future<void> _refresh(MeetController c) async {
    try {
      await c.refreshQts();
      if (!mounted) return;
      toastification.show(
        context: context,
        type: ToastificationType.success,
        style: ToastificationStyle.flatColored,
        autoCloseDuration: const Duration(seconds: 3),
        title: Text(tr('Qualifying totals updated from USAPL')),
        showProgressBar: false,
      );
    } catch (e) {
      if (!mounted) return;
      toastification.show(
        context: context,
        type: ToastificationType.warning,
        style: ToastificationStyle.flatColored,
        autoCloseDuration: const Duration(seconds: 4),
        title: Text(tr('Could not reach USAPL')),
        description: Text(tr('Showing the bundled snapshot. {0}', [e])),
        showProgressBar: false,
      );
    }
  }
}

class _ClassTile extends StatelessWidget {
  const _ClassTile({required this.weightClass, required this.total, required this.highlight});
  final String weightClass;
  final double total;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 76,
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        color: highlight ? LW.accent.withValues(alpha: 0.28) : LW.faint(0.07),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: highlight ? LW.accent : LW.glassBorder),
      ),
      child: Column(
        children: [
          Text(tr('{0} kg', [weightClass]), style: TextStyle(color: LW.text2, fontSize: 11.5)),
          Text(
            fmtNum(total),
            style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17, fontFeatures: LW.tabular),
          ),
        ],
      ),
    );
  }
}
