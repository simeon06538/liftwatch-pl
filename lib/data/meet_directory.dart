import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'liftingcast_client.dart';

enum MeetBucket { today, past, upcoming }

extension MeetBucketX on MeetBucket {
  String get label => switch (this) {
        MeetBucket.today => 'Today',
        MeetBucket.past => 'Past',
        MeetBucket.upcoming => 'Upcoming',
      };
}

/// Quick filters for the meet list, matched against meet names.
enum MeetFilter { all, collegiate, usapl, powerliftingAmerica, uspa, wrpf }

extension MeetFilterX on MeetFilter {
  String get label => switch (this) {
        MeetFilter.all => 'All',
        MeetFilter.collegiate => 'Collegiate',
        MeetFilter.usapl => 'USAPL',
        MeetFilter.powerliftingAmerica => 'Powerlifting America',
        MeetFilter.uspa => 'USPA',
        MeetFilter.wrpf => 'WRPF',
      };

  bool matches(String name) {
    final n = name.toLowerCase();
    return switch (this) {
      MeetFilter.all => true,
      MeetFilter.collegiate => n.contains('collegiate') || n.contains('college') || n.contains('universit'),
      MeetFilter.usapl => n.contains('usa powerlifting') || n.contains('usapl'),
      MeetFilter.powerliftingAmerica => n.contains('powerlifting america'),
      MeetFilter.uspa => RegExp(r'\buspa\b').hasMatch(n),
      MeetFilter.wrpf => n.contains('wrpf'),
    };
  }
}

/// Every LiftingCast meet this device has seen, kept up to date.
///
/// LiftingCast's public list only covers roughly the last five weeks plus
/// upcoming meets. Each refresh is merged into an archive saved on the
/// device, so meets stay listed (and replayable) after they drop off
/// LiftingCast's list. The list refreshes itself every [interval].
class MeetDirectory extends ChangeNotifier {
  MeetDirectory({
    required this.fetch,
    this.prefs,
    this.interval = const Duration(minutes: 1),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final Future<List<LcMeetSummary>> Function() fetch;
  final Duration interval;
  final DateTime Function() _clock;

  /// Where the archive is saved; looked up on first use when null.
  SharedPreferences? prefs;

  static const storageKey = 'meets.archive.v1';
  static const maxSaved = 5000;

  /// How long a meet counts as new after it first appears.
  static const newFor = Duration(hours: 24);

  final _meets = <String, LcMeetSummary>{};
  final _firstSeen = <String, DateTime?>{};
  Set<String> _listed = {};
  Timer? _timer;
  bool _disposed = false;

  DateTime? lastUpdated;
  String? error;
  bool refreshing = false;

  /// True once the archive or a network list has been read.
  bool loaded = false;

  int get count => _meets.length;

  /// No longer on LiftingCast's list; kept from an earlier refresh.
  bool isSavedOnly(String id) => lastUpdated != null && !_listed.contains(id);

  bool isNew(String id) {
    final seen = _firstSeen[id];
    return seen != null && _clock().difference(seen) < newFor;
  }

  int get newCount => _meets.keys.where(isNew).length;

  MeetBucket bucketOf(LcMeetSummary m) {
    final d = m.date;
    if (d == null) return MeetBucket.upcoming;
    final now = _clock();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(d.year, d.month, d.day);
    if (day.isBefore(today)) return MeetBucket.past;
    if (day.isAfter(today)) return MeetBucket.upcoming;
    return MeetBucket.today;
  }

  /// Meets in [bucket] (or every bucket when [bucket] is null) matching
  /// [query] and [filter]. Past meets newest first, upcoming soonest first.
  List<LcMeetSummary> list({MeetBucket? bucket, String query = '', MeetFilter filter = MeetFilter.all}) {
    final q = query.trim().toLowerCase();
    final out = _meets.values
        .where((m) => bucket == null || bucketOf(m) == bucket)
        .where((m) => q.isEmpty || m.name.toLowerCase().contains(q))
        .where((m) => filter.matches(m.name))
        .toList();
    int byDate(LcMeetSummary a, LcMeetSummary b) =>
        (a.date ?? DateTime(9999)).compareTo(b.date ?? DateTime(9999));
    out.sort((a, b) {
      final ab = bucketOf(a), bb = bucketOf(b);
      if (ab != bb) return ab.index.compareTo(bb.index);
      final d = ab == MeetBucket.upcoming ? byDate(a, b) : byDate(b, a);
      return d != 0 ? d : a.name.compareTo(b.name);
    });
    return out;
  }

  int countIn(MeetBucket bucket, {String query = '', MeetFilter filter = MeetFilter.all}) =>
      list(bucket: bucket, query: query, filter: filter).length;

  /// Shows saved meets at once, then refreshes and keeps refreshing.
  Future<void> start() async {
    await _restore();
    await refresh();
    if (_disposed) return;
    _timer?.cancel();
    _timer = Timer.periodic(interval, (_) => refresh());
  }

  Future<void> refresh() async {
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
      lastUpdated = now;
      error = null;
      loaded = true;
      await _save();
    } catch (e) {
      error = '$e';
    } finally {
      refreshing = false;
      _notify();
    }
  }

  Future<void> _restore() async {
    try {
      prefs ??= await SharedPreferences.getInstance();
      final raw = prefs!.getString(storageKey);
      if (raw == null) return;
      for (final e in (jsonDecode(raw) as List).cast<Map>()) {
        final id = e['i'] as String;
        _meets[id] = LcMeetSummary(
          id: id,
          name: e['n'] as String? ?? '',
          date: DateTime.tryParse(e['d'] as String? ?? ''),
        );
        _firstSeen[id] = DateTime.tryParse(e['s'] as String? ?? '');
      }
      loaded = _meets.isNotEmpty;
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
        },
    ]));
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}
