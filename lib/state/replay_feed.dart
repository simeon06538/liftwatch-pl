import 'dart:async';

import '../data/liftingcast_client.dart';
import '../data/liftingcast_mapper.dart';
import '../engine/lifting_order.dart';
import '../engine/scoring.dart';
import '../models/meet_models.dart';
import 'meet_feed.dart';

import '../l10n/l10n.dart';
/// Replays a finished meet attempt by attempt: a LiftingCast meet, or any
/// meet with a [loader] (OpenPowerlifting meets).
///
/// It starts from the real declared openers. On each platform the next lifter
/// is whoever the lifting-order engine says is up; that attempt's real
/// weight, three referee decisions, cards and result are revealed, then the
/// lifter's real next attempt is declared. This follows the meet's actual
/// sequence without relying on scorer-PC timestamps (some LiftingCast meets
/// have results stamped with a wrong clock).
class ReplayFeed implements MeetFeed, SpeedControl {
  ReplayFeed(this.meetId, {this.startAt, double speed = 1.0, LiftingCastClient? client, this.loader})
      : _client = client ?? LiftingCastClient() {
    this.speed = speed;
  }

  /// Loads the finished meet instead of LiftingCast (OpenPowerlifting).
  final Future<MeetState> Function()? loader;

  /// UL Lafayette's 2026 USA Powerlifting Collegiate Cup Series meet (LA-2026-07).
  static const lafayetteCollegiateCup = 'mruu3pp3amjo';

  final String meetId;

  /// Optional lift to start from: earlier lifts of the first session are
  /// shown as already lifted.
  final Lift? startAt;
  final LiftingCastClient _client;
  final _states = StreamController<MeetState>.broadcast();
  final _work = <String, Map<Lift, List<Attempt>>>{};
  final _runs = <String, _PlatformRun>{};
  late MeetState _full;
  MeetState? _current;
  String _status = 'Loading…';
  double _speed = 1;
  bool _disposed = false;
  List<String> _suggested = const [];

  String get stateId => 'replay-$meetId';

  @override
  Stream<MeetState> get states => _states.stream;
  @override
  MeetState? get current => _current;
  @override
  String get status => _status;
  @override
  bool get isLive => _status == 'Replaying';
  @override
  List<String> get suggestedWatch => _suggested;
  @override
  String? get suggestedQtMeet =>
      _full.name.toLowerCase().contains('collegiate') ? 'USAPL Collegiate Nationals' : null;

  @override
  double get speed => _speed;
  @override
  set speed(double v) => _speed = v.clamp(0.25, 8.0);

  /// Attempts actually lifted (a result with a weight), and how many are
  /// revealed so far.
  int get totalAttempts => _countReal();
  int get revealedAttempts =>
      _work.values.expand((m) => m.values).expand((l) => l).where((a) => a.done && a.declared).length;

  @override
  Future<void> start() async {
    final MeetState full;
    if (loader != null) {
      _client.close();
      full = await loader!();
    } else {
      final (docs, _) = await _client.loadMeet(meetId);
      _client.close();
      full = LiftingCastMapper.map(meetId, docs);
    }
    final lifted = full.lifters.values
        .expand((l) => l.attempts.values.expand((a) => a))
        .any((a) => a.done && a.declared);
    if (!lifted) {
      _status = 'Nothing to replay';
      throw LiftingCastException(loader != null
          ? tr('"{0}" has no attempts recorded, so there is nothing to replay. Its results are still listed.', [full.name])
          : tr('"{0}" has no lifted attempts on LiftingCast yet, so there is nothing to replay. Open it to follow it live.', [full.name]));
    }
    load(full);
    var delay = 500;
    for (final p in _full.platforms) {
      _schedule(p.id, () => _pick(p.id), Duration(milliseconds: delay));
      delay += 1700; // stagger the platforms
    }
  }

  /// Sets up the replay from a fully lifted meet (also used by tests).
  void load(MeetState full) {
    _full = full;
    _work.clear();
    for (final l in full.lifters.values) {
      _work[l.id] = {for (final lift in Lift.values) lift: <Attempt>[]};
      for (final lift in Lift.values) {
        _declareNext(l.id, lift, 1);
      }
    }
    if (startAt != null) _preReveal(startAt!);
    for (final p in full.platforms) {
      _runs[p.id] = _PlatformRun(p.barAndCollars, p.clockLength);
    }
    _suggested = _suggest();
    _status = 'Replaying';
    _emit();
  }

  /// Reveals the next attempt on [platformId] at once. Returns false when the
  /// platform has nothing left. Used by tests; the timers animate the same steps.
  bool step(String platformId) {
    final next = _next(platformId);
    if (next == null) return false;
    _reveal(next);
    _emit();
    return true;
  }

  // ---------------------------------------------------------------------------

  Attempt? _real(String lifterId, Lift lift, int n) => _full.lifter(lifterId)?.attempt(lift, n);

  int _countReal() => _full.lifters.values
      .expand((l) => l.attempts.values.expand((a) => a))
      .where((a) => a.number <= 3 && a.done && a.declared)
      .length;

  /// Next attempt the engine puts on this platform that really happened.
  QueueEntry? _next(String platformId) {
    final order = LiftingOrder.build(_state(), platformId);
    for (final e in order.queue) {
      final real = _real(e.lifter.id, e.lift, e.round);
      final declared = _work[e.lifter.id]?[e.lift]?.any((a) => a.number == e.round && a.declared) ?? false;
      if (declared && real != null && real.done) return e;
    }
    return null;
  }

  void _reveal(QueueEntry e) {
    final real = _real(e.lifter.id, e.lift, e.round)!;
    final list = _work[e.lifter.id]![e.lift]!;
    list.removeWhere((a) => a.number == e.round);
    list.add(real);
    // Earlier results with no weight (passes) are filled in now.
    for (var k = 1; k < e.round; k++) {
      final pass = _real(e.lifter.id, e.lift, k);
      if (pass != null && pass.done && !pass.declared && !list.any((a) => a.number == k)) list.add(pass);
    }
    list.sort((a, b) => a.number.compareTo(b.number));
    if (e.round < 3) _declareNext(e.lifter.id, e.lift, e.round + 1);
  }

  /// Declares the lifter's next real attempt on [lift], from attempt [n] on.
  /// A result with no weight (a pass or scratch) is not a lift: it is
  /// skipped here and filled in once a later attempt is revealed.
  void _declareNext(String lifterId, Lift lift, int n) {
    final list = _work[lifterId]![lift]!;
    for (var k = n; k <= 3; k++) {
      final real = _real(lifterId, lift, k);
      if (real == null || list.any((a) => a.number == k)) return;
      if (real.declared) {
        list
          ..add(Attempt(lift: lift, number: k, weight: real.weight))
          ..sort((a, b) => a.number.compareTo(b.number));
        return;
      }
      if (!real.done) return;
    }
  }

  void _preReveal(Lift startAt) {
    final firstSession = _full.lifters.values.map((l) => l.session).fold<int?>(null, (m, s) => m == null || s < m ? s : m);
    for (final l in _full.lifters.values.where((l) => l.session == firstSession)) {
      for (final lift in Lift.values.takeWhile((x) => x != startAt)) {
        _work[l.id]![lift] = [
          for (var n = 1; n <= 3; n++)
            if (_real(l.id, lift, n) case final a? when a.declared) a,
        ];
      }
    }
  }

  /// A UL Lafayette lifter (or, failing that, anyone) in the most contested
  /// class, plus the two rivals who finished closest to them.
  List<String> _suggest() {
    final groups = <String, List<Lifter>>{};
    for (final l in _full.lifters.values.where(Scoring.hasFullTotal)) {
      groups.putIfAbsent(Scoring.groupKey(l), () => []).add(l);
    }
    final firstSession = _full.lifters.values.map((l) => l.session).fold<int>(99, (m, s) => s < m ? s : m);
    List<String>? best;
    var bestScore = -1.0;
    for (final g in groups.values.where((g) => g.length >= 3)) {
      for (final me in g) {
        final home = me.team.toLowerCase().contains('lafayette') ? 100.0 : 0.0;
        final early = me.session == firstSession ? 50.0 : 0.0;
        final rivals = [...g.where((x) => x.id != me.id)]
          ..sort((a, b) => (Scoring.total(a) - Scoring.total(me)).abs()
              .compareTo((Scoring.total(b) - Scoring.total(me)).abs()));
        final gap = (Scoring.total(rivals.first) - Scoring.total(me)).abs();
        final score = home + early + g.length * 3 - gap / 5;
        if (score > bestScore) {
          bestScore = score;
          best = [me.id, ...rivals.take(2).map((r) => r.id)];
        }
      }
    }
    return best ?? const [];
  }

  MeetState _state() => MeetState(
        id: stateId,
        name: _full.name,
        source: MeetSource.replay,
        date: _full.date,
        federation: _full.federation,
        units: _full.units,
        scoring: _full.scoring,
        worldRecords: _full.worldRecords,
        note: _full.note,
        days: _full.days,
        sessions: _full.sessions,
        lifters: {
          // Copy the working lists so each emitted snapshot stays immutable.
          for (final l in _full.lifters.values)
            l.id: l.copyWith(attempts: {
              for (final e in _work[l.id]!.entries) e.key: List.unmodifiable(e.value),
            }),
        },
        platforms: [
          for (final p in _full.platforms)
            PlatformState(
              id: p.id,
              name: p.name,
              current: _runs[p.id]?.current,
              clockState: _runs[p.id]?.clock ?? ClockState.initial,
              clockStartedAt: _runs[p.id]?.clockStartedAt,
              clockLength: p.clockLength,
              liveRefs: _runs[p.id]?.liveRefs ?? const {},
              barAndCollars: p.barAndCollars,
            ),
        ],
        updatedAt: DateTime.now(),
      );

  void _emit() {
    if (_disposed) return;
    _current = _state();
    _states.add(_current!);
  }

  // ---------------------------------------------------------------------------
  // Animated phases per platform: clock → three lights → result → next.

  Duration _scaled(int ms) => Duration(milliseconds: (ms / _speed).round());

  void _schedule(String pid, void Function() fn, Duration after) {
    final run = _runs[pid]!;
    run.timer?.cancel();
    run.timer = Timer(after, () {
      if (!_disposed) fn();
    });
  }

  void _pick(String pid) {
    final run = _runs[pid]!;
    final next = _next(pid);
    run.liveRefs = {};
    if (next == null) {
      run.current = null;
      run.clock = ClockState.initial;
      if (_runs.values.every((r) => r.current == null)) _status = 'Finished';
      _emit();
      return;
    }
    run.current = next.ref;
    run.clock = ClockState.started;
    run.clockStartedAt = DateTime.now().subtract(const Duration(seconds: 25));
    _emit();
    _schedule(pid, () => _light(pid, next, 0), _scaled(1600));
  }

  void _light(String pid, QueueEntry e, int i) {
    final run = _runs[pid]!;
    run.clock = ClockState.stopped;
    final real = _real(e.lifter.id, e.lift, e.round)!;
    final pos = RefPosition.values[i];
    final d = real.decisions[pos] ??
        RefDecision(good: real.isGood); // older docs may miss a ref
    run.liveRefs = {...run.liveRefs, pos: d};
    _emit();
    if (i < 2) {
      _schedule(pid, () => _light(pid, e, i + 1), _scaled(300));
    } else {
      _schedule(pid, () {
        _reveal(e);
        _emit();
        // The Live card holds the result for 3 s; the next lifter comes
        // up as that ends.
        _schedule(pid, () => _pick(pid), _scaled(2800));
      }, _scaled(700));
    }
  }

  @override
  void dispose() {
    _disposed = true;
    for (final r in _runs.values) {
      r.timer?.cancel();
    }
    _states.close();
  }
}

class _PlatformRun {
  _PlatformRun(this.barAndCollars, this.clockLength);
  final double barAndCollars;
  final Duration clockLength;
  AttemptRef? current;
  ClockState clock = ClockState.initial;
  DateTime? clockStartedAt;
  Map<RefPosition, RefDecision> liveRefs = {};
  Timer? timer;
}
