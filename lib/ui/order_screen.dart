import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../engine/lifting_order.dart';
import '../engine/scoring.dart';
import '../models/meet_models.dart';
import 'app.dart';
import 'format.dart';
import 'theme.dart';
import 'widgets.dart';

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
                const MeetHeader(title: 'Order'),
                const SizedBox(height: 8),
                SegmentedButton<int>(
                  segments: const [
                    ButtonSegment(value: 0, label: Text('Lifting order'), icon: Icon(Icons.low_priority_rounded)),
                    ButtonSegment(value: 1, label: Text('Scoreboard'), icon: Icon(Icons.grid_on_rounded)),
                  ],
                  selected: {_view},
                  onSelectionChanged: (s) => setState(() => _view = s.first),
                ),
                const SizedBox(height: 10),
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
      return const SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text('No attempts left on this platform.', style: TextStyle(color: LW.text2)),
        ),
      );
    }
    final shown = q.length > 60 ? q.sublist(0, 60) : q;
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      sliver: SliverList.builder(
        itemCount: shown.length,
        itemBuilder: (context, i) {
          final e = shown[i];
          final prev = i == 0 ? null : shown[i - 1];
          final newBlock = prev == null || prev.groupIndex != e.groupIndex;
          final watched = c.watched.contains(e.lifter.id);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (newBlock)
                SectionTitle('Flight ${e.lifter.flight} · ${e.lift.label} round ${e.round}'),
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
                            i == 0 ? 'NOW' : '$i',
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
                              Text(e.lifter.name,
                                  maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                              Text(
                                '${e.lifter.team.isEmpty ? 'Unattached' : e.lifter.team} · ${e.lifter.weightClass} · lot ${e.lifter.lot}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: LW.text3, fontSize: 11.5),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          e.weight == null ? 'TBD' : '${e.estimated ? '~' : ''}${fmtNum(e.weight!)}',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                            color: e.estimated ? LW.text2 : LW.text,
                            fontFeatures: LW.tabular,
                          ),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          tooltip: watched ? 'Stop watching' : 'Watch',
                          icon: Icon(watched ? Icons.star_rounded : Icons.star_outline_rounded,
                              color: watched ? LW.yellow : LW.text3),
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
    final meet = c.meet!;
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
          child: Text(t,
              textAlign: TextAlign.center,
              style: const TextStyle(color: LW.text3, fontSize: 11, fontWeight: FontWeight.w800)),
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
              Row(children: [
                head('#', w: 26),
                head('LIFTER', w: 150),
                for (final l in Lift.values)
                  for (var n = 1; n <= 3; n++) head('${l.short}$n'),
                head('TOTAL', w: 62),
                head('DOTS', w: 56),
              ]),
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
                          child: Text('${places[l.id] ?? '–'}',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                  color: places[l.id] == 1 ? LW.yellow : LW.text2, fontWeight: FontWeight.w800)),
                        ),
                        SizedBox(
                          width: 150,
                          child: Row(
                            children: [
                              if (c.watched.contains(l.id))
                                const Padding(
                                  padding: EdgeInsets.only(right: 4),
                                  child: Icon(Icons.star_rounded, size: 14, color: LW.yellow),
                                ),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(l.shortName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                                    Text('${l.flight} · ${l.gender} ${l.weightClass}',
                                        style: const TextStyle(color: LW.text3, fontSize: 10.5)),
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
                            Scoring.hasFullTotal(l)
                                ? Scoring.dots(meet.toKg(Scoring.total(l)), l.bodyweight == null ? null : meet.toKg(l.bodyweight!), l.gender)
                                    .toStringAsFixed(1)
                                : '–',
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: LW.text2, fontFeatures: LW.tabular, fontSize: 12.5),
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
