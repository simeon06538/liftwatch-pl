import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:skeletonizer/skeletonizer.dart';

import '../data/liftingcast_client.dart';
import '../state/replay_feed.dart';
import 'app.dart';
import 'theme.dart';
import 'widgets.dart';

class MeetPickerScreen extends StatefulWidget {
  const MeetPickerScreen({super.key});

  @override
  State<MeetPickerScreen> createState() => _MeetPickerScreenState();
}

class _MeetPickerScreenState extends State<MeetPickerScreen> {
  final _client = LiftingCastClient();
  final _link = TextEditingController();
  late Future<List<LcMeetSummary>> _meets = _client.fetchMeets();
  String _q = '';

  @override
  void dispose() {
    _link.dispose();
    super.dispose();
  }

  void _openLink() {
    final id = LiftingCastClient.parseMeetId(_link.text);
    if (id == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Paste a liftingcast.com meet link or ID')));
      return;
    }
    MeetScope.read(context).openLiftingCast(id);
  }

  @override
  Widget build(BuildContext context) {
    final c = MeetScope.of(context);
    final today = DateTime.now();
    return Scaffold(
      body: Stack(
        children: [
          const MeshBackground(),
          SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 40),
              children: [
                const Text('LiftWatch', style: TextStyle(fontSize: 40, fontWeight: FontWeight.w900))
                    .animate()
                    .fadeIn(duration: 400.ms)
                    .slideY(begin: 0.2),
                const Text('Every attempt, light and card, and how many lifters out your lifter is.',
                    style: TextStyle(color: LW.text2, fontSize: 15)),
                const SizedBox(height: 20),
                if (c.loading) const LinearProgressIndicator(),
                if (c.error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(c.error!, style: const TextStyle(color: LW.red)),
                  ),
                GestureDetector(
                  onTap: c.loading ? null : () => c.openDemo(),
                  child: Glass(
                    tint: LW.accent,
                    child: Row(
                      children: [
                        const Icon(Icons.play_circle_fill_rounded, size: 40, color: LW.accent2),
                        const SizedBox(width: 14),
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Demo meet', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
                              Text('Bayou Collegiate Cup · simulated live, works offline',
                                  style: TextStyle(color: LW.text2, fontSize: 12.5)),
                            ],
                          ),
                        ),
                        const Icon(Icons.chevron_right_rounded),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                GestureDetector(
                  onTap: c.loading ? null : () => c.openReplay(ReplayFeed.lafayetteCollegiateCup),
                  child: Glass(
                    tint: LW.good,
                    child: const Row(
                      children: [
                        Icon(Icons.replay_circle_filled_rounded, size: 40, color: LW.good),
                        SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Replay: UL Lafayette Collegiate Cup 2026',
                                  style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                              Text('USAPL LA-2026-07 · Nov 14 · real LiftingCast attempts, lights and cards',
                                  style: TextStyle(color: LW.text2, fontSize: 12.5)),
                            ],
                          ),
                        ),
                        Icon(Icons.chevron_right_rounded),
                      ],
                    ),
                  ),
                ),
                const SectionTitle('LiftingCast'),
                Glass(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _link,
                          decoration: const InputDecoration(
                            isDense: true,
                            hintText: 'Paste a LiftingCast meet link or ID',
                            border: OutlineInputBorder(),
                          ),
                          onSubmitted: (_) => _openLink(),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(onPressed: c.loading ? null : _openLink, child: const Text('Open')),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search_rounded),
                    hintText: 'Search meets (USAPL, collegiate, state…)',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (v) => setState(() => _q = v.trim().toLowerCase()),
                ),
                const SizedBox(height: 10),
                FutureBuilder<List<LcMeetSummary>>(
                  future: _meets,
                  builder: (context, snap) {
                    if (snap.hasError) {
                      return Glass(
                        child: Column(
                          children: [
                            Text('Could not load LiftingCast meets: ${snap.error}',
                                style: const TextStyle(color: LW.text2)),
                            TextButton(
                              onPressed: () => setState(() => _meets = _client.fetchMeets()),
                              child: const Text('Retry'),
                            ),
                          ],
                        ),
                      );
                    }
                    final loading = !snap.hasData;
                    final all = snap.data ??
                        List.generate(6, (i) => LcMeetSummary(id: 'm$i', name: 'Loading meet name here', date: today));
                    final cutoff = today.add(const Duration(days: 1));
                    final list = all
                        .where((m) => _q.isEmpty || m.name.toLowerCase().contains(_q))
                        .where((m) => loading || m.date == null || m.date!.isBefore(cutoff))
                        .take(40)
                        .toList();
                    return Skeletonizer(
                      enabled: loading,
                      child: Column(
                        children: [
                          for (final m in list)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: GestureDetector(
                                onTap: loading || c.loading ? null : () => c.openLiftingCast(m.id),
                                child: Glass(
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                  radius: 14,
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(m.name,
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(fontWeight: FontWeight.w700)),
                                            Text(
                                              m.date == null ? '' : _relative(m.date!, today),
                                              style: const TextStyle(color: LW.text3, fontSize: 12),
                                            ),
                                          ],
                                        ),
                                      ),
                                      if (m.date != null &&
                                          m.date!.isBefore(DateTime(today.year, today.month, today.day)))
                                        IconButton(
                                          tooltip: 'Replay this meet',
                                          icon: const Icon(Icons.replay_rounded, color: LW.text2),
                                          onPressed: loading || c.loading ? null : () => c.openReplay(m.id),
                                        ),
                                      const Icon(Icons.chevron_right_rounded, color: LW.text3),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static String _relative(DateTime d, DateTime today) {
    final days = DateTime(today.year, today.month, today.day).difference(DateTime(d.year, d.month, d.day)).inDays;
    final date = '${d.month}/${d.day}/${d.year}';
    if (days == 0) return 'Today · $date';
    if (days == 1) return 'Yesterday · $date';
    if (days > 1) return '$days days ago · $date';
    if (days == -1) return 'Tomorrow · $date';
    return 'In ${-days} days · $date';
  }
}
