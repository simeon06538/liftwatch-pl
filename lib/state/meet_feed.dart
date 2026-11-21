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

/// Live feeds that check themselves against a full download of the meet.
abstract class FeedCheck {
  /// When the last change arrived, and when the last full check ran.
  DateTime? get lastChange;
  DateTime? get lastCheck;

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
/// Every [checkEvery] the whole meet is downloaded again and compared with
/// what the feed delivered, by CouchDB revision: anything newer (a change
/// the long poll missed or delivered late) is applied and counted, so a
/// dropped update can never leave a wrong result on screen for long.
class LiftingCastFeed implements MeetFeed, FeedCheck {
  LiftingCastFeed(this.meetId, {LiftingCastClient? client, this.checkEvery = const Duration(seconds: 60)})
      : _client = client ?? LiftingCastClient();

  final String meetId;
  final LiftingCastClient _client;
  final Duration checkEvery;
  Timer? _checkTimer;
  bool _checking = false;

  @override
  DateTime? lastChange;
  @override
  DateTime? lastCheck;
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
    lastCheck = DateTime.now();
    _publish();
    unawaited(_follow(seq));
    _checkTimer = Timer.periodic(checkEvery, (_) => checkNow());
  }

  @override
  Future<void> checkNow() async {
    if (_checking || _disposed) return;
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
      lastCheck = DateTime.now();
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
      try {
        final (changes, next) = await _client.pollChanges(meetId, seq);
        seq = next;
        backoff = 2;
        if (_status != 'Live') {
          _status = 'Live';
          _publish();
        }
        if (changes.isEmpty) continue;
        lastChange = DateTime.now();
        for (final doc in changes) {
          final id = doc['_id'] as String;
          // A full check may already have applied a newer revision.
          if (doc['_deleted'] != true && _revNumber(doc['_rev']) < _revNumber(_docs[id]?['_rev'])) continue;
          if (doc['_deleted'] == true) {
            _docs.remove(id);
          } else {
            _trackClock(id, doc);
            _docs[id] = doc;
          }
        }
        _publish();
      } catch (_) {
        if (_disposed) return;
        _status = 'Reconnecting…';
        _publish();
        await Future<void>.delayed(Duration(seconds: backoff));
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
    _states.close();
    _client.close();
  }
}
