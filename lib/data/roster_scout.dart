import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/meet_models.dart';
import 'openpowerlifting_client.dart';

/// Looks up a roster's lifters on OpenPowerlifting and sums up each one's
/// recent history: best lifts and total, latest class and bodyweight.
///
/// Each name is one request for the lifter's public profile page (for a
/// name several lifters share, the page lists all of them; the one who
/// fits the meet is picked per meet). Lookups run a few at a time and are
/// cached on the device for [cacheFor] (only public OpenPowerlifting
/// results are kept, keyed by name).
class RosterScout extends ChangeNotifier {
  RosterScout({
    Future<List<OplLifter>> Function(String name)? lookup,
    this.prefs,
    this.concurrency = 3,
    this.cacheFor = const Duration(days: 3),
    DateTime Function()? clock,
  })  : _lookup = lookup ?? _profileLookup,
        _clock = clock ?? DateTime.now;

  /// The profile page of the name, else of its first-name variants
  /// ("Mike Slabic" is "Michael Slabic" on OpenPowerlifting).
  static Future<List<OplLifter>> _profileLookup(String name) async {
    for (final variant in nameVariants(name)) {
      final want = normalize(variant);
      final found = [
        for (final f in await _client.lifterPage(OpenPowerliftingClient.usernameFor(variant)))
          if (normalize(f.name) == want) f,
      ];
      if (found.isNotEmpty) return found;
    }
    return const [];
  }

  static const _nicknames = [
    ['will', 'william', 'bill', 'billy'], ['mike', 'michael', 'mikey'], ['matt', 'matthew'],
    ['chris', 'christopher'], ['alex', 'alexander', 'alexandra', 'alexis'], ['joe', 'joseph', 'joey'],
    ['tom', 'thomas', 'tommy'], ['nick', 'nicholas', 'nicolas'], ['dan', 'daniel', 'danny'],
    ['jim', 'james', 'jimmy', 'jamie'], ['bob', 'robert', 'rob', 'bobby', 'robbie'], ['ben', 'benjamin'],
    ['sam', 'samuel', 'samantha'], ['tony', 'anthony'], ['andy', 'andrew', 'drew'], ['josh', 'joshua'],
    ['jake', 'jacob'], ['zach', 'zachary', 'zack'], ['liz', 'elizabeth', 'beth', 'lizzie'],
    ['kate', 'katherine', 'katie', 'kathryn', 'catherine', 'cat'], ['jen', 'jennifer', 'jenny'],
    ['steve', 'steven', 'stephen'], ['dave', 'david'], ['rick', 'richard', 'rich', 'ricky'],
    ['ed', 'edward', 'eddie'], ['greg', 'gregory'], ['jon', 'jonathan', 'johnny'], ['tim', 'timothy'],
    ['pat', 'patrick', 'patricia'], ['ken', 'kenneth', 'kenny'], ['ron', 'ronald'], ['don', 'donald'],
    ['abby', 'abigail'], ['maddie', 'madison', 'madeline'], ['becky', 'rebecca'], ['vicky', 'victoria'],
    ['jess', 'jessica', 'jessie'], ['nate', 'nathan', 'nathaniel'], ['jeff', 'jeffrey'], ['max', 'maxwell'],
    ['gabe', 'gabriel'], ['mandy', 'amanda'], ['cam', 'cameron'], ['theo', 'theodore'], ['manny', 'manuel'],
    ['fred', 'frederick'], ['charlie', 'charles', 'chuck'], ['harry', 'harold', 'henry'], ['jack', 'john'],
  ];

  /// [name] first, then up to three first-name variants.
  static List<String> nameVariants(String name) {
    final parts = normalize(name).split(' ');
    final out = [name];
    if (parts.length < 2) return out;
    for (final group in _nicknames) {
      if (!group.contains(parts.first)) continue;
      for (final alt in group) {
        if (alt != parts.first && out.length < 4) out.add([alt, ...parts.skip(1)].join(' '));
      }
    }
    return out;
  }

  static final _client = OpenPowerliftingClient();
  final Future<List<OplLifter>> Function(String name) _lookup;
  final int concurrency;
  final Duration cacheFor;
  final DateTime Function() _clock;
  SharedPreferences? prefs;

  static const storageKey = 'scout.v2';
  static const maxSaved = 300;

  /// Normalized name → every lifter with that name (empty = none).
  final _history = <String, List<OplLifter>>{};
  final _fetchedAt = <String, DateTime>{};
  final _queue = <String>[];
  final _pending = <String>{};
  final _failed = <String>{};
  int _running = 0;
  bool _restored = false;
  bool _disposed = false;

  bool get busy => _pending.isNotEmpty;
  int get pendingCount => _pending.length;

  bool isPending(String name) => _pending.contains(normalize(name));
  bool isKnown(String name) => _history.containsKey(normalize(name));
  bool failed(String name) => _failed.contains(normalize(name));

  /// Queues lookups for [names] not looked up yet.
  Future<void> scout(Iterable<String> names) async {
    await _restore();
    for (final n in names) {
      final k = normalize(n);
      if (k.isEmpty || _pending.contains(k)) continue;
      final at = _fetchedAt[k];
      if (_history.containsKey(k) && at != null && _clock().difference(at) < cacheFor) continue;
      _pending.add(k);
      _failed.remove(k);
      _queue.add(n);
    }
    _notify();
    _pump();
  }

  void _pump() {
    while (_running < concurrency && _queue.isNotEmpty) {
      final name = _queue.removeAt(0);
      final key = normalize(name);
      _running++;
      unawaited(() async {
        try {
          final found = await _lookup(name);
          // Only the exact name (or a first-name variant of it) counts.
          final ok = {for (final v in nameVariants(name)) normalize(v)};
          _history[key] = [for (final f in found) if (ok.contains(normalize(f.name))) f];
          _fetchedAt[key] = _clock();
        } catch (_) {
          _failed.add(key);
        } finally {
          _pending.remove(key);
          _running--;
          _notify();
          if (_queue.isEmpty && _running == 0) unawaited(_save());
          _pump();
        }
      }());
    }
  }

  /// Uses [history] for [name] (a handler picked the right lifter by hand).
  void assign(String name, OplLifter history) {
    final k = normalize(name);
    _history[k] = [history];
    _fetchedAt[k] = _clock();
    _pending.remove(k);
    _failed.remove(k);
    _notify();
    unawaited(_save());
  }

  /// Summary for one lifter of a meet on [meetDate] (results from before
  /// that day only), or null when not found / not looked up yet.
  ///
  /// When several lifters share the name, the one of the right sex with
  /// the most recent meet is used and [ScoutLine.namesakes] counts the
  /// others active in the last three years.
  ScoutLine? lineFor(String name, {required String gender, required String equipment, DateTime? meetDate}) {
    final candidates = _history[normalize(name)];
    if (candidates == null || candidates.isEmpty) return null;
    final before = meetDate ?? _clock();
    final lines = [
      for (final h in candidates) ?summarize(h, gender: gender, equipment: equipment, before: before),
    ]..sort((a, b) => b.lastDate.compareTo(a.lastDate));
    if (lines.isEmpty) return null;
    final cutoff = before.subtract(const Duration(days: 365 * 3)).toIso8601String().substring(0, 10);
    final active = lines.skip(1).where((s) => s.lastDate.compareTo(cutoff) >= 0).length;
    return active > 0 ? lines.first.withNamesakes(active) : lines.first;
  }

  /// Best lifts and total over the two years before [before] in matching
  /// equipment (falling back to any equipment, then to all time).
  static ScoutLine? summarize(OplLifter h, {required String gender, required String equipment, required DateTime before}) {
    final day = before.toIso8601String().substring(0, 10);
    final past = [for (final r in h.results) if (r.date.compareTo(day) < 0) r]..sort((a, b) => b.date.compareTo(a.date));
    if (past.isEmpty) return null;
    final sex = past.first.sex.toUpperCase().startsWith('F') ? 'F' : (past.first.sex.isEmpty ? '' : 'M');
    if (gender.isNotEmpty && sex.isNotEmpty && sex != (gender.toUpperCase().startsWith('F') ? 'F' : 'M')) return null;

    bool rawish(String e) {
      final s = e.toLowerCase();
      return s.isEmpty || s == 'raw' || s == 'wraps' || s.contains('straps');
    }

    final wantRaw = rawish(equipment);
    final cutoff = before.subtract(const Duration(days: 730)).toIso8601String().substring(0, 10);
    final recent = [for (final r in past) if (r.date.compareTo(cutoff) >= 0) r];
    final sameEq = [for (final r in recent) if (rawish(r.equipment) == wantRaw) r];
    final allSameEq = [for (final r in past) if (rawish(r.equipment) == wantRaw) r];
    final pool = sameEq.isNotEmpty ? sameEq : (recent.isNotEmpty ? recent : (allSameEq.isNotEmpty ? allSameEq : past));
    double? max(double? Function(OplResult) f) {
      double? m;
      for (final r in pool) {
        final v = f(r);
        if (v != null && v > 0 && (m == null || v > m)) m = v;
      }
      return m;
    }

    OplResult? bestTotal;
    for (final r in pool) {
      if ((r.total ?? 0) > (bestTotal?.total ?? 0) && (r.event.isEmpty || r.event == 'SBD')) bestTotal = r;
    }
    final last = past.first;
    return ScoutLine(
      oplName: h.name,
      username: h.username,
      sex: sex,
      equipment: last.equipment,
      weightClass: last.weightClass,
      bodyweight: last.bodyweight,
      squat: max((r) => r.squat),
      bench: max((r) => r.bench),
      deadlift: max((r) => r.deadlift),
      total: bestTotal?.total,
      totalDate: bestTotal?.date ?? '',
      totalMeet: bestTotal?.meetName ?? '',
      lastDate: last.date,
      lastMeet: last.meetName,
      lastTotal: last.total,
      meets: past.length,
      recent: identical(pool, sameEq) || identical(pool, recent),
    );
  }

  /// Lower case, no accents or punctuation, no "#1" disambiguator.
  static String normalize(String name) => OpenPowerliftingClient.foldName(name);

  Future<void> _restore() async {
    if (_restored) return;
    _restored = true;
    try {
      prefs ??= await SharedPreferences.getInstance();
      final raw = prefs!.getString(storageKey);
      if (raw == null) return;
      final j = jsonDecode(raw) as Map<String, dynamic>;
      for (final e in j.entries) {
        final v = e.value as Map<String, dynamic>;
        final at = DateTime.tryParse(v['at'] as String? ?? '');
        if (at == null || _clock().difference(at) >= cacheFor) continue;
        _fetchedAt[e.key] = at;
        _history[e.key] = [
          for (final c in (v['c'] as List? ?? const []).cast<Map<String, Object?>>())
            OplLifter(
              name: c['n'] as String? ?? '',
              username: c['u'] as String? ?? '',
              results: [for (final r in (c['r'] as List? ?? const []).cast<Map<String, Object?>>()) OplResult.fromJson(r)],
            ),
        ];
      }
    } catch (_) {
      // A damaged cache is rebuilt by the next lookups.
    }
  }

  Future<void> _save() async {
    final p = prefs;
    if (p == null) return;
    final keys = _fetchedAt.keys.toList()..sort((a, b) => _fetchedAt[b]!.compareTo(_fetchedAt[a]!));
    await p.setString(storageKey, jsonEncode({
      for (final k in keys.take(maxSaved))
        k: {
          'at': _fetchedAt[k]!.toIso8601String(),
          'c': [
            for (final h in (_history[k] ?? const <OplLifter>[]).take(6))
              {'n': h.name, 'u': h.username, 'r': [for (final r in h.results.take(40)) r.toJson()]},
          ],
        },
    }));
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
