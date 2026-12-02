import 'dart:async';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:skeletonizer/skeletonizer.dart';

import 'package:flutter/services.dart' show rootBundle;

import '../data/liftingcast_client.dart';
import '../data/meet_directory.dart';
import '../data/opl_meets.dart';
import '../models/meet_models.dart';
import '../state/replay_feed.dart';
import '../state/app_settings.dart';
import '../state/meet_controller.dart';
import 'app.dart';
import 'opl_results_sheet.dart';
import 'roster_sheet.dart';
import 'settings_sheet.dart';
import 'theme.dart';
import 'widgets.dart';

import '../l10n/l10n.dart';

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
  late final MeetDirectory _dir =
      widget.directory ??
      MeetDirectory(
        fetch: _client.fetchMeets,
        loadIndex: () async => compute(OplMeetIndex.parse, await rootBundle.loadString('assets/opl_meets.tsv')),
        fetchOplRecent: _opl.fetchRecent,
        probeEndDate: (id, start) async => (await _client.fetchSchedule(id, start))?.endDate,
      );
  Timer? _tick;
  StreamSubscription<ConnectionNotice>? _notices;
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
    // Back online: refresh the list at once.
    _notices = MeetScope.read(context).notices.listen((n) {
      if (n.online) _dir.refresh(all: true);
    });
  }

  @override
  void dispose() {
    _notices?.cancel();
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
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Paste a liftingcast.com meet link or ID'))));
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

  /// Opens the listing's own meet: one day, raw or equipped lifters.
  void _openListing(MeetListing m) {
    final c = MeetScope.read(context);
    if (m.lc != null) {
      c.openLiftingCast(m.lc!.id, opl: m.opl, part: m.part);
    } else if (m.opl != null) {
      showOplResults(context, m.opl!, directory: _dir);
    }
  }

  void _replay(MeetListing m, Lift? from) {
    final c = MeetScope.read(context);
    if (m.lc != null) {
      c.openReplay(m.lc!.id, startAt: from, opl: m.opl, part: m.part);
    } else if (m.opl != null) {
      c.openOplReplay(m.opl!, startAt: from, part: m.part);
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
            child: RefreshIndicator.adaptive(
              onRefresh: () => _dir.refresh(all: true),
              // One readable column on tablets and unfolded foldables.
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
                    children: [
                      const OfflineBanner(),
                      Row(
                        children: [
                          const Expanded(
                            child: Text('LiftWatch', style: TextStyle(fontSize: 40, fontWeight: FontWeight.w900)),
                          ),
                          IconButton(
                            tooltip: tr('Settings'),
                            icon: Icon(Icons.settings_rounded, color: LW.text2),
                            onPressed: () {
                              Haptic.tap();
                              showSettingsSheet(context);
                            },
                          ),
                        ],
                      ).animate().fadeIn(duration: 400.ms).slideY(begin: 0.2),
                      Text(
                        tr('Every attempt, light and card, and how many lifters out your lifter is.'),
                        style: TextStyle(color: LW.text2, fontSize: 15),
                      ),
                      const SizedBox(height: 20),
                      if (busy) const LinearProgressIndicator(),
                      if (c.error != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Text(c.error!, style: TextStyle(color: LW.red)),
                        ),
                      _FeatureCard(
                        icon: Icons.play_circle_fill_rounded,
                        color: LW.accent2,
                        tint: LW.accent,
                        title: tr('Demo meet'),
                        subtitle: tr('Bayou Collegiate Cup · simulated live, works offline'),
                        onTap: busy ? null : () => c.openDemo(),
                      ),
                      const SizedBox(height: 10),
                      _FeatureCard(
                        icon: Icons.replay_circle_filled_rounded,
                        color: LW.good,
                        tint: LW.good,
                        title: tr('Replay: UL Lafayette Collegiate Cup 2026'),
                        subtitle: tr('USAPL LA-2026-07 · Nov 14 · real LiftingCast attempts, lights and cards'),
                        onTap: busy ? null : () => c.openReplay(ReplayFeed.lafayetteCollegiateCup),
                      ),
                      const SizedBox(height: 10),
                      _FeatureCard(
                        icon: Icons.groups_rounded,
                        color: LW.yellow,
                        tint: LW.yellow,
                        title: tr('Scout a roster'),
                        subtitle: tr('Paste names or a link to a line-up · each lifter\'s OpenPowerlifting history and forecast'),
                        onTap: busy ? null : () => showRosterImport(context),
                      ),
                      SectionTitle(tr('Meets'), trailing: _SyncStatus(dir: _dir)),
                      Text(
                        '${tr('Live from LiftingCast')}${_dir.oplCount > 0 ? ' · ${tr('{0} past meets since {1} from OpenPowerlifting', [_fmtCount(_dir.oplCount), _dir.oplSince.isEmpty ? 2016 : _dir.oplSince.substring(0, 4)])}' : ''}',
                        style: TextStyle(color: LW.text3, fontSize: 12),
                      ),
                      const SizedBox(height: 8),
                      Glass(
                        padding: const EdgeInsets.all(12),
                        child: Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _link,
                                decoration: InputDecoration(
                                  isDense: true,
                                  hintText: tr('Paste a LiftingCast meet link or ID'),
                                  border: OutlineInputBorder(),
                                ),
                                onSubmitted: (_) => _openLink(),
                              ),
                            ),
                            const SizedBox(width: 8),
                            FilledButton(onPressed: busy ? null : _openLink, child: Text(tr('Open'))),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        decoration: InputDecoration(
                          prefixIcon: const Icon(Icons.search_rounded),
                          hintText: (_dir.count > 0 ? tr('Search {0} meets (name, federation, state…)', [_fmtCount(_dir.count)]) : tr('Search meets (name, federation, state…)')),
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
                                  tooltip: tr('Year'),
                                  initialValue: _year ?? 0,
                                  onSelected: (y) => setState(() {
                                    _year = y == 0 ? null : y;
                                    _limit = 30;
                                  }),
                                  itemBuilder: (_) => [
                                    PopupMenuItem(value: 0, child: Text(tr('All years'))),
                                    for (final y in _dir.years) PopupMenuItem(value: y, child: Text('$y')),
                                  ],
                                  child: Chip(
                                    visualDensity: VisualDensity.compact,
                                    avatar: const Icon(Icons.calendar_month_rounded, size: 16),
                                    label: Text(_year == null ? tr('All years') : '$_year'),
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
                                  '${b.label} ${_dir.loaded ? _fmtCount(_dir.countIn(b, query: _q, filter: _filter, year: b == MeetBucket.past ? _year : null)) : ''}'
                                      .trim(),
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
                          child: Text(
                            tr('Offline · showing meets saved on this device'),
                            style: TextStyle(color: LW.yellow.withValues(alpha: 0.9), fontSize: 12),
                          ),
                        ),
                      if (_dir.error != null && !_dir.loaded)
                        Glass(
                          child: Column(
                            children: [
                              Text(tr('Could not load LiftingCast meets: {0}', [_dir.error]), style: TextStyle(color: LW.text2)),
                              TextButton(onPressed: _dir.refresh, child: Text(tr('Retry'))),
                            ],
                          ),
                        )
                      else if (!_dir.loaded)
                        Skeletonizer(
                          child: Column(
                            children: [
                              for (var i = 0; i < 6; i++)
                                _MeetRow(
                                  meet: MeetListing(id: 'm$i', name: tr('Loading meet name here'), date: DateTime.now()),
                                  bucket: MeetBucket.past,
                                ),
                            ],
                          ),
                        )
                      else if (meets.isEmpty)
                        Glass(
                          child: Text(
                            _q.isEmpty && _filter == MeetFilter.all
                                ? tr('No {0} meets right now.', [bucket.label.toLowerCase()])
                                : tr('No {0} meets match. Try another tab.', [bucket.label.toLowerCase()]),
                            style: TextStyle(color: LW.text2),
                          ),
                        )
                      else ...[
                        for (final m in meets.take(_limit))
                          _MeetRow(
                            meet: m,
                            bucket: bucket,
                            isNew: _dir.isNew(m),
                            savedOnly: _dir.isSavedOnly(m),
                            onOpen: busy || m.lc == null ? null : () => _openListing(m),
                            onReplay: busy ? null : (from) => _replay(m, from),
                            onResults: m.opl == null ? null : () => showOplResults(context, m.opl!, directory: _dir),
                          ),
                        if (meets.length > _limit)
                          TextButton(
                            onPressed: () => setState(() => _limit += 30),
                            child: Text(tr('Show more ({0} left)', [_fmtCount(meets.length - _limit)])),
                          ),
                      ],
                    ],
                  ),
                ),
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
                Text(subtitle, style: TextStyle(color: LW.text2, fontSize: 12.5)),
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
        ? tr('Updating…')
        : !ok
        ? (dir.loaded ? tr('Offline') : tr('Connecting…'))
        : ago!.inSeconds < 10
        ? tr('Updated just now')
        : ago.inMinutes < 1
        ? tr('Updated {0} s ago', [ago.inSeconds])
        : tr('Updated {0} min ago', [ago.inMinutes]);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(shape: BoxShape.circle, color: ok ? LW.good : LW.yellow),
        ).animate(onPlay: (a) => a.repeat(reverse: true)).fade(begin: 1, end: 0.3, duration: 1100.ms),
        const SizedBox(width: 6),
        Text(dir.newCount > 0 ? tr('{0} · {1} new', [text, dir.newCount]) : text, style: TextStyle(color: LW.text2, fontSize: 11.5)),
        SizedBox(
          width: 34,
          height: 30,
          child: IconButton(
            tooltip: tr('Refresh now (LiftingCast every minute, OpenPowerlifting every 6 hours)'),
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
  });

  final MeetListing meet;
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
      meet.date == null ? tr('Date not set') : relativeDate(meet.date!, DateTime.now()),
      if (meet.federation.isNotEmpty) meet.federation,
      if (meet.location.isNotEmpty) meet.location,
      if (meet.lifters > 0) tr('{0} lifters', [meet.lifters]),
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
                    Text(
                      // Each day, and raw and equipped, is its own meet.
                      [
                        meet.name,
                        if (meet.dayNumber != null) tr('Day {0}', [meet.dayNumber]),
                        if (meet.part?.equipment != null) tr(meet.part!.equipment!),
                      ].join(' · '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        if (isNew) _Pill(tr('NEW'), LW.good),
                        if (bucket == MeetBucket.today) _Pill(tr('TODAY'), LW.red),
                        if (savedOnly) _Pill(tr('SAVED'), LW.text3),
                        if (meet.dayNumber != null && meet.dayTotal > 1)
                          _Pill(tr('DAY {0} OF {1}', [meet.dayNumber, meet.dayTotal]), LW.accent),
                        if (meet.part?.equipment != null) _Pill(tr(meet.part!.equipment!).toUpperCase(), LW.accent2),
                        if (meet.lc == null) _Pill(tr('OPL'), LW.accent2),
                        if (meet.lc == null && !meet.oplReplayable) _Pill(tr('RESULTS'), LW.text3),
                        Flexible(
                          child: Text(
                            details,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: LW.text3, fontSize: 12),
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
                  style: FilledButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 10)),
                  onPressed: onReplay == null ? null : () => onReplay!(null),
                  icon: const Icon(Icons.replay_rounded, size: 18),
                  label: Text(tr('Replay')),
                ),
                PopupMenuButton<String>(
                  tooltip: tr('Replay from…'),
                  enabled: onReplay != null,
                  icon: Icon(Icons.more_vert_rounded, color: LW.text2, size: 20),
                  onSelected: (v) => switch (v) {
                    'bench' => onReplay?.call(Lift.bench),
                    'deadlift' => onReplay?.call(Lift.deadlift),
                    'results' => onResults?.call(),
                    _ => null,
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(value: 'bench', child: Text(tr('Replay from bench'))),
                    PopupMenuItem(value: 'deadlift', child: Text(tr('Replay from deadlift'))),
                    if (meet.opl != null) PopupMenuItem(value: 'results', child: Text(tr('Results (OpenPowerlifting)'))),
                  ],
                ),
              ] else if (meet.lc == null && meet.opl != null)
                TextButton(onPressed: onResults, child: Text(tr('Results')))
              else
                Padding(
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
    child: Text(
      text,
      style: TextStyle(color: color, fontSize: 9.5, fontWeight: FontWeight.w900, letterSpacing: 0.8),
    ),
  );
}

/// "Nov 20–22", "Nov 30–Dec 1".
String dateRange(DateTime a, DateTime b) {
  if (a.year == b.year && a.month == b.month && a.day == b.day) return fmtDate(a, 'MMMd');
  // "Nov 20–22" reads well in English; other languages get both dates.
  if (L.lang == 'en' && a.month == b.month && a.year == b.year) return '${fmtDate(a, 'MMMd')}–${b.day}';
  return '${fmtDate(a, 'MMMd')} – ${fmtDate(b, 'MMMd')}';
}

/// 40986 → "40,986".
String _fmtCount(int n) {
  L.ensureDates();
  return NumberFormat.decimalPattern(L.lang).format(n);
}

/// "Yesterday · 11/16/2026", "3 days ago · …", "In 4 days · …".
String relativeDate(DateTime d, DateTime today) {
  final days = DateTime(today.year, today.month, today.day).difference(DateTime(d.year, d.month, d.day)).inDays;
  final date = fmtDate(d, 'yMd');
  // Older or further off than a few weeks: the date alone reads better.
  if (days.abs() > 45) return date;
  if (days == 0) return tr('Today · {0}', [date]);
  if (days == 1) return tr('Yesterday · {0}', [date]);
  if (days > 1) return tr('{0} days ago · {1}', [days, date]);
  if (days == -1) return tr('Tomorrow · {0}', [date]);
  return tr('In {0} days · {1}', [-days, date]);
}
