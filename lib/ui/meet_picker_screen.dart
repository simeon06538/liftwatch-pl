import 'dart:async';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:skeletonizer/skeletonizer.dart';

import 'package:flutter/services.dart' show rootBundle;

import '../data/liftingcast_client.dart';
import '../data/meet_directory.dart';
import '../data/opl_meets.dart';
import '../models/meet_models.dart';
import '../state/replay_feed.dart';
import 'app.dart';
import 'opl_results_sheet.dart';
import 'roster_sheet.dart';
import 'theme.dart';
import 'widgets.dart';

class MeetPickerScreen extends StatefulWidget {
  const MeetPickerScreen({super.key, this.directory});

  /// Injected in tests; otherwise built from LiftingCast's meet list and
  /// OpenPowerlifting (bundled index plus its latest meets).
  final MeetDirectory? directory;

  @override
  State<MeetPickerScreen> createState() => _MeetPickerScreenState();
}

class _MeetPickerScreenState extends State<MeetPickerScreen> {
  final _client = LiftingCastClient();
  final _opl = OplMeetsClient();
  final _link = TextEditingController();
  late final MeetDirectory _dir = widget.directory ??
      MeetDirectory(
        fetch: _client.fetchMeets,
        loadIndex: () async => compute(OplMeetIndex.parse, await rootBundle.loadString('assets/opl_meets.tsv')),
        fetchOplRecent: _opl.fetchRecent,
        probeEndDate: (id, start) async => (await _client.fetchSchedule(id, start))?.endDate,
      );
  Timer? _tick;
  String _q = '';
  MeetFilter _filter = MeetFilter.all;
  MeetBucket? _bucket;
  int? _year;
  int _limit = 30;

  @override
  void initState() {
    super.initState();
    _dir.addListener(_changed);
    unawaited(_dir.start());
    // Keeps "updated 20 s ago" current.
    _tick = Timer.periodic(const Duration(seconds: 10), (_) => _changed());
  }

  @override
  void dispose() {
    _tick?.cancel();
    _dir.removeListener(_changed);
    if (widget.directory == null) _dir.dispose();
    _client.close();
    _opl.close();
    _link.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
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

  /// Today when there are meets today, otherwise the most recent past ones.
  MeetBucket get _activeBucket {
    if (_bucket != null) return _bucket!;
    return _dir.countIn(MeetBucket.today, query: _q, filter: _filter) > 0 ? MeetBucket.today : MeetBucket.past;
  }

  int? get _yearFor => _activeBucket == MeetBucket.past ? _year : null;

  void _openListing(MeetListing m) {
    final c = MeetScope.read(context);
    if (m.days.length > 1) {
      c.openMultiDay(name: m.name, days: m.days, opl: m.opl);
    } else if (m.lc != null) {
      c.openLiftingCast(m.lc!.id, opl: m.opl);
    } else if (m.opl != null) {
      showOplResults(context, m.opl!, directory: _dir);
    }
  }

  void _replay(MeetListing m, Lift? from, {LcMeetSummary? day}) {
    final c = MeetScope.read(context);
    if (day != null || m.days.isNotEmpty) {
      c.openReplay((day ?? m.days.first).id, startAt: from, opl: m.opl);
    } else if (m.lc != null) {
      c.openReplay(m.lc!.id, startAt: from, opl: m.opl);
    } else if (m.opl != null) {
      c.openOplReplay(m.opl!, startAt: from);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = MeetScope.of(context);
    final bucket = _activeBucket;
    final meets = _dir.list(bucket: bucket, query: _q, filter: _filter, year: _yearFor);
    final busy = c.loading;
    return Scaffold(
      body: Stack(
        children: [
          const MeshBackground(),
          SafeArea(
            child: RefreshIndicator(
              onRefresh: () => _dir.refresh(all: true),
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 20, 16, 40),
                children: [
                  const Text('LiftWatch', style: TextStyle(fontSize: 40, fontWeight: FontWeight.w900))
                      .animate()
                      .fadeIn(duration: 400.ms)
                      .slideY(begin: 0.2),
                  const Text('Every attempt, light and card, and how many lifters out your lifter is.',
                      style: TextStyle(color: LW.text2, fontSize: 15)),
                  const SizedBox(height: 20),
                  if (busy) const LinearProgressIndicator(),
                  if (c.error != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Text(c.error!, style: const TextStyle(color: LW.red)),
                    ),
                  _FeatureCard(
                    icon: Icons.play_circle_fill_rounded,
                    color: LW.accent2,
                    tint: LW.accent,
                    title: 'Demo meet',
                    subtitle: 'Bayou Collegiate Cup · simulated live, works offline',
                    onTap: busy ? null : () => c.openDemo(),
                  ),
                  const SizedBox(height: 10),
                  _FeatureCard(
                    icon: Icons.replay_circle_filled_rounded,
                    color: LW.good,
                    tint: LW.good,
                    title: 'Replay: UL Lafayette Collegiate Cup 2026',
                    subtitle: 'USAPL LA-2026-07 · Nov 14 · real LiftingCast attempts, lights and cards',
                    onTap: busy ? null : () => c.openReplay(ReplayFeed.lafayetteCollegiateCup),
                  ),
                  const SizedBox(height: 10),
                  _FeatureCard(
                    icon: Icons.groups_rounded,
                    color: LW.yellow,
                    tint: LW.yellow,
                    title: 'Scout a roster',
                    subtitle: 'Paste names or a link to a line-up · each lifter\'s OpenPowerlifting history and forecast',
                    onTap: busy ? null : () => showRosterImport(context),
                  ),
                  SectionTitle('Meets', trailing: _SyncStatus(dir: _dir)),
                  Text(
                    'Live from LiftingCast${_dir.oplCount > 0 ? ' · ${_fmtCount(_dir.oplCount)} past meets since ${_dir.oplSince.isEmpty ? 2016 : _dir.oplSince.substring(0, 4)} from OpenPowerlifting' : ''}',
                    style: const TextStyle(color: LW.text3, fontSize: 12),
                  ),
                  const SizedBox(height: 8),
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
                        FilledButton(onPressed: busy ? null : _openLink, child: const Text('Open')),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search_rounded),
                      hintText: 'Search ${_dir.count > 0 ? '${_fmtCount(_dir.count)} ' : ''}meets (name, federation, state…)',
                      border: const OutlineInputBorder(),
                    ),
                    onChanged: (v) => setState(() {
                      _q = v.trim().toLowerCase();
                      _limit = 30;
                    }),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 36,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        if (bucket == MeetBucket.past && _dir.years.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: PopupMenuButton<int>(
                              tooltip: 'Year',
                              initialValue: _year ?? 0,
                              onSelected: (y) => setState(() {
                                _year = y == 0 ? null : y;
                                _limit = 30;
                              }),
                              itemBuilder: (_) => [
                                const PopupMenuItem(value: 0, child: Text('All years')),
                                for (final y in _dir.years) PopupMenuItem(value: y, child: Text('$y')),
                              ],
                              child: Chip(
                                visualDensity: VisualDensity.compact,
                                avatar: const Icon(Icons.calendar_month_rounded, size: 16),
                                label: Text(_year == null ? 'All years' : '$_year'),
                              ),
                            ),
                          ),
                        for (final f in MeetFilter.values)
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ChoiceChip(
                              label: Text(f.label),
                              selected: _filter == f,
                              visualDensity: VisualDensity.compact,
                              onSelected: (_) => setState(() {
                                _filter = f;
                                _limit = 30;
                              }),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  SegmentedButton<MeetBucket>(
                    showSelectedIcon: false,
                    segments: [
                      for (final b in MeetBucket.values)
                        ButtonSegment(
                          value: b,
                          label: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              '${b.label} ${_dir.loaded ? _fmtCount(_dir.countIn(b, query: _q, filter: _filter, year: b == MeetBucket.past ? _year : null)) : ''}'.trim(),
                              maxLines: 1,
                            ),
                          ),
                        ),
                    ],
                    selected: {bucket},
                    onSelectionChanged: (s) => setState(() {
                      _bucket = s.first;
                      _limit = 30;
                    }),
                  ),
                  const SizedBox(height: 10),
                  if (_dir.error != null && _dir.loaded)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text('Offline · showing meets saved on this device',
                          style: TextStyle(color: LW.yellow.withValues(alpha: 0.9), fontSize: 12)),
                    ),
                  if (_dir.error != null && !_dir.loaded)
                    Glass(
                      child: Column(
                        children: [
                          Text('Could not load LiftingCast meets: ${_dir.error}',
                              style: const TextStyle(color: LW.text2)),
                          TextButton(onPressed: _dir.refresh, child: const Text('Retry')),
                        ],
                      ),
                    )
                  else if (!_dir.loaded)
                    Skeletonizer(
                      child: Column(
                        children: [
                          for (var i = 0; i < 6; i++)
                            _MeetRow(
                              meet: MeetListing(id: 'm$i', name: 'Loading meet name here', date: DateTime.now()),
                              bucket: MeetBucket.past,
                            ),
                        ],
                      ),
                    )
                  else if (meets.isEmpty)
                    Glass(
                      child: Text(
                        _q.isEmpty && _filter == MeetFilter.all
                            ? 'No ${bucket.label.toLowerCase()} meets right now.'
                            : 'No ${bucket.label.toLowerCase()} meets match. Try another tab.',
                        style: const TextStyle(color: LW.text2),
                      ),
                    )
                  else ...[
                    for (final m in meets.take(_limit))
                      _MeetRow(
                        meet: m,
                        bucket: bucket,
                        isNew: _dir.isNew(m),
                        savedOnly: _dir.isSavedOnly(m),
                        onOpen: busy || (m.lc == null && m.days.isEmpty) ? null : () => _openListing(m),
                        onReplay: busy ? null : (from) => _replay(m, from),
                        onReplayDay: busy ? null : (d) => _replay(m, null, day: d),
                        onResults: m.opl == null ? null : () => showOplResults(context, m.opl!, directory: _dir),
                      ),
                    if (meets.length > _limit)
                      TextButton(
                        onPressed: () => setState(() => _limit += 30),
                        child: Text('Show more (${_fmtCount(meets.length - _limit)} left)'),
                      ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FeatureCard extends StatelessWidget {
  const _FeatureCard({
    required this.icon,
    required this.color,
    required this.tint,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final Color tint;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Glass(
          tint: tint,
          child: Row(
            children: [
              Icon(icon, size: 40, color: color),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16.5)),
                    Text(subtitle, style: const TextStyle(color: LW.text2, fontSize: 12.5)),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded),
            ],
          ),
        ),
      );
}

/// "● Live list · updated 20 s ago" with a refresh button.
class _SyncStatus extends StatelessWidget {
  const _SyncStatus({required this.dir});
  final MeetDirectory dir;

  @override
  Widget build(BuildContext context) {
    final at = dir.lastUpdated;
    final ok = dir.error == null && at != null;
    final ago = at == null ? null : DateTime.now().difference(at);
    final text = dir.refreshing
        ? 'Updating…'
        : !ok
            ? (dir.loaded ? 'Offline' : 'Connecting…')
            : ago!.inSeconds < 10
                ? 'Updated just now'
                : ago.inMinutes < 1
                    ? 'Updated ${ago.inSeconds} s ago'
                    : 'Updated ${ago.inMinutes} min ago';
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(shape: BoxShape.circle, color: ok ? LW.good : LW.yellow),
        )
            .animate(onPlay: (a) => a.repeat(reverse: true))
            .fade(begin: 1, end: 0.3, duration: 1100.ms),
        const SizedBox(width: 6),
        Text(
          dir.newCount > 0 ? '$text · ${dir.newCount} new' : text,
          style: const TextStyle(color: LW.text2, fontSize: 11.5),
        ),
        SizedBox(
          width: 34,
          height: 30,
          child: IconButton(
            tooltip: 'Refresh now (LiftingCast every minute, OpenPowerlifting every 6 hours)',
            padding: EdgeInsets.zero,
            iconSize: 18,
            onPressed: dir.refreshing ? null : () => dir.refresh(all: true),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ),
      ],
    );
  }
}

class _MeetRow extends StatelessWidget {
  const _MeetRow({
    required this.meet,
    required this.bucket,
    this.isNew = false,
    this.savedOnly = false,
    this.onOpen,
    this.onReplay,
    this.onResults,
    this.onReplayDay,
  });

  final MeetListing meet;
  final void Function(LcMeetSummary day)? onReplayDay;
  final MeetBucket bucket;
  final bool isNew;
  final bool savedOnly;
  final VoidCallback? onOpen;
  final void Function(Lift? from)? onReplay;
  final VoidCallback? onResults;

  @override
  Widget build(BuildContext context) {
    final replayable = bucket != MeetBucket.upcoming && meet.canReplay;
    final details = [
      meet.date == null
          ? 'Date not set'
          : meet.multiDay
              ? '${dateRange(meet.date!, meet.endDate ?? meet.days.last.date!)} · ${meet.dayCount} days'
              : relativeDate(meet.date!, DateTime.now()),
      if (meet.federation.isNotEmpty) meet.federation,
      if (meet.location.isNotEmpty) meet.location,
      if (meet.lifters > 0) '${meet.lifters} lifters',
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: GestureDetector(
        onTap: onOpen ?? onResults,
        child: Glass(
          padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
          radius: 14,
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(meet.name,
                        maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        if (isNew) const _Pill('NEW', LW.good),
                        if (bucket == MeetBucket.today) const _Pill('TODAY', LW.red),
                        if (savedOnly) const _Pill('SAVED', LW.text3),
                        if (meet.multiDay) _Pill('${meet.dayCount} DAYS', LW.accent),
                        if (meet.lc == null && meet.days.isEmpty) const _Pill('OPL', LW.accent2),
                        if (meet.lc == null && meet.days.isEmpty && !meet.oplReplayable) const _Pill('RESULTS', LW.text3),
                        Flexible(
                          child: Text(
                            details,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: LW.text3, fontSize: 12),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (replayable) ...[
                const SizedBox(width: 6),
                FilledButton.tonalIcon(
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  onPressed: onReplay == null ? null : () => onReplay!(null),
                  icon: const Icon(Icons.replay_rounded, size: 18),
                  label: const Text('Replay'),
                ),
                PopupMenuButton<String>(
                  tooltip: 'Replay from…',
                  enabled: onReplay != null,
                  icon: const Icon(Icons.more_vert_rounded, color: LW.text2, size: 20),
                  onSelected: (v) => switch (v) {
                    'bench' => onReplay?.call(Lift.bench),
                    'deadlift' => onReplay?.call(Lift.deadlift),
                    'results' => onResults?.call(),
                    _ when v.startsWith('day:') => onReplayDay?.call(meet.days[int.parse(v.substring(4))]),
                    _ => null,
                  },
                  itemBuilder: (_) => [
                    if (meet.days.length > 1)
                      for (var i = 0; i < meet.days.length; i++)
                        PopupMenuItem(value: 'day:$i', child: Text('Replay day ${MeetDirectory.dayOf(meet.days[i].name)?.$2 ?? i + 1}'))
                    else ...[
                      const PopupMenuItem(value: 'bench', child: Text('Replay from bench')),
                      const PopupMenuItem(value: 'deadlift', child: Text('Replay from deadlift')),
                    ],
                    if (meet.opl != null) const PopupMenuItem(value: 'results', child: Text('Results (OpenPowerlifting)')),
                  ],
                ),
              ] else if (meet.lc == null && meet.opl != null)
                TextButton(onPressed: onResults, child: const Text('Results'))
              else
                const Padding(
                  padding: EdgeInsets.only(right: 6),
                  child: Icon(Icons.chevron_right_rounded, color: LW.text3),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill(this.text, this.color);
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(right: 6),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.18),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: color.withValues(alpha: 0.5)),
        ),
        child: Text(text, style: TextStyle(color: color, fontSize: 9.5, fontWeight: FontWeight.w900, letterSpacing: 0.8)),
      );
}

/// "Nov 20–22", "Nov 30–Dec 1".
String dateRange(DateTime a, DateTime b) {
  const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  if (a.year == b.year && a.month == b.month && a.day == b.day) return '${m[a.month - 1]} ${a.day}';
  if (a.month == b.month && a.year == b.year) return '${m[a.month - 1]} ${a.day}–${b.day}';
  return '${m[a.month - 1]} ${a.day}–${m[b.month - 1]} ${b.day}';
}

/// 40986 → "40,986".
String _fmtCount(int n) => n.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');

/// "Yesterday · 11/16/2026", "3 days ago · …", "In 4 days · …".
String relativeDate(DateTime d, DateTime today) {
  final days = DateTime(today.year, today.month, today.day).difference(DateTime(d.year, d.month, d.day)).inDays;
  final date = '${d.month}/${d.day}/${d.year}';
  // Older or further off than a few weeks: the date alone reads better.
  if (days.abs() > 45) return date;
  if (days == 0) return 'Today · $date';
  if (days == 1) return 'Yesterday · $date';
  if (days > 1) return '$days days ago · $date';
  if (days == -1) return 'Tomorrow · $date';
  return 'In ${-days} days · $date';
}
