import 'dart:async';

import '../data/demo_meet.dart';
import '../data/liftingcast_client.dart';
import '../data/liftingcast_mapper.dart';
import '../models/meet_models.dart';

/// A stream of meet snapshots from one source.
abstract class MeetFeed {
  Stream<MeetState> get states;
  MeetState? get current;

  /// Short connection status for the header ("Live", "Reconnecting…").
  String get status;
  bool get isLive;

  /// Lifter ids to watch when the user has no saved watchlist (first = my lifter).
  List<String> get suggestedWatch => const [];

  /// QT meet that fits this meet, used until the user picks one.
  String? get suggestedQtMeet => null;

  Future<void> start();
  void dispose();
}

/// Feeds whose pace can be changed (simulation and replays).
abstract class SpeedControl {
  double get speed;
  set speed(double v);
}

/// Live feeds that can stop while the phone is offline and catch up the
/// moment it is back.
abstract class Resumable {
  /// Stop asking the source (no network: every request would fail).
  void pause();

  /// The network is back: fetch everything missed now, from where the
  /// feed left off, instead of waiting out a back-off.
  Future<void> resume();
}

/// Live feeds that check themselves against the source.
abstract class FeedCheck {
  /// When the last change arrived.
  DateTime? get lastChange;

  /// When the source last confirmed nothing newer exists (every second).
  DateTime? get lastCheck;

  /// How often [lastCheck] runs.
  Duration get quickEvery;

  /// When the whole meet was last downloaded and compared.
  DateTime? get lastFullCheck;

  /// Documents the full check found newer than the live feed had (missed
  /// or late updates it then applied), in total and in the last check.
  int get corrections;
  int get lastCorrections;
  String? get checkError;

  /// Runs a full check now.
  Future<void> checkNow();
}

class DemoFeed implements MeetFeed, SpeedControl {
  DemoFeed({double speed = 1.0}) : sim = DemoMeetSimulator(speed: speed);

  final DemoMeetSimulator sim;

  @override
  Stream<MeetState> get states => sim.states;
  @override
  MeetState? get current => sim.state;
  @override
  String get status => 'Simulated';
  @override
  bool get isLive => true;
  @override
  List<String> get suggestedWatch =>
      [DemoMeetSimulator.myLifterId, ...DemoMeetSimulator.rivalIds];
  @override
  String? get suggestedQtMeet => null;
  @override
  double get speed => sim.speed;
  @override
  set speed(double v) => sim.speed = v;

  @override
  Future<void> start() async => sim.start();

  @override
  void dispose() => sim.dispose();
}

/// Follows a LiftingCast meet: full load, then the CouchDB `_changes`
/// long-poll feed, reconnecting with backoff.
///
/// Every [quickEvery] (one second) LiftingCast is also asked for anything
/// changed since the last update seen, so a long poll that has silently
/// stalled (common on mobile networks) costs at most a second; with
/// nothing new, the answer is a few bytes.
///
/// Every [checkEvery] the whole meet is downloaded again and compared with
/// what the feed delivered, by CouchDB revision: anything newer (a change
/// both missed) is applied and counted. Older revisions never overwrite
/// newer ones, whichever path delivers them.
class LiftingCastFeed implements MeetFeed, FeedCheck, Resumable {
  LiftingCastFeed(
    this.meetId, {
    LiftingCastClient? client,
    this.checkEvery = const Duration(seconds: 60),
    this.quickEvery = const Duration(seconds: 1),
  }) : _client = client ?? LiftingCastClient();

  final String meetId;
  final LiftingCastClient _client;
  final Duration checkEvery;
  @override
  final Duration quickEvery;
  Timer? _checkTimer;
  Timer? _quickTimer;
  bool _checking = false;
  bool _paused = false;
  Completer<void>? _wake;

  /// Waits [d], or less if [resume] is called.
  Future<void> _sleep(Duration d) {
    final c = _wake = Completer<void>();
    final t = Timer(d, () {
      if (!c.isCompleted) c.complete();
    });
    return c.future.whenComplete(t.cancel);
  }

  @override
  void pause() {
    _paused = true;
    _status = 'Offline';
    _publish();
  }

  @override
  Future<void> resume() async {
    if (_disposed) return;
    _paused = false;
    final w = _wake;
    if (w != null && !w.isCompleted) w.complete();
    // Everything since the last update seen, then a full check to be sure.
    await quickCheck();
    await checkNow();
  }
  bool _quickRunning = false;
  String? _quickSeq;

  @override
  DateTime? lastChange;
  @override
  DateTime? lastCheck;
  @override
  DateTime? lastFullCheck;
  @override
  int corrections = 0;
  @override
  int lastCorrections = 0;
  @override
  String? checkError;
  final _states = StreamController<MeetState>.broadcast();
  final _docs = <String, Map<String, dynamic>>{};
  final _clockStarts = <String, DateTime>{};
  MeetState? _current;
  String _status = 'Connecting…';
  bool _disposed = false;

  @override
  Stream<MeetState> get states => _states.stream;
  @override
  MeetState? get current => _current;
  @override
  String get status => _status;
  @override
  bool get isLive => _status == 'Live';
  @override
  List<String> get suggestedWatch => const [];
  @override
  String? get suggestedQtMeet => null;

  @override
  Future<void> start() async {
    final (docs, seq) = await _client.loadMeet(meetId);
    _docs.addAll(docs);
    _status = 'Live';
    lastCheck = lastFullCheck = DateTime.now();
    _quickSeq = seq;
    _publish();
    unawaited(_follow(seq));
    _checkTimer = Timer.periodic(checkEvery, (_) => checkNow());
    _quickTimer = Timer.periodic(quickEvery, (_) => quickCheck());
  }

  /// Asks LiftingCast for anything changed since the last update seen.
  Future<void> quickCheck() async {
    if (_quickRunning || _disposed || _paused || _quickSeq == null) return;
    _quickRunning = true;
    try {
      final (changes, next) = await _client.changesSince(meetId, _quickSeq!);
      if (_disposed) return;
      _quickSeq = next;
      lastCheck = DateTime.now();
      checkError = null;
      final applied = changes.isNotEmpty && _apply(changes);
      if (applied) lastChange = lastCheck;
      // Answering every second means the meet is live, even while the
      // long poll reconnects.
      final wasDown = _status != 'Live';
      _status = 'Live';
      if (applied || wasDown) _publish();
    } catch (e) {
      checkError = '$e';
    } finally {
      _quickRunning = false;
    }
  }

  /// Applies changed documents, newest revision wins. True when any applied.
  bool _apply(List<Map<String, dynamic>> changes) {
    var any = false;
    for (final doc in changes) {
      // A document without a text id cannot be stored; skip it, keep the rest.
      final id = doc['_id'];
      if (id is! String) continue;
      if (doc['_deleted'] == true) {
        any = _docs.remove(id) != null || any;
        continue;
      }
      final mine = _docs[id];
      if (mine != null && _revNumber(doc['_rev']) <= _revNumber(mine['_rev'])) continue;
      _trackClock(id, doc);
      _docs[id] = doc;
      any = true;
    }
    return any;
  }

  @override
  Future<void> checkNow() async {
    if (_checking || _disposed || _paused) return;
    _checking = true;
    try {
      final (docs, _) = await _client.loadMeet(meetId);
      if (_disposed) return;
      var fixed = 0;
      for (final e in docs.entries) {
        final mine = _docs[e.key];
        if (mine == null || _revNumber(e.value['_rev']) > _revNumber(mine['_rev'])) {
          _trackClock(e.key, e.value);
          _docs[e.key] = e.value;
          fixed++;
        }
      }
      lastCorrections = fixed;
      corrections += fixed;
      lastCheck = lastFullCheck = DateTime.now();
      checkError = null;
      if (fixed > 0) _publish();
    } catch (e) {
      checkError = '$e';
    } finally {
      _checking = false;
    }
  }

  /// "12-abc…" → 12.
  static int _revNumber(Object? rev) => int.tryParse('$rev'.split('-').first) ?? 0;

  Future<void> _follow(String since) async {
    var seq = since;
    var backoff = 2;
    while (!_disposed) {
      if (_paused) {
        await _sleep(const Duration(seconds: 30));
        continue;
      }
      try {
        final (changes, next) = await _client.pollChanges(meetId, seq);
        seq = next;
        backoff = 2;
        if (_status != 'Live') {
          _status = 'Live';
          _publish();
        }
        if (changes.isEmpty) continue;
        // The 1-second check may already have applied these.
        if (_apply(changes)) {
          lastChange = DateTime.now();
          _publish();
        }
      } catch (_) {
        if (_disposed) return;
        // A request already out when the network went stays "Offline".
        _status = _paused ? 'Offline' : 'Reconnecting…';
        _publish();
        await _sleep(Duration(seconds: backoff));
        backoff = (backoff * 2).clamp(2, 30);
      }
    }
  }

  /// LiftingCast stores only the clock state, so remember when it started.
  void _trackClock(String id, Map<String, dynamic> doc) {
    if (!id.startsWith('p')) return;
    final before = _docs[id]?['clockState'];
    final after = doc['clockState'];
    if (after == 'started' && before != 'started') {
      _clockStarts[id] = DateTime.now();
    } else if (after != 'started') {
      _clockStarts.remove(id);
    }
  }

  void _publish() {
    if (_disposed) return;
    _current =
        LiftingCastMapper.map(meetId, _docs, clockStarts: _clockStarts);
    _states.add(_current!);
  }

  @override
  void dispose() {
    _disposed = true;
    _checkTimer?.cancel();
    _quickTimer?.cancel();
    _states.close();
    _client.close();
  }
}
