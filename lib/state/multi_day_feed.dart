import 'dart:async';

import '../models/meet_models.dart';
import 'meet_feed.dart';

/// One day of a meet that LiftingCast runs as a separate meet per day
/// ("… Day 1", "… Day 2").
class DaySource {
  const DaySource({required this.meetId, required this.number, this.date});

  final String meetId;
  final int number;
  final DateTime? date;
}

/// Follows every day of a split multi-day meet and shows them as one
/// meet: all lifters (each tagged with their day), every day's platforms,
/// so Best Lifter, team points, rivals and head to head cover the whole
/// event. Today's day is followed at full speed (live feed plus a check
/// every second); the other days are re-checked now and then.
class MultiDayFeed implements MeetFeed, FeedCheck {
  MultiDayFeed({
    required this.id,
    required this.name,
    required this.days,
    MeetFeed Function(DaySource day, {required bool primary})? feedFor,
    DateTime Function()? clock,
  })  : _feedFor = feedFor ?? _liftingCast,
        _clock = clock ?? DateTime.now;

  final String id;
  final String name;
  final List<DaySource> days;
  final MeetFeed Function(DaySource day, {required bool primary}) _feedFor;
  final DateTime Function() _clock;

  static MeetFeed _liftingCast(DaySource d, {required bool primary}) => primary
      ? LiftingCastFeed(d.meetId)
      : LiftingCastFeed(d.meetId, quickEvery: const Duration(seconds: 30), checkEvery: const Duration(minutes: 5));

  final _feeds = <int, MeetFeed>{};
  final _subs = <StreamSubscription<MeetState>>[];
  final _states = StreamController<MeetState>.broadcast();
  MeetState? _current;
  bool _disposed = false;
  late int _primary = _pickPrimary();

  /// Today's day, else the latest day that has started, else the first.
  int _pickPrimary() {
    final now = _clock();
    final today = DateTime(now.year, now.month, now.day);
    var pick = days.first.number;
    for (final d in days) {
      final date = d.date;
      if (date == null) continue;
      final day = DateTime(date.year, date.month, date.day);
      if (!day.isAfter(today)) pick = d.number;
    }
    return pick;
  }

  MeetFeed? get _main => _feeds[_primary];

  @override
  Stream<MeetState> get states => _states.stream;
  @override
  MeetState? get current => _current;
  @override
  String get status => _main?.status ?? 'Connecting…';
  @override
  bool get isLive => _main?.isLive ?? false;
  @override
  List<String> get suggestedWatch => const [];
  @override
  String? get suggestedQtMeet => name.toLowerCase().contains('collegiate') ? 'USAPL Collegiate Nationals' : null;

  @override
  Future<void> start() async {
    final errors = <Object>[];
    await Future.wait([
      for (final d in days)
        () async {
          final f = _feedFor(d, primary: d.number == _primary);
          _feeds[d.number] = f;
          _subs.add(f.states.listen((_) => _merge()));
          try {
            await f.start();
          } catch (e) {
            errors.add(e);
            _feeds.remove(d.number);
            f.dispose();
          }
        }(),
    ]);
    if (_feeds.isEmpty) throw errors.isEmpty ? StateError('No day of "$name" could be loaded.') : errors.first;
    if (!_feeds.containsKey(_primary)) _primary = _feeds.keys.reduce((a, b) => a > b ? a : b);
    _merge();
  }

  void _merge() {
    if (_disposed) return;
    final parts = [
      for (final d in days)
        if (_feeds[d.number]?.current case final s?) (d, s),
    ];
    if (parts.isEmpty) return;
    final first = parts.first.$2;
    final lifters = <String, Lifter>{};
    final platforms = <PlatformState>[];
    final sessions = <String, SessionInfo>{};
    final records = <String, double>{};
    for (final (d, s) in parts) {
      for (final l in s.lifters.values) {
        lifters[l.id] = l.copyWith(day: d.number);
      }
      for (final p in s.platforms) {
        platforms.add(PlatformState(
          id: p.id,
          name: 'Day ${d.number} · ${p.name}',
          current: p.current,
          clockState: p.clockState,
          clockStartedAt: p.clockStartedAt,
          clockLength: p.clockLength,
          liveRefs: p.liveRefs,
          barAndCollars: p.barAndCollars,
          day: d.number,
        ));
      }
      for (final info in s.sessions.values) {
        sessions[SessionInfo.key(d.number, info.number)] =
            SessionInfo(day: d.number, number: info.number, label: info.label, start: info.start);
      }
      records.addAll(s.worldRecords);
    }
    _current = MeetState(
      id: id,
      name: name,
      source: MeetSource.liftingCast,
      lifters: lifters,
      platforms: platforms,
      date: first.date,
      federation: first.federation,
      units: first.units,
      updatedAt: _clock(),
      scoring: first.scoring,
      worldRecords: records,
      days: [for (final d in days) MeetDay(number: d.number, date: d.date, sourceId: d.meetId)],
      sessions: sessions,
    );
    _states.add(_current!);
  }

  // FeedCheck: the day being lifted is what the checks are about.
  FeedCheck? get _check => _main is FeedCheck ? _main as FeedCheck : null;

  @override
  DateTime? get lastChange {
    DateTime? last;
    for (final f in _feeds.values) {
      final t = f is FeedCheck ? (f as FeedCheck).lastChange : null;
      if (t != null && (last == null || t.isAfter(last))) last = t;
    }
    return last;
  }

  @override
  DateTime? get lastCheck => _check?.lastCheck;
  @override
  Duration get quickEvery => _check?.quickEvery ?? const Duration(seconds: 1);
  @override
  DateTime? get lastFullCheck => _check?.lastFullCheck;
  @override
  int get corrections => _feeds.values.whereType<FeedCheck>().fold(0, (s, f) => s + f.corrections);
  @override
  int get lastCorrections => _check?.lastCorrections ?? 0;
  @override
  String? get checkError => _check?.checkError;

  @override
  Future<void> checkNow() async {
    await Future.wait([for (final f in _feeds.values.whereType<FeedCheck>()) f.checkNow()]);
  }

  @override
  void dispose() {
    _disposed = true;
    for (final s in _subs) {
      s.cancel();
    }
    for (final f in _feeds.values) {
      f.dispose();
    }
    _states.close();
  }
}
