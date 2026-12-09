import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../engine/lifting_order.dart';
import '../engine/scoring_checks.dart';
import '../models/card_rules.dart';
import '../models/meet_models.dart';
import '../state/meet_controller.dart';
import 'app.dart';
import 'compare_sheet.dart';
import 'format.dart';
import 'roster_sheet.dart';
import 'verification_sheet.dart';
import 'theme.dart';
import 'widgets.dart';

import '../l10n/l10n.dart';

class LiveScreen extends StatelessWidget {
  const LiveScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final c = MeetScope.of(context);
    final meet = c.meet;
    if (meet == null) return const SizedBox.shrink();
    final order = c.order;
    // While a result is held on the card, the lifter up next is "on deck".
    final held = c.heldResult(c.platformId) != null;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 120),
      children: [
        MeetHeader(title: tr('Live')),
        const PreMeetBanner(),
        if (meet.note.isNotEmpty && meet.source == MeetSource.replay)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
            child: Text(meet.note, style: TextStyle(color: LW.text3, fontSize: 11.5)),
          ),
        const VerificationStrip(),
        if (meet.platforms.length > 1)
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final p in meet.platforms)
                  Padding(
                    padding: const EdgeInsets.only(right: 8, top: 6),
                    child: ChoiceChip(label: Text(c.platformLabel(p.id)), selected: p.id == c.platformId, onSelected: (_) => c.selectPlatform(p.id)),
                  ),
              ],
            ),
          ),
        const SizedBox(height: 10),
        const _PlatformCard(),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _UpNext(entry: held ? order.current : order.onDeck, label: held ? tr('UP NEXT') : tr('ON DECK'), color: LW.yellow),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _UpNext(
                entry: held ? order.onDeck : order.inTheHole,
                label: held ? tr('ON DECK') : tr('IN THE HOLE'),
                color: LW.orange,
              ),
            ),
          ],
        ),
        SectionTitle(
          tr('Watching · lifters out'),
          trailing: Text('${c.watchedLifters.length}', style: TextStyle(color: LW.text3)),
        ),
        const _WatchedStrip(),
        if (c.speed != null) ...[const SizedBox(height: 16), const _DemoSpeed()],
      ],
    );
  }
}

/// The attempt on the platform: lifter, bar, clock, three lights and cards.
class _PlatformCard extends StatefulWidget {
  const _PlatformCard();

  @override
  State<_PlatformCard> createState() => _PlatformCardState();
}

class _PlatformCardState extends State<_PlatformCard> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(milliseconds: 500), (_) {
      final p = MeetScope.read(context).platform;
      if (mounted && p?.clockState == ClockState.started) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = MeetScope.of(context);
    // The platform as it is: raw and equipped lifters alike.
    final meet = c.platformMeet;
    if (meet == null) return const SizedBox.shrink();
    final platform = c.platform;
    final entry = c.order.current;
    final held = c.heldResult(platform?.id);
    if (held != null && meet.lifter(held.ref.lifterId) != null) {
      return _HeldResultCard(held: held, next: entry);
    }
    if (platform == null || entry == null) {
      return Glass(
        child: SizedBox(
          height: 160,
          child: Center(
            child: Text(tr('Waiting for the next lifter…'), style: TextStyle(color: LW.text2)),
          ),
        ),
      );
    }
    final lifter = entry.lifter;
    final attempt = meet.attemptFor(entry.ref);
    // Referee docs keep the last decision until the next attempt starts, so
    // only show them for the attempt that is actually on the platform.
    final live = platform.liveRefs.isNotEmpty && platform.current == entry.ref;
    final refs = live ? platform.liveRefs : (attempt?.decisions ?? const <RefPosition, RefDecision>{});
    final decided = refs.values.where((d) => d.decided).length;
    final whites = refs.values.where((d) => d.good == true).length;
    final allIn = decided == 3;
    final good = whites >= 2;
    final cards = <CardColor>{for (final d in refs.values) ...d.cards};
    final watched = c.watched.contains(lifter.id);

    return Glass(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
      borderColor: allIn ? (good ? LW.white.withValues(alpha: 0.5) : LW.red.withValues(alpha: 0.6)) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              GestureDetector(
                onTap: () => openLifter(context, lifter),
                child: LifterAvatar(lifter: lifter, size: 46, watched: watched),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: GestureDetector(
                  onTap: () => openLifter(context, lifter),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        lifter.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          TeamDot(team: lifter.team),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              [
                                if (lifter.team.isNotEmpty) lifter.team,
                                if (lifter.weightClass.isNotEmpty)
                                  RegExp(r'^\d').hasMatch(lifter.weightClass) ? tr('{0} kg', [lifter.weightClass]) : lifter.weightClass,
                                tr(lifter.equipment),
                                if (lifter.lot > 0) tr('Lot {0}', [lifter.lot]),
                              ].join(' · '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: LW.text2, fontSize: 12.5),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              if (c.primaryId != null && c.primaryId != lifter.id)
                IconButton(
                  tooltip: tr('Compare with my lifter'),
                  icon: Icon(Icons.compare_arrows_rounded, color: LW.accent2),
                  onPressed: () => showCompareSheet(context, meId: c.primaryId, themId: lifter.id),
                ),
              ClockRing(
                remaining: platform.clockRemaining(DateTime.now()),
                total: platform.clockLength,
                running: platform.clockState == ClockState.started,
              ),
            ],
          ),
          const SizedBox(height: 14),
          // Platform, session and flight; and which meet, when the platform
          // is lifting the other one (raw or equipped).
          Text(
            [
              c.placeLabel(lifter),
              if (!c.inPart(lifter)) tr('{0} meet', [tr(lifter.kind)]),
            ].join(' · ').toUpperCase(),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: c.inPart(lifter) ? LW.text3 : LW.yellow,
              fontWeight: FontWeight.w800,
              fontSize: 10.5,
              letterSpacing: 1.2,
            ),
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${entry.lift.label.toUpperCase()} · ${tr('ATTEMPT {0}', [entry.round])}${entry.estimated && entry.weight != null ? ' · ${tr('ESTIMATE')}' : ''}',
                    style: TextStyle(color: LW.accent2, fontWeight: FontWeight.w800, fontSize: 12, letterSpacing: 1.3),
                  ),
                  Text(
                    entry.weight == null ? tr('TBD') : '${entry.estimated ? '~' : ''}${fmtNum(entry.weight!)}',
                    style: const TextStyle(fontSize: 56, fontWeight: FontWeight.w900, height: 1.0, fontFeatures: LW.tabular),
                  ).animate(key: ValueKey(entry.ref)).fadeIn(duration: 300.ms).slideX(begin: 0.08),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(left: 6, bottom: 8),
                child: Text(
                  meet.unitLabel,
                  style: TextStyle(color: LW.text2, fontSize: 18, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          if (entry.weight != null) BarLoading(weight: entry.weight!, barAndCollars: platform.barAndCollars, kg: meet.isKg),
          const SizedBox(height: 12),
          LightsRow(decisions: refs, size: 58),
          const SizedBox(height: 8),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 250),
            child: allIn
                ? _ResultBanner(
                    key: ValueKey('${entry.ref}$good'),
                    good: good,
                    lift: entry.lift,
                    cards: cards,
                    jury: attempt?.juryOverride ?? false,
                  )
                : Center(
                    key: const ValueKey('wait'),
                    child: Text(
                      platform.clockState == ClockState.started
                          ? tr('Bar is loaded · clock running')
                          : decided > 0
                          ? tr('Referees deciding…')
                          : tr('Waiting for the lifter'),
                      style: TextStyle(color: LW.text2, fontSize: 13),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

/// The attempt just decided, kept on the card for a few seconds after the
/// scoring table moves on: its lights flash, the result and card reasons
/// stay readable, and a bar counts down to the next lifter.
class _HeldResultCard extends StatelessWidget {
  const _HeldResultCard({required this.held, required this.next});
  final HeldResult held;
  final QueueEntry? next;

  @override
  Widget build(BuildContext context) {
    final c = MeetScope.of(context);
    final meet = c.platformMeet;
    if (meet == null) return const SizedBox.shrink();
    final lifter = meet.lifter(held.ref.lifterId)!;
    final attempt = meet.attemptFor(held.ref);
    final lights = held.lights;
    final whites = lights.values.where((d) => d.good == true).length;
    final good = lights.values.where((d) => d.decided).length == 3 ? whites >= 2 : (attempt?.isGood ?? false);
    final cards = <CardColor>{for (final d in lights.values) ...d.cards};
    final issues = ScoringChecks.forAttempt(meet, held.ref).where((i) => i.level == IssueLevel.warning).toList();
    final now = DateTime.now();
    final left = held.until.difference(now);
    final n = next;
    return Glass(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
      borderColor: good ? LW.white.withValues(alpha: 0.6) : LW.red.withValues(alpha: 0.7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              GestureDetector(
                onTap: () => openLifter(context, lifter),
                child: LifterAvatar(lifter: lifter, size: 46, watched: c.watched.contains(lifter.id)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      lifter.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
                    ),
                    Text(
                      tr('{0} · ATTEMPT {1}', [held.ref.lift.label.toUpperCase(), held.ref.number]),
                      style: TextStyle(color: LW.accent2, fontWeight: FontWeight.w800, fontSize: 12, letterSpacing: 1.1),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(color: LW.accent2.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(8)),
                child: Text(
                  tr('RESULT'),
                  style: TextStyle(color: LW.accent2, fontSize: 10.5, fontWeight: FontWeight.w900, letterSpacing: 1.2),
                ),
              ),
            ],
          ),
          if (attempt?.weight != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                fmtW(meet, attempt!.weight!),
                style: const TextStyle(fontSize: 40, fontWeight: FontWeight.w900, height: 1.0, fontFeatures: LW.tabular),
              ),
            ),
          const SizedBox(height: 14),
          if (lights.isNotEmpty)
            LightsRow(
              decisions: lights,
              size: 58,
            ).animate(key: ValueKey(held.ref), onPlay: (a) => a.repeat(reverse: true)).fade(begin: 1, end: 0.45, duration: 400.ms),
          const SizedBox(height: 10),
          _ResultBanner(
            key: ValueKey('held${held.ref}'),
            good: good,
            lift: held.ref.lift,
            cards: cards,
            jury: attempt?.juryOverride ?? false,
          ),
          for (final i in issues)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('⚠ ${i.text}', style: TextStyle(color: LW.yellow, fontSize: 12)),
            ),
          const SizedBox(height: 12),
          TweenAnimationBuilder<double>(
            key: ValueKey('bar${held.ref}'),
            tween: Tween(begin: held.remaining(now), end: 0),
            duration: left.isNegative ? Duration.zero : left,
            builder: (_, v, _) => ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(value: v, minHeight: 5, color: good ? LW.white : LW.red, backgroundColor: LW.glassBorder),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            n == null
                ? tr('That was the last attempt on this platform.')
                : '${tr('Next: {0} · {1} {2}', [n.lifter.name, n.lift.label, n.round])}'
                      '${n.weight == null ? '' : ' · ${n.estimated ? '~' : ''}${fmtW(meet, n.weight!)}'}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: LW.text2, fontSize: 12.5),
          ),
        ],
      ),
    );
  }
}

class _ResultBanner extends StatelessWidget {
  const _ResultBanner({super.key, required this.good, required this.lift, required this.cards, required this.jury});
  final bool good;
  final Lift lift;
  final Set<CardColor> cards;
  final bool jury;

  @override
  Widget build(BuildContext context) {
    final color = good ? LW.white : LW.red;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: good ? 0.12 : 0.16),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Column(
        children: [
          Text(
            good ? tr('GOOD LIFT') : tr('NO LIFT'),
            style: TextStyle(color: color, fontWeight: FontWeight.w900, fontSize: 20, letterSpacing: 2),
          ),
          if (jury) Text(tr('Jury overturned the referees'), style: TextStyle(color: LW.yellow, fontSize: 12)),
          for (final card in cards)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  CardChip(card: card, width: 10, height: 14),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      '${CardRules.colorName(card)}: ${CardRules.reasonIn(MeetScope.of(context).platformMeet?.federation ?? '', lift, card)}',
                      style: TextStyle(color: LW.text, fontSize: 12.5),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    ).animate().scale(begin: const Offset(0.94, 0.94), duration: 220.ms, curve: Curves.easeOutBack).fadeIn();
  }
}

class _UpNext extends StatelessWidget {
  const _UpNext({required this.entry, required this.label, required this.color});
  final QueueEntry? entry;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final meet = MeetScope.of(context).meet;
    final e = entry;
    if (meet == null) return const SizedBox.shrink();
    return GestureDetector(
      onTap: e == null ? null : () => openLifter(context, e.lifter),
      child: Glass(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: TextStyle(color: color, fontSize: 10.5, fontWeight: FontWeight.w800, letterSpacing: 1.2),
            ),
            const SizedBox(height: 6),
            Text(
              e?.lifter.name ?? '—',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
            ),
            const SizedBox(height: 2),
            Text(
              e == null
                  ? ''
                  : '${e.lift.short}${e.round} · ${e.weight == null ? tr('TBD') : '${e.estimated ? '~' : ''}${fmtW(meet, e.weight!)}'}',
              style: TextStyle(color: LW.text2, fontSize: 12.5, fontFeatures: LW.tabular),
            ),
          ],
        ),
      ),
    );
  }
}

class _WatchedStrip extends StatelessWidget {
  const _WatchedStrip();

  @override
  Widget build(BuildContext context) {
    final c = MeetScope.of(context);
    final list = c.watchedLifters;
    if (list.isEmpty) {
      return Glass(
        child: Text(tr('Star lifters in the Order tab to see how many lifters out they are.'), style: TextStyle(color: LW.text2)),
      );
    }
    final meet = c.meet;
    if (meet == null) return const SizedBox.shrink();
    return SizedBox(
      // Taller with larger text sizes.
      height: MediaQuery.textScalerOf(context).scale(140).clamp(140.0, 190.0),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: list.length,
        separatorBuilder: (_, _) => const SizedBox(width: 10),
        itemBuilder: (context, i) {
          final l = list[i];
          final out = c.liftersOut(l);
          final next = c.nextFor(l);
          final est = c.orderFor(l.platformId).isEstimate(l.id);
          final later = c.laterSession(l);
          return GestureDetector(
            onTap: () => openLifter(context, l),
            child: SizedBox(
              width: 168,
              child: Glass(
                padding: const EdgeInsets.all(12),
                tint: l.id == c.primaryId ? LW.accent : null,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        LifterAvatar(lifter: l, size: 26, watched: true),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            l.shortName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                      ],
                    ),
                    const Spacer(),
                    // "~118 OUT" before a meet starts: shrink rather than overflow.
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: OutBadge(
                        out: out,
                        estimated: est,
                        big: true,
                        session: later?.label,
                      ).animate(key: ValueKey(out)).shimmer(duration: 700.ms, color: Colors.white24),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      next == null
                          ? tr('Finished')
                          : later != null
                          ? later.detail
                          : '${next.lift.short}${next.round} ${next.weight == null ? tr('TBD') : fmtW(meet, next.weight!)}'
                                '${out != null && out > 0 ? ' · ~${LiftingOrder.estimateWait(out).inMinutes}m' : ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: LW.text2, fontSize: 12, fontFeatures: LW.tabular),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _DemoSpeed extends StatelessWidget {
  const _DemoSpeed();

  @override
  Widget build(BuildContext context) {
    final c = MeetScope.of(context);
    final speed = c.speed ?? 1;
    final replay = c.replayFeed;
    return Glass(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(replay == null ? tr('Simulation speed') : tr('Replay speed'), style: TextStyle(color: LW.text2, fontSize: 12)),
          if (replay != null) ...[
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: replay.totalAttempts == 0 ? 0 : replay.revealedAttempts / replay.totalAttempts,
                minHeight: 6,
                backgroundColor: LW.faint(0.13),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              tr('{0} of {1} real attempts replayed', [replay.revealedAttempts, replay.totalAttempts]),
              style: TextStyle(color: LW.text3, fontSize: 11.5),
            ),
          ],
          Row(
            children: [
              Expanded(
                child: Slider.adaptive(value: speed, min: 0.25, max: 4, divisions: 15, label: '${fmtDec(speed, 2)}×', onChanged: c.setSpeed),
              ),
              Text('${fmtDec(speed, 2)}×', style: const TextStyle(fontFeatures: LW.tabular)),
            ],
          ),
        ],
      ),
    );
  }
}
