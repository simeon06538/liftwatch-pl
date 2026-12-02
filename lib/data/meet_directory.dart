import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/meet_models.dart';
import 'liftingcast_client.dart';
import 'meet_parts.dart';
import 'opl_meets.dart';

import '../l10n/l10n.dart';
enum MeetBucket { today, past, upcoming }

extension MeetBucketX on MeetBucket {
  String get label => switch (this) {
        MeetBucket.today => tr('Today'),
        MeetBucket.past => tr('Past'),
        MeetBucket.upcoming => tr('Upcoming'),
      };
}

/// One meet in the list: from LiftingCast, OpenPowerlifting, or both.
///
/// Each day of a multi-day meet is its own listing, and so are a meet's
/// raw and equipped lifters once LiftWatch has seen that it has both.
class MeetListing {
  MeetListing({
    required this.id,
    required this.name,
    this.date,
    this.lc,
    this.opl,
    this.part,
    this.dayNumber,
    this.dayTotal = 1,
  }) : search = [
          name,
          opl?.fed ?? '',
          opl?.location ?? '',
          if (dayNumber != null) 'day $dayNumber',
          part?.equipment ?? '',
        ].join(' ').toLowerCase();

  /// Unique in the list: the LiftingCast id or `opl:{fed|date|name}`, plus
  /// `#{day}` / `~{Raw|Equipped}` for a part of it.
  final String id;

  /// The event's name, without the day or equipment (see [dayNumber] and
  /// [part]).
  final String name;
  final DateTime? date;
  final LcMeetSummary? lc;
  final OplMeetRef? opl;

  /// The day and/or raw or equipped lifters to open in the source meet;
  /// null opens the whole source meet.
  final MeetPart? part;

  /// Day of a multi-day event (1 = first), whether LiftingCast runs it as
  /// one meet per day or as one meet over several days.
  final int? dayNumber;

  /// Days in the event.
  final int dayTotal;

  /// Where this listing's parts are remembered ([MeetPartsMemory]).
  String get sourceKey => lc?.id ?? (opl != null ? 'opl:${opl!.key}' : id);

  /// Lower-case name, federation and location for searching.
  final String search;

  String get federation => opl?.fed ?? '';
  String get location => opl?.location ?? '';
  int get lifters => opl?.lifters ?? 0;

  /// Attempts on OpenPowerlifting, so it can be replayed from there.
  bool get oplReplayable => opl?.hasAttempts ?? false;
  bool get canReplay => lc != null || oplReplayable;

  MeetListing withPart(MeetPart p, {int? day}) => MeetListing(
        id: '${lc?.id ?? id.split('#').first.split('~').first}${(day ?? dayNumber) != null ? '#${day ?? dayNumber}' : ''}${p.equipment != null ? '~${p.equipment}' : ''}',
        name: name,
        date: day != null && dayNumber == null && date != null ? date!.add(Duration(days: day - 1)) : date,
        lc: lc,
        opl: opl,
        part: p.isAll ? null : p,
        dayNumber: day ?? dayNumber,
        dayTotal: dayTotal,
      );
}

/// Quick filters for the meet list, matched against federation and name.
enum MeetFilter { all, collegiate, usapl, powerliftingAmerica, ipf, uspa, wrpf }

extension MeetFilterX on MeetFilter {
  String get label => switch (this) {
        MeetFilter.all => tr('All'),
        MeetFilter.collegiate => tr('Collegiate'),
        MeetFilter.usapl => 'USAPL',
        MeetFilter.powerliftingAmerica => 'Powerlifting America',
        MeetFilter.ipf => 'IPF',
        MeetFilter.uspa => 'USPA',
        MeetFilter.wrpf => 'WRPF',
      };

  bool matches(String name, [String fed = '']) {
    final n = name.toLowerCase();
    final f = fed.toUpperCase();
    return switch (this) {
      MeetFilter.all => true,
      MeetFilter.collegiate => n.contains('collegiate') || n.contains('college') || n.contains('universit'),
      MeetFilter.usapl => f == 'USAPL' || n.contains('usa powerlifting') || n.contains('usapl'),
      MeetFilter.powerliftingAmerica => f == 'AMP' || n.contains('powerlifting america'),
      MeetFilter.ipf => f == 'IPF' || RegExp(r'\bipf\b').hasMatch(n) || n.contains('sheffield'),
      MeetFilter.uspa => f == 'USPA' || RegExp(r'\buspa\b').hasMatch(n),
      MeetFilter.wrpf => f.startsWith('WRPF') || n.contains('wrpf'),
    };
  }
}

/// Every meet LiftWatch knows about, kept up to date.
///
/// * LiftingCast: its public list covers roughly the last five weeks plus
///   upcoming meets. It is fetched every [interval] and merged into an
///   archive on the device, so meets stay listed after they drop off.
/// * OpenPowerlifting: a bundled index of every meet since 2016 (results
///   and, for most meets, every attempt), topped up every [oplInterval]
///   with the meets OpenPowerlifting has added since.
///
/// A meet on both is listed once, with both sources attached.
class MeetDirectory extends ChangeNotifier {
  MeetDirectory({
    required this.fetch,
    this.prefs,
    this.interval = const Duration(minutes: 1),
    this.loadIndex,
    this.fetchOplRecent,
    this.oplInterval = const Duration(hours: 6),
    this.probeEndDate,
    this.probeBack = const Duration(days: 6),
    DateTime Function()? clock,
    MeetPartsMemory? parts,
  })  : _clock = clock ?? DateTime.now,
        partsMemory = parts ?? MeetPartsMemory.instance {
    partsMemory.addListener(_partsChanged);
    unawaited(partsMemory.load());
  }

  /// Days and raw / equipped splits of meets opened before.
  final MeetPartsMemory partsMemory;

  void _partsChanged() {
    if (_disposed) return;
    _changed();
    _notify();
  }

  final Future<List<LcMeetSummary>> Function() fetch;
  final Duration interval;
  final Future<OplMeetIndex> Function()? loadIndex;
  final Future<List<OplMeetRef>> Function()? fetchOplRecent;
  final Duration oplInterval;

  /// Last day of a LiftingCast meet from its schedule, or null for one day.
  final Future<DateTime?> Function(String meetId, DateTime start)? probeEndDate;
  final Duration probeBack;
  final DateTime Function() _clock;

  /// Where the archive is saved; looked up on first use when null.
  SharedPreferences? prefs;

  static const storageKey = 'meets.archive.v1';
  static const oplStorageKey = 'opl.recent.v1';
  static const maxSaved = 5000;
  static const maxOplSaved = 4000;

  /// How long a meet counts as new after it first appears.
  static const newFor = Duration(hours: 24);

  final _meets = <String, LcMeetSummary>{};
  final _firstSeen = <String, DateTime?>{};
  Set<String> _listed = {};
  Timer? _timer;
  Timer? _oplTimer;
  bool _disposed = false;

  List<OplMeetRef> _oplIndex = const [];
  final _oplRecent = <String, OplMeetRef>{};
  final _oplFirstSeen = <String, DateTime>{};

  DateTime? lastUpdated;
  String? error;
  bool refreshing = false;

  /// OpenPowerlifting: bundled export date, first date covered, last top-up.
  String oplSnapshot = '';
  String oplSince = '';
  DateTime? oplUpdated;
  String? oplError;

  /// True once the archive or a network list has been read.
  bool loaded = false;

  List<MeetListing>? _merged;
  final _memo = <String, List<MeetListing>>{};

  List<MeetListing> get _all => _merged ??= _merge();

  int get count => _all.length;

  /// Meets from OpenPowerlifting (bundled plus added since).
  int get oplCount => {for (final r in _oplIndex) r.key, ..._oplRecent.keys}.length;

  /// No longer on LiftingCast's list; kept from an earlier refresh.
  bool isSavedOnly(MeetListing m) => m.lc != null && lastUpdated != null && !_listed.contains(m.lc!.id);

  bool isNew(MeetListing m) {
    final now = _clock();
    final lc = m.lc == null ? null : _firstSeen[m.lc!.id];
    final opl = m.opl == null ? null : _oplFirstSeen[m.opl!.key];
    return [lc, opl].any((s) => s != null && now.difference(s) < newFor);
  }

  int get newCount => _all.where(isNew).length;

  /// Each day of a multi-day meet is listed on its own date.
  MeetBucket bucketOf(MeetListing m) {
    final d = m.date;
    if (d == null) return MeetBucket.upcoming;
    final now = _clock();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(d.year, d.month, d.day);
    if (day.isBefore(today)) return MeetBucket.past;
    if (day.isAfter(today)) return MeetBucket.upcoming;
    return MeetBucket.today;
  }

  /// Years with past meets, newest first (ignoring placeholder dates such
  /// as 1900 that some LiftingCast meets carry).
  List<int> get years {
    final ys = <int>{
      for (final m in _all)
        if (m.date != null && m.date!.year >= 2000 && bucketOf(m) == MeetBucket.past) m.date!.year,
    }.toList()
      ..sort((a, b) => b.compareTo(a));
    return ys;
  }

  /// Meets in [bucket] (or every bucket when null) matching [query],
  /// [filter] and [year]. Past meets newest first, upcoming soonest first.
  List<MeetListing> list({MeetBucket? bucket, String query = '', MeetFilter filter = MeetFilter.all, int? year}) {
    final q = query.trim().toLowerCase();
    final key = '${bucket?.index}|$q|${filter.index}|$year';
    return _memo[key] ??= () {
      final out = [
        for (final m in _all)
          if ((bucket == null || bucketOf(m) == bucket) &&
              (q.isEmpty || m.search.contains(q)) &&
              filter.matches(m.name, m.federation) &&
              (year == null || m.date?.year == year))
            m,
      ];
      // _all is newest first; upcoming reads soonest first.
      if (bucket == MeetBucket.upcoming) return out.reversed.toList();
      return out;
    }();
  }

  int countIn(MeetBucket bucket, {String query = '', MeetFilter filter = MeetFilter.all, int? year}) =>
      list(bucket: bucket, query: query, filter: filter, year: year).length;

  /// Shows saved meets at once, then refreshes and keeps refreshing.
  Future<void> start() async {
    await _restore();
    await _loadIndex();
    await refresh();
    if (_disposed) return;
    final last = oplUpdated;
    if (fetchOplRecent != null && (last == null || _clock().difference(last) >= oplInterval)) {
      unawaited(refreshOpl());
    }
    _timer?.cancel();
    _timer = Timer.periodic(interval, (_) => refresh());
    _oplTimer?.cancel();
    if (fetchOplRecent != null) _oplTimer = Timer.periodic(oplInterval, (_) => refreshOpl());
  }

  /// Refreshes LiftingCast (and OpenPowerlifting when [all]).
  Future<void> refresh({bool all = false}) async {
    if (all) unawaited(refreshOpl());
    if (refreshing || _disposed) return;
    refreshing = true;
    _notify();
    try {
      final fresh = await fetch();
      final now = _clock();
      // The very first list is the baseline, not "new".
      final baseline = _meets.isEmpty;
      for (final m in fresh) {
        if (!_meets.containsKey(m.id)) _firstSeen[m.id] = baseline ? null : now;
        _meets[m.id] = m;
      }
      _listed = {for (final m in fresh) m.id};
      unawaited(_probeEndDates());
      lastUpdated = now;
      error = null;
      loaded = true;
      _changed();
      await _save();
    } catch (e) {
      error = '$e';
    } finally {
      refreshing = false;
      _notify();
    }
  }

  bool _oplRefreshing = false;

  /// Adds the meets OpenPowerlifting has published since the bundled index.
  Future<void> refreshOpl() async {
    final f = fetchOplRecent;
    if (f == null || _oplRefreshing || _disposed) return;
    _oplRefreshing = true;
    try {
      final fresh = await f();
      final known = {for (final r in _oplIndex) r.key: r};
      final baseline = oplUpdated == null && _oplRecent.isEmpty;
      final now = _clock();
      for (final r in fresh) {
        if (!baseline && !known.containsKey(r.key) && !_oplRecent.containsKey(r.key)) _oplFirstSeen[r.key] = now;
        final old = _oplRecent[r.key];
        // Keep what the bundled index knows about attempts.
        final indexed = known[r.key];
        _oplRecent[r.key] = indexed != null
            ? indexed.withPath(r.path!)
            : (old != null && old.path == r.path ? old : r);
      }
      oplUpdated = now;
      oplError = null;
      _changed();
      await _saveOpl();
    } catch (e) {
      oplError = '$e';
    } finally {
      _oplRefreshing = false;
      _notify();
    }
  }

  /// Remembers a meet's OpenPowerlifting page once it has been looked up.
  void rememberPath(OplMeetRef ref, String path, {bool? hasAttempts}) {
    _oplRecent[ref.key] = ref.withPath(path, hasAttempts: hasAttempts);
    _changed();
    unawaited(_saveOpl());
  }

  Future<void> _loadIndex() async {
    final load = loadIndex;
    if (load == null) return;
    try {
      final index = await load();
      _oplIndex = index.meets;
      oplSnapshot = index.snapshot;
      oplSince = index.since;
      loaded = loaded || _oplIndex.isNotEmpty;
      _changed();
    } catch (e) {
      oplError = '$e';
    }
    _notify();
  }

  // ---------------------------------------------------------------------------

  List<MeetListing> _merge() {
    final opl = <String, OplMeetRef>{for (final r in _oplIndex) r.key: r, ..._oplRecent};
    final byDay = <String, List<OplMeetRef>>{};
    for (final r in opl.values) {
      byDay.putIfAbsent(r.date, () => []).add(r);
    }
    final matched = <String>{};
    final out = <MeetListing>[];
    OplMeetRef? oplFor(String name, DateTime? d) {
      if (d == null) return null;
      OplMeetRef? hit;
      var best = 0.0;
      for (var shift = -1; shift <= 1; shift++) {
        final day = d.add(Duration(days: shift)).toIso8601String().substring(0, 10);
        for (final r in byDay[day] ?? const <OplMeetRef>[]) {
          final s = nameSimilarity(name, r.name);
          if (s > best && !matched.contains(r.key)) {
            best = s;
            hit = r;
          }
        }
      }
      if (best < 0.5) return null;
      matched.add(hit!.key);
      return hit;
    }

    // "… Day 1" / "… Day 2" meets of one event become one listing.
    final groups = <String, List<(int, LcMeetSummary)>>{};
    for (final lc in _meets.values) {
      final day = dayOf(lc.name);
      if (day == null || lc.date == null) continue;
      groups.putIfAbsent(_groupKey(day.$1), () => []).add((day.$2, lc));
    }
    // "Texas Collegiate State Championships" next to "… - Day 2": the
    // meet without a day number is the first day.
    for (final lc in _meets.values) {
      if (lc.date == null || dayOf(lc.name) != null) continue;
      final g = groups[_groupKey(lc.name)];
      if (g == null || g.any((x) => x.$1 == 1)) continue;
      if (g.any((x) => x.$2.date!.difference(lc.date!).inDays.abs() > 14 || x.$2.date!.isBefore(lc.date!))) continue;
      g.add((1, lc));
    }
    // Each day of an event is a meet of its own: "… Day 1", "… Day 2".
    final grouped = <String>{};
    final base = <MeetListing>[];
    for (final g in groups.values) {
      if (g.length < 2) continue;
      g.sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.date!.compareTo(b.$2.date!));
      // Days of one event are within a couple of weeks of each other.
      if (g.last.$2.date!.difference(g.first.$2.date!).inDays.abs() > 14) continue;
      final first = g.first.$2;
      final name = dayOf(first.name)?.$1 ?? first.name;
      final dates = [for (final x in g) x.$2.date!]..sort();
      final ref = oplFor(name, dates.first);
      for (final (n, lc) in g) {
        base.add(MeetListing(id: lc.id, name: name, date: lc.date, lc: lc, opl: ref, dayNumber: n, dayTotal: g.length));
      }
      grouped.addAll(g.map((x) => x.$2.id));
    }

    // One LiftingCast meet over several days (its schedule says so): a
    // listing per day, each opening that day only.
    for (final lc in _meets.values) {
      if (grouped.contains(lc.id)) continue;
      final end = _endDates[lc.id];
      final days = end != null && lc.date != null && end.isAfter(lc.date!) ? end.difference(lc.date!).inDays + 1 : 1;
      final single = MeetListing(id: lc.id, name: lc.name, date: lc.date, lc: lc, opl: oplFor(lc.name, lc.date), dayTotal: days);
      if (days == 1) {
        base.add(single);
      } else {
        for (var n = 1; n <= days; n++) {
          base.add(single.withPart(MeetPart(day: n), day: n));
        }
      }
    }
    for (final r in opl.values) {
      if (matched.contains(r.key)) continue;
      base.add(MeetListing(id: 'opl:${r.key}', name: r.name, date: r.day, opl: r));
    }

    // Meets seen to have more days, or raw and equipped lifters, than the
    // list could tell: one listing per part.
    for (final m in base) {
      final known = partsMemory.partsOf(m.sourceKey);
      final mine = [
        for (final p in known)
          if (m.part?.day == null || p.day == m.part!.day) p,
      ];
      if (mine.length < 2) {
        out.add(m);
        continue;
      }
      final days = {for (final p in known) p.day}.length;
      for (final p in mine) {
        out.add(MeetListing(
          id: m.withPart(p, day: p.day).id,
          name: m.name,
          date: p.day != null && m.part == null && m.date != null ? m.date!.add(Duration(days: p.day! - 1)) : m.date,
          lc: m.lc,
          opl: m.opl,
          part: p,
          dayNumber: p.day ?? m.dayNumber,
          dayTotal: p.day != null ? days : m.dayTotal,
        ));
      }
    }
    out.sort((a, b) {
      final byDate = (b.date ?? DateTime(9999)).compareTo(a.date ?? DateTime(9999));
      if (byDate != 0) return byDate;
      final byName = a.name.compareTo(b.name);
      if (byName != 0) return byName;
      final byDay = (a.dayNumber ?? 0).compareTo(b.dayNumber ?? 0);
      if (byDay != 0) return byDay;
      // Raw before equipped.
      return (a.part?.equipment ?? '').compareTo(b.part?.equipment ?? '') * -1;
    });
    return out;
  }

  static final _dayWord = RegExp(r'[\s\-–:,(]*\bday\s*#?\s*(\d{1,2})\b[\s\-–:,)]*', caseSensitive: false);

  /// "2026 IDFPA World Championships - Day 2" → ("2026 IDFPA World
  /// Championships", 2); null when the name has no day number.
  static (String, int)? dayOf(String name) {
    final m = _dayWord.firstMatch(name);
    if (m == null) return null;
    final rest = name.substring(m.end);
    final base = '${name.substring(0, m.start)} $rest'.replaceAll(RegExp(r'\s+'), ' ').trim();
    return base.isEmpty ? null : (base, int.parse(m.group(1)!));
  }

  /// Lower case, letters and digits only, no years ("2026 🤠 Texas …" and
  /// "🤠 Texas …" are the same event).
  static String _groupKey(String base) => base
      .toLowerCase()
      .replaceAll(RegExp(r'\b(19|20)\d{2}\b'), ' ')
      .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
      .trim();

  // ---------------------------------------------------------------------------
  // Meets that run over more than one day as a single LiftingCast meet

  /// Last day per LiftingCast meet id, from its published schedule (equal
  /// to its date for one-day meets). Looked up once per meet.
  final _endDates = <String, DateTime>{};
  bool _probing = false;

  /// Looks up the schedule of recent meets (dated up to [probeBack] ago)
  /// that might still be running, e.g. a Saturday–Sunday meet LiftingCast
  /// dates Saturday. One small request per meet, once.
  Future<void> _probeEndDates() async {
    final probe = probeEndDate;
    if (probe == null || _probing || _disposed) return;
    _probing = true;
    try {
      final now = _clock();
      final today = DateTime(now.year, now.month, now.day);
      final due = [
        for (final m in _meets.values)
          if (m.date != null &&
              !_endDates.containsKey(m.id) &&
              dayOf(m.name) == null &&
              !m.date!.isAfter(today) &&
              today.difference(m.date!).inDays <= probeBack.inDays)
            m,
      ]..sort((a, b) => b.date!.compareTo(a.date!));
      var changed = false;
      for (final m in due.take(40)) {
        if (_disposed) return;
        try {
          final end = await probe(m.id, m.date!);
          _endDates[m.id] = end ?? m.date!;
          changed = changed || (end != null && end.isAfter(m.date!));
        } catch (_) {
          // Try again on a later refresh.
        }
      }
      if (changed) {
        _changed();
        _notify();
      }
      await _save();
    } finally {
      _probing = false;
    }
  }

  static const _stop = {
    'usa', 'powerlifting', 'usapl', 'the', 'of', 'and', 'at', 'in', 'meet', 'annual', 'presents', //
    'pa', 'america', 'ipf', 'uspa', 'wrpf', 'plu', 'championships', 'championship', 'champs',
  };

  static Set<String> _tokens(String name) => {
        for (final t in name.toLowerCase().split(RegExp(r'[^a-z0-9]+')))
          if (t.length > 1 && !_stop.contains(t) && !RegExp(r'\d').hasMatch(t)) t,
      };

  /// 0–1: how alike two meet names are, ignoring years, sanction numbers
  /// and federation words ("2026 USA Powerlifting Piney Woods Open
  /// TX-2026-40" vs "Piney Woods Open" = 1).
  static double nameSimilarity(String a, String b) {
    final x = _tokens(a), y = _tokens(b);
    if (x.isEmpty || y.isEmpty) return 0;
    final common = x.intersection(y).length;
    if (common == y.length || common == x.length) return common >= 2 || x.length == y.length ? 1 : 0.4;
    return common / x.union(y).length;
  }

  void _changed() {
    _merged = null;
    _memo.clear();
  }

  Future<void> _restore() async {
    try {
      prefs ??= await SharedPreferences.getInstance();
      final raw = prefs!.getString(storageKey);
      if (raw != null) {
        for (final e in (jsonDecode(raw) as List).cast<Map>()) {
          final id = e['i'] as String;
          _meets[id] = LcMeetSummary(
            id: id,
            name: e['n'] as String? ?? '',
            date: DateTime.tryParse(e['d'] as String? ?? ''),
          );
          _firstSeen[id] = DateTime.tryParse(e['s'] as String? ?? '');
          if (DateTime.tryParse(e['e'] as String? ?? '') case final end?) _endDates[id] = end;
        }
      }
      final opl = prefs!.getString(oplStorageKey);
      if (opl != null) {
        final j = jsonDecode(opl) as Map<String, dynamic>;
        for (final r in (j['refs'] as List? ?? const []).cast<Map<String, dynamic>>()) {
          final ref = OplMeetRef.fromJson(r);
          _oplRecent[ref.key] = ref;
        }
        for (final e in (j['seen'] as Map? ?? const {}).entries) {
          final t = DateTime.tryParse('${e.value}');
          if (t != null) _oplFirstSeen['${e.key}'] = t;
        }
        oplUpdated = DateTime.tryParse(j['at'] as String? ?? '');
      }
      loaded = _meets.isNotEmpty;
      _changed();
      _notify();
    } catch (_) {
      // A damaged archive is rebuilt by the next refresh.
    }
  }

  Future<void> _save() async {
    final p = prefs;
    if (p == null) return;
    final all = _meets.values.toList()
      ..sort((a, b) => (b.date ?? DateTime(1970)).compareTo(a.date ?? DateTime(1970)));
    await p.setString(storageKey, jsonEncode([
      for (final m in all.take(maxSaved))
        {
          'i': m.id,
          'n': m.name,
          if (m.date != null) 'd': m.date!.toIso8601String().substring(0, 10),
          if (_firstSeen[m.id] != null) 's': _firstSeen[m.id]!.toIso8601String(),
          if (_endDates[m.id] != null) 'e': _endDates[m.id]!.toIso8601String().substring(0, 10),
        },
    ]));
  }

  Future<void> _saveOpl() async {
    final p = prefs;
    if (p == null) return;
    final refs = _oplRecent.values.toList()..sort((a, b) => b.date.compareTo(a.date));
    final now = _clock();
    await p.setString(oplStorageKey, jsonEncode({
      'at': oplUpdated?.toIso8601String(),
      'refs': [for (final r in refs.take(maxOplSaved)) r.toJson()],
      'seen': {
        for (final e in _oplFirstSeen.entries)
          if (now.difference(e.value) < newFor) e.key: e.value.toIso8601String(),
      },
    }));
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    partsMemory.removeListener(_partsChanged);
    _timer?.cancel();
    _oplTimer?.cancel();
    super.dispose();
  }
}
