import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../data/meet_directory.dart';
import '../data/opl_meets.dart';
import '../models/meet_models.dart';
import '../state/app_settings.dart';
import 'app.dart';
import 'theme.dart';
import 'widgets.dart';

import '../l10n/l10n.dart';
import 'format.dart';

/// Final standings of a past meet from OpenPowerlifting, by division, with
/// a replay button when the meet's attempts are recorded.
void showOplResults(BuildContext context, OplMeetRef ref, {MeetDirectory? directory, OplMeetsClient? client}) {
  Haptic.tap();
  final c = MeetScope.read(context);
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => MeetScope(
      controller: c,
      child: OplResultsSheet(meet: ref, directory: directory, client: client),
    ),
  );
}

class OplResultsSheet extends StatefulWidget {
  const OplResultsSheet({super.key, required this.meet, this.directory, this.client});

  final OplMeetRef meet;
  final MeetDirectory? directory;

  /// Injected in tests.
  final OplMeetsClient? client;

  @override
  State<OplResultsSheet> createState() => _OplResultsSheetState();
}

class _OplResultsSheetState extends State<OplResultsSheet> {
  late final OplMeetsClient _client = widget.client ?? OplMeetsClient();
  late Future<OplMeetPage> _page = _load();
  String _q = '';

  Future<OplMeetPage> _load() async {
    final path = await _client.resolvePath(widget.meet);
    final page = await _client.loadMeet(path);
    widget.directory?.rememberPath(widget.meet, path, hasAttempts: page.hasAttempts);
    return page;
  }

  @override
  void dispose() {
    if (widget.client == null) _client.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ref = widget.meet;
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.88,
      maxChildSize: 0.95,
      builder: (context, scroll) => FutureBuilder<OplMeetPage>(
        future: _page,
        builder: (context, snap) {
          final page = snap.data;
          return ListView(
            controller: scroll,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
            children: [
              Text(page?.name ?? ref.name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
              Text(
                [
                  ref.date,
                  ref.fed,
                  if (ref.location.isNotEmpty) ref.location,
                  if (ref.lifters > 0) tr('{0} lifters', [ref.lifters]),
                ].join(' · '),
                style: TextStyle(color: LW.text2),
              ),
              const SizedBox(height: 10),
              if (snap.hasError)
                Glass(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${snap.error}', style: TextStyle(color: LW.red)),
                      TextButton(onPressed: () => setState(() => _page = _load()), child: Text(tr('Retry'))),
                    ],
                  ),
                )
              else if (page == null)
                const Padding(
                  padding: EdgeInsets.all(30),
                  child: Center(child: CircularProgressIndicator.adaptive()),
                )
              else ...[
                _Actions(meet: ref, page: page),
                const SizedBox(height: 8),
                TextField(
                  decoration: InputDecoration(
                    isDense: true,
                    prefixIcon: Icon(Icons.search_rounded),
                    hintText: tr('Find a lifter'),
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (v) => setState(() => _q = v.trim().toLowerCase()),
                ),
                for (final div in page.byDivision.entries)
                  if (div.value.any((e) => _q.isEmpty || e.name.toLowerCase().contains(_q))) ...[
                    SectionTitle(div.key),
                    for (final e in div.value)
                      if (_q.isEmpty || e.name.toLowerCase().contains(_q)) _EntryRow(entry: e, pointsLabel: page.pointsLabel),
                  ],
                const SizedBox(height: 10),
                Text(
                  '${tr('Results from OpenPowerlifting (openpowerlifting.org), public domain.')} '
                  '${page.hasAttempts ? '' : '${tr('This meet has results only, no attempts.')} '}'
                  '${tr('Page: {0}', [ref.path == null ? page.path : ref.path!])}',
                  style: TextStyle(color: LW.text3, fontSize: 11),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _Actions extends StatelessWidget {
  const _Actions({required this.meet, required this.page});
  final OplMeetRef meet;
  final OplMeetPage page;

  @override
  Widget build(BuildContext context) {
    final c = MeetScope.read(context);
    final url = 'https://www.openpowerlifting.org/m/${page.path}';
    void replay(Lift? from) {
      Navigator.of(context).pop();
      c.openOplReplay(meet.withPath(page.path, hasAttempts: true), startAt: from);
    }

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        if (page.hasAttempts) ...[
          FilledButton.icon(
            onPressed: () => replay(null),
            icon: const Icon(Icons.replay_rounded),
            label: Text(tr('Replay attempt by attempt')),
          ),
          if (page.entries.any((e) => e.attempts[Lift.deadlift]?.any((w) => w != null) ?? false))
            OutlinedButton(onPressed: () => replay(Lift.deadlift), child: Text(tr('From deadlift'))),
        ],
        TextButton.icon(
          onPressed: () {
            Haptic.tap();
            SharePlus.instance.share(ShareParams(text: '${page.name} · ${page.date} · $url', subject: page.name));
          },
          icon: Icon(Icons.adaptive.share_rounded, size: 18),
          label: Text(tr('Share results')),
        ),
      ],
    );
  }
}

class _EntryRow extends StatelessWidget {
  const _EntryRow({required this.entry, required this.pointsLabel});
  final OplEntry entry;
  final String pointsLabel;

  String _w(double? v) => v == null ? '—' : (v == v.roundToDouble() ? v.toStringAsFixed(0) : '$v');

  @override
  Widget build(BuildContext context) {
    final e = entry;
    final lifts = [Lift.squat, Lift.bench, Lift.deadlift].where((l) => e.best[l] != null).toList();
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Glass(
        radius: 12,
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
        child: Row(
          children: [
            SizedBox(
              width: 30,
              child: Text(
                e.place,
                style: TextStyle(fontWeight: FontWeight.w900, color: LW.text2),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    e.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  Text(
                    [
                      if (e.weightClass.isNotEmpty) tr('{0} kg', [e.weightClass]),
                      if (e.bodyweight != null) tr('bw {0}', [_w(e.bodyweight)]),
                      for (final l in lifts) '${l.short} ${_w(e.best[l])}',
                    ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: LW.text3, fontSize: 12),
                  ),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(e.total == null ? '—' : tr('{0} kg', [_w(e.total)]), style: const TextStyle(fontWeight: FontWeight.w900)),
                if (e.points != null) Text('${fmtDec(e.points!, 1)} $pointsLabel', style: TextStyle(color: LW.text3, fontSize: 11)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
