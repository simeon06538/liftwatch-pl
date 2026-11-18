import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../engine/scoring.dart';
import 'app.dart';
import 'format.dart';
import 'theme.dart';
import 'widgets.dart';

class TeamEntry {
  const TeamEntry(this.name, this.entries);
  final String name;
  final int entries;
}

/// Teams seen on LiftingCast, bundled from a scan of recent meets.
Future<List<TeamEntry>> loadTeamDirectory() async {
  final raw = await rootBundle.loadString('assets/teams.json');
  final json = jsonDecode(raw) as Map<String, dynamic>;
  return [
    for (final t in (json['teams'] as List).cast<Map>())
      TeamEntry(t['name'] as String, (t['entries'] as num).toInt()),
  ];
}

class TeamsScreen extends StatefulWidget {
  const TeamsScreen({super.key});

  @override
  State<TeamsScreen> createState() => _TeamsScreenState();
}

class _TeamsScreenState extends State<TeamsScreen> {
  int _view = 0;
  String _q = '';
  late final Future<List<TeamEntry>> _directory = loadTeamDirectory();

  @override
  Widget build(BuildContext context) {
    final c = MeetScope.of(context);
    final meet = c.meet!;
    final points = Scoring.teamPoints(meet);
    final places = Scoring.places(meet);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 120),
      children: [
        const MeetHeader(title: 'Teams'),
        const SizedBox(height: 8),
        SegmentedButton<int>(
          segments: const [
            ButtonSegment(value: 0, label: Text('This meet'), icon: Icon(Icons.leaderboard_rounded)),
            ButtonSegment(value: 1, label: Text('LiftingCast teams'), icon: Icon(Icons.travel_explore_rounded)),
          ],
          selected: {_view},
          onSelectionChanged: (s) => setState(() => _view = s.first),
        ),
        const SizedBox(height: 10),
        if (_view == 0) ...[
          if (points.isEmpty)
            const Glass(child: Text('No team names entered for this meet.', style: TextStyle(color: LW.text2))),
          for (var i = 0; i < points.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Glass(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                radius: 18,
                child: Theme(
                  data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                  child: ExpansionTile(
                    leading: CircleAvatar(
                      radius: 16,
                      backgroundColor: LW.team(points[i].key).withValues(alpha: 0.25),
                      child: Text('${i + 1}',
                          style: TextStyle(color: LW.team(points[i].key), fontWeight: FontWeight.w900)),
                    ),
                    title: Text(points[i].key, style: const TextStyle(fontWeight: FontWeight.w800)),
                    subtitle: Text(
                      '${meet.lifters.values.where((l) => l.team.trim() == points[i].key).length} lifters',
                      style: const TextStyle(color: LW.text3, fontSize: 12),
                    ),
                    trailing: Text('${points[i].value} pts',
                        style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16, fontFeatures: LW.tabular)),
                    children: [
                      for (final l in meet.lifters.values.where((l) => l.team.trim() == points[i].key))
                        ListTile(
                          dense: true,
                          onTap: () => openLifter(context, l),
                          leading: LifterAvatar(lifter: l, size: 28, watched: c.watched.contains(l.id)),
                          title: Text(l.name),
                          subtitle: Text('${l.gender} ${l.weightClass} · place ${places[l.id] ?? '–'}'),
                          trailing: Text(Scoring.total(l) > 0 ? fmtW(meet, Scoring.total(l)) : '–',
                              style: const TextStyle(fontWeight: FontWeight.w700, fontFeatures: LW.tabular)),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          const Padding(
            padding: EdgeInsets.only(top: 6, left: 4),
            child: Text('Live standings: points by current place in each class (12-9-8-7-6-5-4-3-2-1), using totals so far.',
                style: TextStyle(color: LW.text3, fontSize: 11.5)),
          ),
        ] else
          FutureBuilder<List<TeamEntry>>(
            future: _directory,
            builder: (context, snap) {
              if (!snap.hasData) {
                return const Padding(
                  padding: EdgeInsets.all(30),
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              final inMeet = meet.teams.map((t) => t.toLowerCase()).toSet();
              final list = snap.data!
                  .where((t) => _q.isEmpty || t.name.toLowerCase().contains(_q))
                  .toList();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search_rounded),
                      hintText: 'Search 290+ teams (e.g. LSU, Flexx, Challenge)',
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (v) => setState(() => _q = v.trim().toLowerCase()),
                  ),
                  const SizedBox(height: 8),
                  Text('${list.length} teams · from 40 recent LiftingCast meets',
                      style: const TextStyle(color: LW.text3, fontSize: 11.5)),
                  const SizedBox(height: 6),
                  for (final t in list.take(150))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Glass(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        radius: 14,
                        child: Row(
                          children: [
                            TeamDot(team: t.name, size: 10),
                            const SizedBox(width: 10),
                            Expanded(child: Text(t.name, style: const TextStyle(fontWeight: FontWeight.w700))),
                            if (inMeet.contains(t.name.toLowerCase()))
                              const Padding(
                                padding: EdgeInsets.only(right: 8),
                                child: Chip(
                                  label: Text('In this meet'),
                                  visualDensity: VisualDensity.compact,
                                ),
                              ),
                            Text('${t.entries} entries', style: const TextStyle(color: LW.text3, fontSize: 12)),
                          ],
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
      ],
    );
  }
}
