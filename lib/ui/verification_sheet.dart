import 'dart:async';

import 'package:flutter/material.dart';

import '../data/opl_cross_check.dart';
import '../engine/scoring_checks.dart';
import '../models/meet_models.dart';
import '../state/meet_controller.dart';
import '../state/app_settings.dart';
import 'app.dart';
import 'format.dart';
import 'theme.dart';
import 'widgets.dart';

import '../l10n/l10n.dart';

String _ago(DateTime? t, {int nowWithin = 5}) {
  if (t == null) return tr('not yet');
  final d = DateTime.now().difference(t);
  if (d.inSeconds < nowWithin) return tr('just now');
  if (d.inMinutes < 1) return tr('{0} s ago', [d.inSeconds]);
  if (d.inHours < 1) return tr('{0} min ago', [d.inMinutes]);
  return tr('{0} h ago', [d.inHours]);
}

/// One line on the Live tab: is what is on screen checked, and does it add up.
class VerificationStrip extends StatefulWidget {
  const VerificationStrip({super.key});

  @override
  State<VerificationStrip> createState() => _VerificationStripState();
}

class _VerificationStripState extends State<VerificationStrip> {
  // Keeps "checked just now" honest between meet updates.
  late final Timer _tick = Timer.periodic(const Duration(seconds: 1), (_) {
    if (mounted) setState(() {});
  });

  @override
  void initState() {
    super.initState();
    _tick;
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = MeetScope.of(context);
    final meet = c.meet;
    if (meet == null || meet.source == MeetSource.demo || meet.source == MeetSource.roster) return const SizedBox.shrink();
    final check = c.feedCheck;
    final warnings = c.issues.where((i) => i.level == IssueLevel.warning).length;
    // Checked every second; a few seconds without an answer is worth showing.
    final stale = check != null && (check.lastCheck == null || DateTime.now().difference(check.lastCheck!) > check.quickEvery * 5);
    final parts = [
      if (check != null)
        stale
            ? tr('LiftingCast not answering · last check {0}', [_ago(check.lastCheck, nowWithin: 2)])
            : tr('LiftingCast checked {0}', [_ago(check.lastCheck, nowWithin: 2)]),
      if (check != null && check.corrections > 0) trn(check.corrections, '{0} missed update fixed', '{0} missed updates fixed'),
      warnings == 0 ? tr('results add up') : tr('{0} to check', [warnings]),
    ];
    final ok = warnings == 0 && !stale;
    return Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 4),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => showVerificationSheet(context),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          child: Row(
            children: [
              Icon(ok ? Icons.verified_rounded : Icons.report_problem_rounded, size: 16, color: ok ? LW.good : LW.yellow),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  parts.join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: ok ? LW.text2 : LW.yellow, fontSize: 12),
                ),
              ),
              Icon(Icons.chevron_right_rounded, size: 18, color: LW.text3),
            ],
          ),
        ),
      ),
    );
  }
}

void showVerificationSheet(BuildContext context) {
  Haptic.tap();
  final c = MeetScope.read(context);
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => MeetScope(controller: c, child: const VerificationSheet()),
  );
}

class VerificationSheet extends StatefulWidget {
  const VerificationSheet({super.key});

  @override
  State<VerificationSheet> createState() => _VerificationSheetState();
}

class _VerificationSheetState extends State<VerificationSheet> {
  Future<CrossCheckResult>? _cross;
  bool _checking = false;

  @override
  Widget build(BuildContext context) {
    final c = MeetScope.of(context);
    final meet = c.meet;
    if (meet == null) return const SizedBox(height: 200);
    final check = c.feedCheck;
    final issues = c.issues;
    final results = meet.lifters.values.expand((l) => l.attempts.values.expand((a) => a)).where((a) => a.done && a.declared).length;
    _cross ??= c.lastCrossCheck == null ? null : Future.value(c.lastCrossCheck);

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      maxChildSize: 0.95,
      builder: (context, scroll) => ListView(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
        children: [
          Text(tr('Verification'), style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
          Text(meet.name, style: TextStyle(color: LW.text2)),
          if (check != null) ...[
            SectionTitle(tr('Live feed')),
            Glass(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr('Checked {0} · last change {1} · full check {2}', [
                      _ago(check.lastCheck, nowWithin: 2),
                      _ago(check.lastChange),
                      _ago(check.lastFullCheck),
                    ]),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${tr('Every second LiftWatch asks LiftingCast for anything newer than what is on screen, so a stalled live connection costs at most a second. Every minute it also downloads the whole meet again and compares it with the updates it received.')} '
                    '${check.corrections == 0 ? tr('Nothing has been missed so far.') : trn(check.corrections, '{0} update was missed and has been applied.', '{0} updates were missed and have been applied.')}',
                    style: TextStyle(color: LW.text2, fontSize: 12.5),
                  ),
                  if (check.checkError != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(tr('Last check failed: {0}', [check.checkError]), style: TextStyle(color: LW.red, fontSize: 12.5)),
                    ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: _checking
                          ? null
                          : () async {
                              setState(() => _checking = true);
                              await check.checkNow();
                              if (mounted) setState(() => _checking = false);
                            },
                      icon: const Icon(Icons.sync_rounded, size: 18),
                      label: Text(_checking ? tr('Checking…') : tr('Check now')),
                    ),
                  ),
                ],
              ),
            ),
          ],
          SectionTitle(tr('Scoring checks')),
          if (issues.isEmpty)
            Glass(
              padding: const EdgeInsets.all(14),
              child: Text(
                '${tr('No problems in {0} results: every saved result agrees with its lights, no attempt goes down, every weight is loadable', [results])}'
                '${meet.isKg ? ' ${tr('and every bodyweight fits its class')}' : ''}.',
                style: TextStyle(color: LW.text2, fontSize: 12.5),
              ),
            )
          else
            for (final i in issues) _IssueRow(issue: i, controller: c),
          if (c.canCrossCheck) ...[
            SectionTitle(tr('OpenPowerlifting')),
            Glass(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr(
                      'An independent record: results are entered on openpowerlifting.org from the official results, usually a few weeks after a meet. Compares every lifter\'s best lifts and total.',
                    ),
                    style: TextStyle(color: LW.text2, fontSize: 12.5),
                  ),
                  const SizedBox(height: 8),
                  if (_cross == null)
                    FilledButton.tonalIcon(
                      onPressed: () => setState(() => _cross = c.crossCheckOpl()),
                      icon: const Icon(Icons.fact_check_rounded, size: 18),
                      label: Text(tr('Compare with OpenPowerlifting')),
                    )
                  else
                    FutureBuilder<CrossCheckResult>(
                      future: _cross,
                      builder: (context, snap) {
                        if (snap.connectionState != ConnectionState.done) return const LinearProgressIndicator();
                        if (snap.hasError) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('${snap.error}', style: TextStyle(color: LW.yellow, fontSize: 12.5)),
                              TextButton(onPressed: () => setState(() => _cross = c.crossCheckOpl()), child: Text(tr('Try again'))),
                            ],
                          );
                        }
                        return _CrossCheckView(result: snap.data!, meet: meet);
                      },
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _IssueRow extends StatelessWidget {
  const _IssueRow({required this.issue, required this.controller});
  final ScoringIssue issue;
  final MeetController controller;

  @override
  Widget build(BuildContext context) {
    final l = controller.meet?.lifter(issue.lifterId);
    final warn = issue.level == IssueLevel.warning;
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: GestureDetector(
        onTap: l == null ? null : () => openLifter(context, l),
        child: Glass(
          radius: 12,
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
          child: Row(
            children: [
              Icon(warn ? Icons.report_problem_rounded : Icons.info_outline_rounded, size: 18, color: warn ? LW.yellow : LW.text3),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l?.name ?? '', style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text(issue.text, style: TextStyle(color: LW.text2, fontSize: 12.5)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CrossCheckView extends StatelessWidget {
  const _CrossCheckView({required this.result, required this.meet});
  final CrossCheckResult result;
  final MeetState meet;

  @override
  Widget build(BuildContext context) {
    final r = result;
    String w(double? v) => v == null ? '—' : tr('{0} kg', [fmtNum(v)]);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(r.allMatch ? Icons.verified_rounded : Icons.report_problem_rounded, color: r.allMatch ? LW.good : LW.yellow, size: 18),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                tr('Matches for {0} of {1} lifters', [r.matching, r.compared]),
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
        Text('${r.page.name} · ${r.page.date}', style: TextStyle(color: LW.text3, fontSize: 12)),
        for (final d in r.differences)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              tr('{0} · {1}: here {2}, OpenPowerlifting {3}', [d.lifter, d.what, w(d.ours), w(d.theirs)]),
              style: TextStyle(color: LW.yellow, fontSize: 12.5),
            ),
          ),
        for (final (here, there) in r.renamed)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              tr('{0} is listed as {1} on OpenPowerlifting (same lifts)', [here, there]),
              style: TextStyle(color: LW.text2, fontSize: 12.5),
            ),
          ),
        if (r.onlyHere.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(tr('Not on OpenPowerlifting: {0}', [r.onlyHere.join(', ')]), style: TextStyle(color: LW.text2, fontSize: 12.5)),
          ),
        if (r.onlyOnOpl.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(tr('Only on OpenPowerlifting: {0}', [r.onlyOnOpl.join(', ')]), style: TextStyle(color: LW.text2, fontSize: 12.5)),
          ),
      ],
    );
  }
}
