import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:shared_preferences/shared_preferences.dart';

import '../data/demo_meet.dart';
import '../data/qualifying_totals.dart';
import '../engine/lifting_order.dart';
import '../engine/scoring.dart';
import '../models/meet_models.dart';
import 'meet_feed.dart';
import 'replay_feed.dart';

/// Something worth a toast: an attempt result or a watched lifter moving up.
sealed class MeetEvent {
  const MeetEvent(this.lifter);
  final Lifter lifter;
}

class AttemptResultEvent extends MeetEvent {
  const AttemptResultEvent(super.lifter, this.attempt, {required this.watched});
  final Attempt attempt;
  final bool watched;
}

class LiftersOutEvent extends MeetEvent {
  const LiftersOutEvent(super.lifter, this.out);
  final int out;
}

class QtHitEvent extends MeetEvent {
  const QtHitEvent(super.lifter, this.meet);
  final String meet;
}

class QtTarget {
  const QtTarget(this.meet, this.category);
  final String meet;

  /// Empty = derive from each lifter's division.
  final String category;
}

class MeetController extends ChangeNotifier {
  MeetController([this._prefs]);

  SharedPreferences? _prefs;
  MeetFeed? _feed;
  StreamSubscription<MeetState>? _sub;
  final _events = StreamController<MeetEvent>.broadcast();

  MeetState? meet;
  String? platformId;
  final Map<String, LiftingOrder> _orders = {};
  Set<String> watched = {};
  String? primaryId;
  bool loading = false;
  String? error;

  QualifyingTotals? qts;
  QtTarget qtTarget = const QtTarget('2027 USA Powerlifting Nationals', '');
  bool qtRefreshing = false;

  /// Lock-screen tracking (Android ongoing notification / iOS Live Activity).
  bool lockScreenEnabled = true;

  Stream<MeetEvent> get events => _events.stream;
  String get status => _feed?.status ?? '';
  bool get isDemo => meet?.source == MeetSource.demo;
  bool get isReplay => meet?.source == MeetSource.replay;
  ReplayFeed? get replayFeed => _feed is ReplayFeed ? _feed as ReplayFeed : null;

  /// Pace of the simulation or replay; null for live meets.
  double? get speed => _feed is SpeedControl ? (_feed as SpeedControl).speed : null;

  /// QT meet explicitly chosen by the user (null = use the meet's suggestion).
  bool _qtChosen = false;

  Future<void> init() async {
    _prefs ??= await SharedPreferences.getInstance();
    final p = _prefs!;
    qtTarget = QtTarget(
      p.getString('qt.meet') ?? qtTarget.meet,
      p.getString('qt.category') ?? '',
    );
    _qtChosen = p.getString('qt.meet') != null;
    lockScreenEnabled = p.getBool('lockscreen.enabled') ?? true;
    try {
      final csv = await rootBundle.loadString('assets/usapl_qt_snapshot.csv');
      qts = QualifyingTotals.fromSnapshot(csv);
    } catch (_) {
      qts = QualifyingTotals(QualifyingTotals.powerliftingAmerica);
    }
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Opening meets

  Future<void> openDemo({double speed = 1.0}) =>
      _open(DemoFeed(speed: speed), DemoMeetSimulator.meetId);

  Future<void> openLiftingCast(String meetId) =>
      _open(LiftingCastFeed(meetId), meetId);

  /// Replays a finished LiftingCast meet from its real attempts.
  Future<void> openReplay(String meetId, {Lift? startAt, double speed = 1.0}) {
    final feed = ReplayFeed(meetId, startAt: startAt, speed: speed);
    return _open(feed, feed.stateId);
  }

  Future<void> _open(MeetFeed feed, String id) async {
    await _sub?.cancel();
    _feed?.dispose();
    _feed = feed;
    meet = null;
    platformId = null;
    _orders.clear();
    error = null;
    loading = true;
    notifyListeners();

    _loadWatch(id);
    _sub = feed.states.listen(_onState);
    try {
      await feed.start();
      if (watched.isEmpty && feed.suggestedWatch.isNotEmpty) {
        watched = feed.suggestedWatch.toSet();
        primaryId = feed.suggestedWatch.first;
      }
      if (!_qtChosen && feed.suggestedQtMeet != null) {
        qtTarget = QtTarget(feed.suggestedQtMeet!, '');
      }
      final first = feed.current;
      if (first != null && meet == null) _onState(first);
      await _prefs?.setString('lastMeet', id);
    } catch (e) {
      error = '$e';
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  void closeMeet() {
    _sub?.cancel();
    _feed?.dispose();
    _feed = null;
    meet = null;
    _orders.clear();
    notifyListeners();
  }

  void _onState(MeetState next) {
    final prev = meet;
    meet = next;
    _orders.clear();
    platformId ??= _defaultPlatform(next);
    if (next.platform(platformId) == null) platformId = _defaultPlatform(next);
    if (prev != null) _diff(prev, next);
    notifyListeners();
  }

  String? _defaultPlatform(MeetState m) {
    for (final p in m.platforms) {
      if (p.current != null) return p.id;
    }
    return m.platforms.isEmpty ? null : m.platforms.first.id;
  }

  void selectPlatform(String id) {
    platformId = id;
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Derived data

  LiftingOrder orderFor(String? platform) {
    final m = meet;
    if (m == null || platform == null) return LiftingOrder.empty;
    return _orders.putIfAbsent(platform, () => LiftingOrder.build(m, platform));
  }

  LiftingOrder get order => orderFor(platformId);
  PlatformState? get platform => meet?.platform(platformId);

  int? liftersOut(Lifter l) => orderFor(l.platformId).liftersOut(l.id);
  QueueEntry? nextFor(Lifter l) => orderFor(l.platformId).nextFor(l.id);

  Lifter? get primary => meet?.lifter(primaryId);

  List<Lifter> get watchedLifters => [
        for (final id in watched)
          if (meet?.lifter(id) != null) meet!.lifter(id)!,
      ]..sort((a, b) {
          if (a.id == primaryId) return -1;
          if (b.id == primaryId) return 1;
          return (liftersOut(a) ?? 9999).compareTo(liftersOut(b) ?? 9999);
        });

  List<RivalNeed> get rivalNeeds {
    final me = primary;
    final m = meet;
    if (me == null || m == null) return const [];
    return [
      for (final l in watchedLifters)
        if (l.id != me.id) Scoring.neededToBeat(m, me, l),
    ];
  }

  /// Category of a lifter for the current QT target.
  String qtCategoryFor(Lifter l) {
    if (qtTarget.category.isNotEmpty) return qtTarget.category;
    final d = l.division.toLowerCase();
    if (qtTarget.meet.contains('Collegiate')) return 'Team roster';
    if (qtTarget.meet.contains('High School')) return 'Varsity';
    if (d.contains('junior') && !d.contains('sub')) return 'Junior';
    if (d.contains('teen') || d.contains('sub')) return 'Teen';
    if (d.contains('master')) return 'Master';
    return 'Open';
  }

  /// Qualifying total for a lifter in the meet's units, or null.
  double? qtFor(Lifter l) {
    final table = qts;
    final m = meet;
    if (table == null || m == null) return null;
    final std = table.match(
      meet: qtTarget.meet,
      sex: l.gender,
      equipment: l.equipment,
      category: qtCategoryFor(l),
    );
    final kg = std?.totalFor(l.weightClass) ??
        (std?.note != null
            ? double.tryParse(
                RegExp(r'(\d+(?:\.\d+)?)\s*kg').firstMatch(std!.note!)?.group(1) ??
                    '')
            : null);
    if (kg == null) return null;
    return m.isKg ? kg : kg * 2.20462;
  }

  TargetNeed? qtNeed(Lifter l) {
    final qt = qtFor(l);
    final m = meet;
    if (qt == null || m == null) return null;
    return Scoring.need(m, l, qt);
  }

  // ---------------------------------------------------------------------------
  // Watchlist

  void toggleWatch(String id) {
    if (!watched.remove(id)) watched.add(id);
    if (primaryId == id && !watched.contains(id)) {
      primaryId = watched.isEmpty ? null : watched.first;
    }
    primaryId ??= watched.isEmpty ? null : watched.first;
    _saveWatch();
    notifyListeners();
  }

  void setPrimary(String id) {
    watched.add(id);
    primaryId = id;
    _saveWatch();
    notifyListeners();
  }

  void _loadWatch(String meetId) {
    final p = _prefs;
    final saved = p?.getStringList('watch.$meetId');
    if (saved != null) {
      watched = saved.toSet();
      primaryId = p?.getString('primary.$meetId');
    } else {
      watched = {};
      primaryId = null;
    }
    _watchMeetId = meetId;
  }

  String? _watchMeetId;

  void _saveWatch() {
    final id = _watchMeetId;
    if (id == null) return;
    _prefs?.setStringList('watch.$id', watched.toList());
    if (primaryId != null) _prefs?.setString('primary.$id', primaryId!);
  }

  // ---------------------------------------------------------------------------
  // Qualifying totals

  Future<void> setQtTarget(QtTarget t) async {
    qtTarget = t;
    _qtChosen = true;
    await _prefs?.setString('qt.meet', t.meet);
    await _prefs?.setString('qt.category', t.category);
    notifyListeners();
  }

  Future<void> refreshQts() async {
    qtRefreshing = true;
    notifyListeners();
    try {
      qts = await QualifyingTotals.fetchLive();
    } finally {
      qtRefreshing = false;
      notifyListeners();
    }
  }

  Future<void> setLockScreen(bool on) async {
    lockScreenEnabled = on;
    await _prefs?.setBool('lockscreen.enabled', on);
    notifyListeners();
  }

  void setSpeed(double speed) {
    final f = _feed;
    if (f is! SpeedControl) return;
    (f as SpeedControl).speed = speed;
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Events

  void _diff(MeetState prev, MeetState next) {
    for (final l in next.lifters.values) {
      final old = prev.lifter(l.id);
      if (old == null) continue;
      for (final lift in Lift.values) {
        for (final a in l.attemptsFor(lift)) {
          final before = old.attempt(lift, a.number);
          if (a.done && (before == null || !before.done)) {
            _events.add(
                AttemptResultEvent(l, a, watched: watched.contains(l.id)));
            final qt = qtFor(l);
            if (watched.contains(l.id) &&
                qt != null &&
                Scoring.hasFullTotal(l) &&
                Scoring.total(l) >= qt &&
                !(Scoring.hasFullTotal(old) && Scoring.total(old) >= qt)) {
              _events.add(QtHitEvent(l, qtTarget.meet));
            }
          }
        }
      }
    }
    final oldOrders = <String, LiftingOrder>{};
    for (final id in watched) {
      final l = next.lifter(id);
      final o = prev.lifter(id);
      if (l == null || o == null) continue;
      final before = oldOrders
          .putIfAbsent(o.platformId, () => LiftingOrder.build(prev, o.platformId))
          .liftersOut(id);
      final now = liftersOut(l);
      if (now != null && now != before && (now == 1 || now == 2)) {
        _events.add(LiftersOutEvent(l, now));
      }
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    _feed?.dispose();
    _events.close();
    super.dispose();
  }
}
