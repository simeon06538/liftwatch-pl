import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../engine/lifting_order.dart';
import '../engine/scoring.dart';
import '../models/meet_models.dart';
import 'app.dart';
import 'format.dart';
import 'theme.dart';
import 'widgets.dart';

import '../l10n/l10n.dart';

class OrderScreen extends StatefulWidget {
  const OrderScreen({super.key});

  @override
  State<OrderScreen> createState() => _OrderScreenState();
}

class _OrderScreenState extends State<OrderScreen> {
  int _view = 0;

  @override
  Widget build(BuildContext context) {
    final c = MeetScope.of(context);
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                MeetHeader(title: tr('Order')),
                const SizedBox(height: 8),
                SegmentedButton<int>(
                  segments: [
                    ButtonSegment(value: 0, label: Text(tr('Lifting order')), icon: Icon(Icons.low_priority_rounded)),
                    ButtonSegment(value: 1, label: Text(tr('Scoreboard')), icon: Icon(Icons.grid_on_rounded)),
                  ],
                  selected: {_view},
                  onSelectionChanged: (s) => setState(() => _view = s.first),
                ),
                const SizedBox(height: 10),
                if ((c.meet?.platforms.length ?? 0) > 1) ...[
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final p in c.meet!.platforms)
                          Padding(
                            padding: const EdgeInsetsDirectional.only(end: 8),
                            child: ChoiceChip(
                              label: Text(c.platformLabel(p.id)),
                              selected: p.id == c.platformId,
                              onSelected: (_) => c.selectPlatform(p.id),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
              ],
            ),
          ),
        ),
        if (_view == 0) _OrderList(order: c.order) else const _Scoreboard(),
        const SliverToBoxAdapter(child: SizedBox(height: 120)),
      ],
    );
  }
}

class _OrderList extends StatelessWidget {
  const _OrderList({required this.order});
  final LiftingOrder order;

  @override
  Widget build(BuildContext context) {
    final c = MeetScope.of(context);
    final q = order.queue;
    if (q.isEmpty) {
      return SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(tr('No attempts left on this platform.'), style: TextStyle(color: LW.text2)),
        ),
      );
    }
    // This meet's lifters, numbered by their place in the whole platform's
    // line (raw and equipped lifters sharing a flight both count).
    final rows = <(int, QueueEntry, int)>[];
    var between = 0;
    for (final (i, e) in q.take(80).indexed) {
      if (c.inPart(e.lifter)) {
        rows.add((i, e, between));
        between = 0;
      } else {
        between++;
      }
    }
    final shown = rows.length > 60 ? rows.sublist(0, 60) : rows;
    final other = c.part.equipment == null ? '' : tr(c.part.equipment == 'Raw' ? 'Equipped' : 'Raw');
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      sliver: SliverList.builder(
        itemCount: shown.length,
        itemBuilder: (context, k) {
          final (i, e, skipped) = shown[k];
          final prev = k == 0 ? null : shown[k - 1].$2;
          final newBlock = prev == null || prev.groupIndex != e.groupIndex;
          final watched = c.watched.contains(e.lifter.id);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (newBlock) SectionTitle(tr('{0} · {1} round {2}', [c.sessionAndFlight(e.lifter), e.lift.label, e.round])),
              if (skipped > 0)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6, left: 4),
                  child: Text(
                    trn(skipped, '{0} {1} lifter in between', '{0} {1} lifters in between', [skipped, other]),
                    style: TextStyle(color: LW.text3, fontSize: 11.5),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: GestureDetector(
                  onTap: () => openLifter(context, e.lifter),
                  child: Glass(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    radius: 16,
                    tint: i == 0 ? LW.good : (watched ? LW.yellow : null),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 34,
                          child: Text(
                            i == 0 ? tr('NOW') : '$i',
                            style: TextStyle(
                              color: i == 0 ? LW.good : (i <= 2 ? LW.yellow : LW.text2),
                              fontWeight: FontWeight.w900,
                              fontSize: i == 0 ? 12 : 16,
                              fontFeatures: LW.tabular,
                            ),
                          ),
                        ),
                        TeamDot(team: e.lifter.team),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                e.lifter.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontWeight: FontWeight.w700),
                              ),
                              Text(
                                '${e.lifter.team.isEmpty ? tr('Unattached') : e.lifter.team} · ${e.lifter.weightClass} · ${tr('lot {0}', [e.lifter.lot])}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: LW.text3, fontSize: 11.5),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          e.weight == null ? tr('TBD') : '${e.estimated ? '~' : ''}${fmtNum(e.weight!)}',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                            color: e.estimated ? LW.text2 : LW.text,
                            fontFeatures: LW.tabular,
                          ),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          tooltip: watched ? tr('Stop watching') : tr('Watch'),
                          icon: Icon(watched ? Icons.star_rounded : Icons.star_outline_rounded, color: watched ? LW.yellow : LW.text3),
                          onPressed: () => c.toggleWatch(e.lifter.id),
                        ),
                      ],
                    ),
                  ),
                ),
              ).animate(key: ValueKey(e.ref)).fadeIn(duration: 220.ms),
            ],
          );
        },
      ),
    );
  }
}

class _Scoreboard extends StatelessWidget {
  const _Scoreboard();

  @override
  Widget build(BuildContext context) {
    final c = MeetScope.of(context);
    final meet = c.meet;
    if (meet == null) return const SizedBox.shrink();
    final places = Scoring.places(meet);
    final lifters = meet.lifters.values.where((l) => l.platformId == c.platformId).toList()
      ..sort((a, b) {
        final f = a.flight.compareTo(b.flight);
        if (f != 0) return f;
        final g = Scoring.groupKey(a).compareTo(Scoring.groupKey(b));
        if (g != 0) return g;
        return (places[a.id] ?? 999).compareTo(places[b.id] ?? 999);
      });

    const cell = 50.0;
    Widget head(String t, {double w = cell}) => SizedBox(
      width: w,
      child: Text(
        t,
        textAlign: TextAlign.center,
        style: TextStyle(color: LW.text3, fontSize: 11, fontWeight: FontWeight.w800),
      ),
    );

    return SliverToBoxAdapter(
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Glass(
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  head('#', w: 26),
                  head(tr('LIFTER'), w: 150),
                  for (final l in Lift.values)
                    for (var n = 1; n <= 3; n++) head('${l.short}$n'),
                  head(tr('TOTAL'), w: 62),
                  head(meet.scoring.label, w: 56),
                ],
              ),
              const SizedBox(height: 6),
              for (final l in lifters)
                InkWell(
                  onTap: () => openLifter(context, l),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 26,
                          child: Text(
                            '${places[l.id] ?? '–'}',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: places[l.id] == 1 ? LW.yellow : LW.text2, fontWeight: FontWeight.w800),
                          ),
                        ),
                        SizedBox(
                          width: 150,
                          child: Row(
                            children: [
                              if (c.watched.contains(l.id))
                                Padding(
                                  padding: EdgeInsets.only(right: 4),
                                  child: Icon(Icons.star_rounded, size: 14, color: LW.yellow),
                                ),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      l.shortName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                                    ),
                                    Text('${l.flight} · ${l.gender} ${l.weightClass}', style: TextStyle(color: LW.text3, fontSize: 10.5)),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        for (final lift in Lift.values)
                          for (var n = 1; n <= 3; n++)
                            SizedBox(
                              width: cell,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 2),
                                child: AttemptCell(attempt: l.attempt(lift, n), compact: true),
                              ),
                            ),
                        SizedBox(
                          width: 62,
                          child: Text(
                            Scoring.total(l) > 0 ? fmtNum(Scoring.total(l)) : '–',
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontWeight: FontWeight.w900, fontFeatures: LW.tabular),
                          ),
                        ),
                        SizedBox(
                          width: 56,
                          child: Text(
                            Scoring.hasFullTotal(l) ? fmtDec(Scoring.points(meet, l, Scoring.total(l)), 1) : '–',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: LW.text2, fontFeatures: LW.tabular, fontSize: 12.5),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
