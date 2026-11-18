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
class LiftingCastFeed implements MeetFeed {
  LiftingCastFeed(this.meetId, {LiftingCastClient? client})
      : _client = client ?? LiftingCastClient();

  final String meetId;
  final LiftingCastClient _client;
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
    _publish();
    unawaited(_follow(seq));
  }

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
        for (final doc in changes) {
          final id = doc['_id'] as String;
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
    _states.close();
    _client.close();
  }
}
