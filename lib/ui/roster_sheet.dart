import 'package:flutter/material.dart';

import '../data/roster_import.dart';
import '../engine/forecast.dart';
import '../models/meet_models.dart';
import '../state/meet_controller.dart';
import 'app.dart';
import 'format.dart';
import 'lifter_sheet.dart';
import 'theme.dart';
import 'widgets.dart';

/// Roster and pre-meet scouting for the open meet.
void showRosterSheet(BuildContext context) {
  final c = MeetScope.read(context);
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => MeetScope(controller: c, child: const RosterSheet()),
  );
}

/// Paste names or a link. With [intoCurrentMeet] the lifters are added to
/// the open meet; otherwise a roster of its own is opened.
void showRosterImport(BuildContext context, {bool intoCurrentMeet = false}) {
  final c = MeetScope.read(context);
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => MeetScope(controller: c, child: RosterImportSheet(intoCurrentMeet: intoCurrentMeet)),
  );
}

/// "Not started · 24 lifters · 22 scouted" with a button to the roster.
/// Shown at the top of the tabs until the first attempt is taken.
class PreMeetBanner extends StatelessWidget {
  const PreMeetBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final c = MeetScope.of(context);
    final meet = c.meet;
    if (meet == null || !(meet.notStarted || meet.source == MeetSource.roster) || meet.source == MeetSource.demo) {
      return const SizedBox.shrink();
    }
    final n = meet.lifters.length;
    final pending = c.scoutPending;
    final text = n == 0
        ? 'No lifters entered yet. Add the line-up from a list or link.'
        : '${meet.source == MeetSource.roster ? 'Imported roster' : 'Not started'} · $n lifters · '
            '${pending > 0 ? 'scouting ${c.scoutedCount}/$n…' : '${c.scoutedCount} scouted on OpenPowerlifting'}';
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 4),
      child: GestureDetector(
        onTap: () => n == 0 ? showRosterImport(context, intoCurrentMeet: true) : showRosterSheet(context),
        child: Glass(
          tint: LW.accent2,
          radius: 14,
          padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
          child: Row(
            children: [
              const Icon(Icons.travel_explore_rounded, color: LW.accent2),
              const SizedBox(width: 10),
              Expanded(child: Text(text, style: const TextStyle(fontWeight: FontWeight.w700))),
              Text(n == 0 ? 'Add' : 'Roster', style: const TextStyle(color: LW.accent2, fontWeight: FontWeight.w900)),
              const Icon(Icons.chevron_right_rounded, color: LW.accent2),
            ],
          ),
        ),
      ),
    );
  }
}

class RosterSheet extends StatefulWidget {
  const RosterSheet({super.key});

  @override
  State<RosterSheet> createState() => _RosterSheetState();
}

class _RosterSheetState extends State<RosterSheet> {
  String? _gender;

  @override
  Widget build(BuildContext context) {
    final c = MeetScope.of(context);
    final meet = c.meet;
    if (meet == null) return const SizedBox(height: 200);
    final f = Forecast.of(meet);
    final genders = f.genders;
    final gender = _gender != null && genders.contains(_gender) ? _gender! : (genders.isEmpty ? null : genders.first);
    final lifters = [for (final l in meet.lifters.values) if (gender == null || l.gender == gender || l.gender.isEmpty) l];
    final race = gender == null ? null : f.race(RaceFilter(gender: gender));
    double score(Lifter l) => f.lifter(l).hasData ? f.lifter(l).expectedScore : -1;
    lifters.sort((a, b) {
      final s = score(b).compareTo(score(a));
      return s != 0 ? s : a.name.compareTo(b.name);
    });
    final pending = c.scoutPending;
    final unknown = meet.lifters.values.where((l) => !c.scout.isKnown(l.name)).length;
    final imported = meet.lifters.values.where((l) => l.imported).length;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.9,
      maxChildSize: 0.95,
      builder: (context, scroll) => ListView(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
        children: [
          Text(meet.name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
          Text(
            '${meet.lifters.length} lifters${imported > 0 ? ' ($imported imported)' : ''} · ${meet.notStarted ? 'not started' : 'under way'}',
            style: const TextStyle(color: LW.text2),
          ),
          const SizedBox(height: 10),
          Glass(
            tint: LW.accent2,
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.travel_explore_rounded, color: LW.accent2),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        !c.canScout
                            ? 'Scouting is for live meets and rosters (a replay already has its results).'
                            : pending > 0
                                ? 'Scouting on OpenPowerlifting… ${c.scoutedCount} found, $pending to go'
                                : 'Scouted ${c.scoutedCount} of ${meet.lifters.length} on OpenPowerlifting',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                    if (pending > 0) const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                  ],
                ),
                const SizedBox(height: 4),
                const Text(
                  'Best lifts and total from the two years before this meet, class and bodyweight from their latest meet. '
                  'Until openers are in, forecasts start each lift at 91% of that best.',
                  style: TextStyle(color: LW.text2, fontSize: 12),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    if (c.canScout && unknown > 0 && pending == 0)
                      FilledButton.tonalIcon(
                        onPressed: () => c.scoutLifters(),
                        icon: const Icon(Icons.search_rounded, size: 18),
                        label: Text('Scout ${unknown == meet.lifters.length ? 'all ' : ''}$unknown'),
                      ),
                    OutlinedButton.icon(
                      onPressed: () => showRosterImport(context, intoCurrentMeet: true),
                      icon: const Icon(Icons.playlist_add_rounded, size: 18),
                      label: const Text('Add from a list or link'),
                    ),
                    if (imported > 0)
                      TextButton(onPressed: c.clearImported, child: const Text('Remove imported')),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          _ScoringPicker(controller: c),
          if (genders.length > 1)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(
                spacing: 6,
                children: [
                  for (final g in genders)
                    ChoiceChip(
                      label: Text(g == 'F' ? 'Women' : 'Men'),
                      selected: g == gender,
                      onSelected: (_) => setState(() => _gender = g),
                    ),
                ],
              ),
            ),
          SectionTitle(meet.notStarted ? 'Projected standings' : 'Forecast standings'),
          if (lifters.isEmpty)
            const Glass(
              child: Text(
                'No lifters entered on LiftingCast yet. Add them from a published list or link above.',
                style: TextStyle(color: LW.text2),
              ),
            ),
          for (var i = 0; i < lifters.length; i++)
            _RosterRow(
              rank: score(lifters[i]) >= 0 ? i + 1 : null,
              lifter: lifters[i],
              meet: meet,
              controller: c,
              forecast: f.lifter(lifters[i]),
              winChance: race?.entryFor(lifters[i].id)?.winChance,
            ),
        ],
      ),
    );
  }
}

/// "Scored by % of WR · change".
class _ScoringPicker extends StatelessWidget {
  const _ScoringPicker({required this.controller});
  final MeetController controller;

  @override
  Widget build(BuildContext context) {
    final meet = controller.meet!;
    final options = [
      ScoringFormula.dots,
      ScoringFormula.gl,
      if (meet.worldRecords.isNotEmpty) ScoringFormula.recordPct,
    ];
    return Row(
      children: [
        const Icon(Icons.military_tech_rounded, size: 18, color: LW.text2),
        const SizedBox(width: 6),
        Expanded(
          child: Text('Best Lifter: ${meet.scoring.explain}', style: const TextStyle(color: LW.text2, fontSize: 12.5)),
        ),
        PopupMenuButton<ScoringFormula>(
          tooltip: 'Scoring formula',
          initialValue: meet.scoring,
          onSelected: controller.setScoring,
          itemBuilder: (_) => [for (final o in options) PopupMenuItem(value: o, child: Text(o.explain))],
          child: const Padding(
            padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Text('Change', style: TextStyle(color: LW.accent2, fontWeight: FontWeight.w800)),
          ),
        ),
      ],
    );
  }
}

class _RosterRow extends StatelessWidget {
  const _RosterRow({
    required this.rank,
    required this.lifter,
    required this.meet,
    required this.controller,
    required this.forecast,
    this.winChance,
  });

  final int? rank;
  final Lifter lifter;
  final MeetState meet;
  final MeetController controller;
  final LifterForecast forecast;
  final double? winChance;

  @override
  Widget build(BuildContext context) {
    final l = lifter;
    final s = meet.scouting[l.id];
    final c = controller;
    String kg(double? v) => v == null ? '—' : fmtNum(v);
    final String detail;
    if (s != null) {
      detail = [
        if (s.namesakes > 0) '⚠ ${s.namesakes + 1} share this name',
        if (s.weightClass.isNotEmpty) '${s.weightClass} kg',
        if (s.bodyweight != null) 'bw ${kg(s.bodyweight)}',
        if (s.total != null) 'best ${kg(s.total)}${s.totalDate.length >= 7 ? ' (${s.totalDate.substring(0, 7)})' : ''}',
        if (!s.recent) 'older results',
      ].join(' · ');
    } else if (c.scout.isPending(l.name)) {
      detail = 'Looking up on OpenPowerlifting…';
    } else if (c.scout.failed(l.name)) {
      detail = 'Lookup failed (offline?)';
    } else if (c.scoutMissing(l)) {
      detail = 'Not found on OpenPowerlifting';
    } else {
      detail = [if (l.weightClass.isNotEmpty) l.weightClass, if (l.bodyweight != null) 'bw ${fmtNum(l.bodyweight!)}'].join(' · ');
    }
    final has = forecast.hasData;
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: GestureDetector(
        onTap: () => showLifterSheet(context, c, l),
        child: Glass(
          radius: 12,
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
          child: Row(
            children: [
              SizedBox(
                width: 28,
                child: Text(rank == null ? '' : '$rank', style: const TextStyle(fontWeight: FontWeight.w900, color: LW.text2)),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(l.name,
                              maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                        ),
                        if (l.imported)
                          const Padding(
                            padding: EdgeInsets.only(left: 6),
                            child: Icon(Icons.playlist_add_check_rounded, size: 15, color: LW.text3),
                          ),
                        if (c.watched.contains(l.id))
                          const Padding(
                            padding: EdgeInsets.only(left: 4),
                            child: Icon(Icons.visibility_rounded, size: 14, color: LW.accent2),
                          ),
                      ],
                    ),
                    Text(detail,
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: LW.text3, fontSize: 12)),
                  ],
                ),
              ),
              if (has)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(fmtW(meet, (forecast.expected / (meet.isKg ? 2.5 : 5)).round() * (meet.isKg ? 2.5 : 5)),
                        style: const TextStyle(fontWeight: FontWeight.w900)),
                    Text(
                      '${meet.scoring.format(forecast.expectedScore)}${winChance != null && winChance! >= 0.005 ? ' · ${(winChance! * 100).round()}%' : ''}',
                      style: const TextStyle(color: LW.text3, fontSize: 11),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class RosterImportSheet extends StatefulWidget {
  const RosterImportSheet({super.key, this.intoCurrentMeet = false, this.fetcher});

  final bool intoCurrentMeet;

  /// Injected in tests.
  final RosterFetcher? fetcher;

  @override
  State<RosterImportSheet> createState() => _RosterImportSheetState();
}

class _RosterImportSheetState extends State<RosterImportSheet> {
  late final RosterFetcher _fetcher = widget.fetcher ?? RosterFetcher();
  final _name = TextEditingController(text: 'My roster');
  final _text = TextEditingController();
  final _link = TextEditingController();
  List<RosterEntry> _entries = const [];
  final _skip = <String>{};
  bool _ipf = false;
  bool _fetching = false;
  String? _error;

  @override
  void dispose() {
    if (widget.fetcher == null) _fetcher.close();
    _name.dispose();
    _text.dispose();
    _link.dispose();
    super.dispose();
  }

  void _parse() => setState(() {
        _entries = RosterParser.parse(_text.text);
        _skip.removeWhere((n) => !_entries.any((e) => e.name == n));
      });

  Future<void> _fetch() async {
    setState(() {
      _fetching = true;
      _error = null;
    });
    try {
      final text = await _fetcher.fetchText(_link.text);
      _text.text = text;
      _parse();
      if (_entries.isEmpty) _error = 'No names found on that page. Copy the list and paste it instead.';
    } catch (e) {
      _error = '$e'.replaceFirst('FormatException: ', '');
    } finally {
      if (mounted) setState(() => _fetching = false);
    }
  }

  Future<void> _go(MeetController c) async {
    final chosen = [for (final e in _entries) if (!_skip.contains(e.name)) e];
    if (chosen.isEmpty) return;
    Navigator.of(context).pop();
    if (widget.intoCurrentMeet) {
      await c.importRoster(chosen);
    } else {
      final name = _name.text.trim().isEmpty ? 'My roster' : _name.text.trim();
      await c.openRoster(RosterDraft(
        id: 'roster-${DateTime.now().millisecondsSinceEpoch}',
        name: name,
        federation: _ipf ? 'IPF' : '',
        entries: chosen,
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = MeetScope.of(context);
    final saved = widget.intoCurrentMeet ? const <RosterDraft>[] : c.savedRosters;
    final chosen = _entries.length - _skip.length;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.9,
        maxChildSize: 0.95,
        builder: (context, scroll) => ListView(
          controller: scroll,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
          children: [
            Text(widget.intoCurrentMeet ? 'Add lifters to this meet' : 'Scout a roster',
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
            const Text(
              'For meets whose line-up is published somewhere else (a federation page, nominations, a press release). '
              'LiftWatch looks every name up on OpenPowerlifting for best lifts, class and a forecast.',
              style: TextStyle(color: LW.text2, fontSize: 12.5),
            ),
            if (saved.isNotEmpty) ...[
              const SectionTitle('Saved rosters'),
              for (final d in saved)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.groups_rounded),
                  title: Text(d.name),
                  subtitle: Text('${d.entries.length} lifters'),
                  onTap: () {
                    Navigator.of(context).pop();
                    c.openRoster(d);
                  },
                  trailing: IconButton(
                    tooltip: 'Delete',
                    icon: const Icon(Icons.delete_outline_rounded),
                    onPressed: () => c.deleteRoster(d.id),
                  ),
                ),
            ],
            if (!widget.intoCurrentMeet) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _name,
                decoration: const InputDecoration(labelText: 'Meet name', isDense: true, border: OutlineInputBorder()),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _ipf,
                onChanged: (v) => setState(() => _ipf = v),
                title: const Text('IPF meet (score Best Lifter by GL points)'),
              ),
            ],
            const SectionTitle('From a link'),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _link,
                    keyboardType: TextInputType.url,
                    decoration: const InputDecoration(
                      isDense: true,
                      hintText: 'https://… page or CSV with the line-up',
                      border: OutlineInputBorder(),
                    ),
                    onSubmitted: (_) => _fetch(),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(onPressed: _fetching ? null : _fetch, child: Text(_fetching ? '…' : 'Fetch')),
              ],
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(_error!, style: const TextStyle(color: LW.red)),
              ),
            const SectionTitle('Or paste names'),
            TextField(
              controller: _text,
              minLines: 5,
              maxLines: 10,
              decoration: const InputDecoration(
                hintText: 'One lifter per line. Class, sex and team are optional:\nWill Ball, 93, M, USA\nCranon Worford 76kg',
                border: OutlineInputBorder(),
              ),
              onChanged: (_) => _parse(),
            ),
            const SizedBox(height: 8),
            if (_entries.isNotEmpty) ...[
              Text('$chosen of ${_entries.length} names selected', style: const TextStyle(color: LW.text2)),
              const SizedBox(height: 4),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final e in _entries)
                    FilterChip(
                      visualDensity: VisualDensity.compact,
                      label: Text([e.name, if (e.weightClass.isNotEmpty) e.weightClass, if (e.gender.isNotEmpty) e.gender].join(' · ')),
                      selected: !_skip.contains(e.name),
                      onSelected: (on) => setState(() => on ? _skip.remove(e.name) : _skip.add(e.name)),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 14),
            SizedBox(
              height: 50,
              child: FilledButton.icon(
                onPressed: chosen > 0 ? () => _go(c) : null,
                icon: const Icon(Icons.travel_explore_rounded),
                label: Text(widget.intoCurrentMeet ? 'Add and scout $chosen lifters' : 'Scout $chosen lifters'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
