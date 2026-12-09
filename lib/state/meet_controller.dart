import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:shared_preferences/shared_preferences.dart';

import '../data/demo_meet.dart';
import '../data/liftingcast_client.dart';
import '../data/roster_import.dart';
import '../data/roster_scout.dart';
import '../data/meet_directory.dart';
import '../data/meet_parts.dart';
import '../data/opl_cross_check.dart';
import '../data/opl_meets.dart';
import '../data/qualifying_totals.dart';
import '../engine/lifting_order.dart';
import '../engine/scoring.dart';
import '../engine/scoring_checks.dart';
import '../models/meet_models.dart';
import 'account.dart';
import 'app_settings.dart';
import 'meet_feed.dart';
import 'network_status.dart';
import 'replay_feed.dart';

import '../l10n/l10n.dart';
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

/// A decided attempt kept on the platform card for a moment after the
/// scoring table has moved on, so its lights and cards can be read.
class HeldResult {
  const HeldResult({required this.ref, required this.since, required this.until, required this.lights});

  final AttemptRef ref;
  final DateTime since;
  final DateTime until;

  /// The referees' lights (and cards) for that attempt.
  final Map<RefPosition, RefDecision> lights;

  /// 1 → 0 over the hold.
  double remaining(DateTime now) {
    final total = until.difference(since).inMilliseconds;
    if (total <= 0) return 0;
    return (until.difference(now).inMilliseconds / total).clamp(0.0, 1.0);
  }
}

/// A lifter whose next attempt is in a session (or day) after the one
/// their platform is running: "lifters out" would only count attempts
/// across a break, so the session and its start are shown instead.
class LaterSession {
  const LaterSession({required this.label, this.start, this.dayDate, this.after = ''});

  /// "Session 4", "Day 2 · Session 1", "Primetime".
  final String label;

  /// Lifting begins, when the schedule says.
  final DateTime? start;

  /// The lifter's day, when it is a later day.
  final DateTime? dayDate;

  /// "Session 3": what has to finish first.
  final String after;

  /// "Starts Sun 2:00 PM", "Sun", "After session 3".
  String get detail {
    final s = start;
    if (s != null) return tr('Starts {0}', [fmtWeekdayTime(s)]);
    if (dayDate != null) return fmtDate(dayDate!, 'MEd');
    return after.isEmpty ? tr('Later session') : tr('After {0}', [after.toLowerCase()]);
  }
}

/// The phone went offline, or came back and caught up.
class ConnectionNotice {
  const ConnectionNotice({required this.online, this.caughtUp = 0});

  final bool online;

  /// Results that came in while offline, applied on the way back.
  final int caughtUp;
}

/// A readable message for a failed load: offline, unreachable, or the
/// source's own words.
String friendlyError(Object e) {
  final s = '$e';
  if (RegExp(r'SocketException|ClientException|Failed host lookup|Connection (refused|reset|closed)|XMLHttpRequest|TimeoutException',
          caseSensitive: false)
      .hasMatch(s)) {
    return tr('Couldn\'t reach the server. Check your connection and try again.');
  }
  return s.replaceFirst(RegExp(r'^(Exception|Bad state|StateError): '), '');
}

class QtTarget {
  const QtTarget(this.meet, this.category);
  final String meet;

  /// Empty = derive from each lifter's division.
  final String category;
}

class MeetController extends ChangeNotifier {
  MeetController([this._prefs, RosterScout? scout]) : scout = scout ?? RosterScout() {
    this.scout.addListener(_redecorate);
  }

  SharedPreferences? _prefs;

  /// Appearance, language and haptics.
  AppSettings settings = AppSettings();

  /// The Apple or Google account signed in on this device.
  AccountController account = AccountController();

  /// OpenPowerlifting lookups for the lifters of meets that have not
  /// started (and rosters the user imports).
  final RosterScout scout;

  /// Rosters with at most this many lifters are scouted as soon as they open;
  /// bigger ones scout watched lifters, or everyone on request.
  static const autoScoutLimit = 40;

  /// The meet as its feed sent it, before scouting and imports are added.
  MeetState? _raw;
  ScoringFormula? _scoringOverride;
  final _imports = <String, List<RosterEntry>>{};
  MeetFeed? _feed;
  StreamSubscription<MeetState>? _sub;
  final _events = StreamController<MeetEvent>.broadcast();

  /// What the open meet shows: its current [part] (one day, raw or
  /// equipped). Standings, Best Lifter, teams and QTs come from here.
  MeetState? meet;

  /// The part's day with every lifter on its platforms, raw and equipped:
  /// the lifting order and the platform cards come from here, so lifters
  /// out counts everyone who lifts before you.
  MeetState? get platformMeet => _platformMeet ?? meet;
  MeetState? _platformMeet;

  /// The separate meets in what is open (days, raw / equipped).
  List<MeetPart> parts = const [];

  /// The one being shown.
  MeetPart part = MeetPart.all;

  /// Where the open meet's parts are remembered for the meet list.
  String? _partsKey;

  /// Shared with the meet list.
  MeetPartsMemory partsMemory = MeetPartsMemory.instance;

  /// [l] is in the part being shown (not just on the same platform).
  bool inPart(Lifter l) => meet?.lifters.containsKey(l.id) ?? false;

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

  /// The lock-screen features exist in this build. On iPhone they need the
  /// LiftWatch widget extension (docs/ios-widget-setup.md); without it the
  /// switch and preview are hidden rather than offered and doing nothing.
  bool lockScreenAvailable = true;

  void setLockScreenAvailable(bool v) {
    if (lockScreenAvailable == v) return;
    lockScreenAvailable = v;
    notifyListeners();
  }

  Stream<MeetEvent> get events => _events.stream;

  // ---------------------------------------------------------------------------
  // Network

  NetworkStatus? network;
  StreamSubscription<bool>? _netSub;
  final _notices = StreamController<ConnectionNotice>.broadcast();

  /// Offline / back-online notices for the toasts.
  Stream<ConnectionNotice> get notices => _notices.stream;

  bool get offline => network != null && !network!.online;

  bool _catchingUp = false;
  int _caughtUp = 0;

  /// Follows the phone's network: pauses the live feed when it goes (and
  /// says so), resumes it from where it left off when it comes back.
  void attachNetwork(NetworkStatus n) {
    network = n;
    _netSub?.cancel();
    _netSub = n.transitions.listen((on) async {
      final f = _feed;
      if (!on) {
        if (f is Resumable) (f as Resumable).pause();
        _notices.add(const ConnectionNotice(online: false));
        notifyListeners();
        return;
      }
      _catchingUp = true;
      _caughtUp = 0;
      notifyListeners();
      try {
        if (f is Resumable) await (f as Resumable).resume();
        // Let the caught-up snapshot reach the screens before the summary.
        await Future<void>.delayed(const Duration(milliseconds: 300));
      } finally {
        _catchingUp = false;
        _notices.add(ConnectionNotice(online: true, caughtUp: _caughtUp));
        notifyListeners();
      }
    });
  }

  /// Opening this needs the internet (everything but the demo).
  static bool _needsNetwork(MeetFeed feed) => feed is! DemoFeed;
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
    scout.prefs ??= p;
    await settings.load();
    account.prefs ??= p;
    await account.load();
    partsMemory.prefs ??= p;
    await partsMemory.load();
    _accountKey = account.storagePrefix;
    account
      ..removeListener(_onAccount)
      ..addListener(_onAccount);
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

  /// [opl]: the meet on OpenPowerlifting, when known (for the results check).
  /// [part]: the day and/or raw or equipped lifters to show.
  Future<void> openLiftingCast(String meetId, {OplMeetRef? opl, MeetPart? part}) =>
      _open(LiftingCastFeed(meetId), meetId, opl: opl, part: part, partsKey: meetId);

  /// Replays a finished LiftingCast meet from its real attempts.
  Future<void> openReplay(String meetId, {Lift? startAt, double speed = 1.0, OplMeetRef? opl, MeetPart? part}) {
    final feed = ReplayFeed(meetId, startAt: startAt, speed: speed);
    return _open(feed, feed.stateId, opl: opl, part: part, partsKey: meetId);
  }

  /// Replays a past meet from its OpenPowerlifting attempts.
  Future<void> openOplReplay(OplMeetRef ref, {Lift? startAt, double speed = 1.0, MeetPart? part}) {
    final feed = ReplayFeed(
      'opl-${ref.key}',
      startAt: startAt,
      speed: speed,
      loader: () async {
        final client = OplMeetsClient();
        try {
          final page = await client.loadMeet(await client.resolvePath(ref));
          return page.toMeetState();
        } finally {
          client.close();
        }
      },
    );
    return _open(feed, feed.stateId, part: part, partsKey: 'opl:${ref.key}');
  }

  /// Opens any feed (tests use scripted ones).
  @visibleForTesting
  Future<void> openFeed(MeetFeed feed, String id, {MeetPart? part}) => _open(feed, id, part: part, partsKey: id);

  /// Opens a roster the user imported for a meet not on LiftingCast.
  Future<void> openRoster(RosterDraft draft) async {
    await saveRoster(draft);
    return _open(RosterFeed(draft), draft.id);
  }

  Future<void> _open(MeetFeed feed, String id, {OplMeetRef? opl, MeetPart? part, String? partsKey}) async {
    if (offline && _needsNetwork(feed)) {
      feed.dispose();
      error = tr('You\'re offline. Turn off airplane mode or reconnect, then open the meet again.');
      notifyListeners();
      return;
    }
    await _sub?.cancel();
    _feed?.dispose();
    _feed = feed;
    meet = null;
    _platformMeet = null;
    _raw = null;
    _scoringOverride = null;
    _oplRef = opl;
    parts = const [];
    _partsKey = partsKey;
    this.part = part ?? MeetPart.parse(_prefs?.getString('part.$id')) ?? MeetPart.all;
    lastCrossCheck = null;
    _held.clear();
    _onPlatform.clear();
    _lightsSeen.clear();
    _issuesKey = null;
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
      error = offline ? tr('You\'re offline. Turn off airplane mode or reconnect, then open the meet again.') : friendlyError(e);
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
    _platformMeet = null;
    _raw = null;
    parts = const [];
    part = MeetPart.all;
    _orders.clear();
    notifyListeners();
  }

  /// Shows another of the open meet's separate meets (a day, raw or
  /// equipped).
  void selectPart(MeetPart p) {
    final raw = _raw;
    if (p == part || raw == null || !parts.contains(p)) return;
    Haptic.select();
    part = p;
    final id = _watchMeetId;
    if (id != null) _prefs?.setString('part.$id', p.key);
    platformId = null;
    _held.clear();
    _onPlatform.clear();
    meet = null; // a different meet: no result events for the switch
    _onState(raw);
  }

  /// The part to show when none was picked (or it no longer exists):
  /// today's day, else the first day with lifting left; then whichever of
  /// raw and equipped is on a platform now, else raw.
  MeetPart _defaultPart(MeetState all, List<MeetPart> ps) {
    if (ps.isEmpty) return MeetPart.all;
    if (ps.length == 1) return ps.first;
    final dayList = {for (final p in ps) p.day}.toList();
    var day = dayList.first;
    if (dayList.length > 1) {
      final now = DateTime.now();
      int? today;
      for (final d in all.days) {
        final t = d.date;
        if (t != null && t.year == now.year && t.month == now.month && t.day == now.day) today = d.number;
      }
      bool left(Lifter l) => Lift.values.any((x) => l.attemptsFor(x).length < 3 || l.attemptsFor(x).any((a) => !a.done));
      day = today ?? dayList.firstWhere((d) => all.lifters.values.any((l) => l.day == d && left(l)), orElse: () => dayList.first);
    }
    final onDay = [for (final p in ps) if (p.day == day) p];
    if (onDay.length == 1) return onDay.first;
    for (final p in all.platforms) {
      final l = all.lifter(p.current?.lifterId);
      if (l == null || (day != null && l.day != day)) continue;
      for (final x in onDay) {
        if (x.equipment == l.kind) return x;
      }
    }
    return onDay.first;
  }

  void _onState(MeetState raw) {
    _raw = raw;
    final prev = meet;
    final (onDay, next) = _apply(raw);
    _updateHolds(onDay);
    _autoScout(onDay);
    platformId ??= _defaultPlatform(next);
    if (next.platform(platformId) == null) platformId = _defaultPlatform(next);
    if (prev != null) _diff(prev, next);
    notifyListeners();
  }

  /// The platform lifting now; else the first with lifting left (a
  /// finished day's platforms keep their last attempt as "current").
  String? _defaultPlatform(MeetState m) {
    for (final p in m.platforms) {
      if (p.current != null && orderFor(p.id).current != null) return p.id;
    }
    for (final p in m.platforms) {
      if (orderFor(p.id).current != null) return p.id;
    }
    // Nothing to lift anywhere: today's platforms of a multi-day meet.
    final now = DateTime.now();
    for (final d in m.days) {
      final date = d.date;
      if (date != null && date.year == now.year && date.month == now.month && date.day == now.day) {
        for (final p in m.platforms) {
          if (p.day == d.number) return p.id;
        }
      }
    }
    return m.platforms.isEmpty ? null : m.platforms.first.id;
  }

  // ---------------------------------------------------------------------------
  // Holding a result on the platform card

  /// How long a decided attempt stays on the platform card (lights
  /// flashing) after the scoring table has moved to the next lifter.
  static Duration resultHold = const Duration(seconds: 3);

  final _held = <String, HeldResult>{};
  final _onPlatform = <String, AttemptRef?>{};
  final _lightsSeen = <AttemptRef, Map<RefPosition, RefDecision>>{};
  final _refsAtHold = <String, Map<RefPosition, RefDecision>>{};
  Timer? _holdTimer;

  /// The decided attempt still shown on [platform], or null.
  HeldResult? heldResult(String? platform) {
    final h = _held[platform];
    if (h == null || !DateTime.now().isBefore(h.until)) return null;
    return h;
  }

  /// When the attempt at the top of a platform's order changes and the one
  /// that left was decided, hold it for [resultHold]. The hold ends early
  /// once the next attempt's first light comes in, so a hold never hides
  /// new lights.
  void _updateHolds(MeetState next) {
    final now = DateTime.now();
    for (final p in next.platforms) {
      final cur = orderFor(p.id).current?.ref;
      final decided = p.liveRefs.values.where((d) => d.decided).length;
      if (p.current != null && decided == 3) {
        _lightsSeen[p.current!] = p.liveRefs;
        if (_lightsSeen.length > 40) _lightsSeen.remove(_lightsSeen.keys.first);
      }
      final was = _onPlatform[p.id];
      _onPlatform[p.id] = cur;
      final h = _held[p.id];
      if (h != null && decided > 0 && !mapEquals(p.liveRefs, _refsAtHold[p.id])) {
        _held.remove(p.id); // the next attempt is being judged
      }
      if (was == null || was == cur) continue;
      final a = next.attemptFor(was);
      if (a == null || !a.done || !a.declared) continue;
      final saved = a.decisions.values.where((d) => d.decided).length == 3 ? a.decisions : null;
      _held[p.id] = HeldResult(ref: was, since: now, until: now.add(resultHold), lights: saved ?? _lightsSeen[was] ?? const {});
      _refsAtHold[p.id] = p.liveRefs;
    }
    final soonest = _held.values.map((h) => h.until).fold<DateTime?>(null, (m, u) => m == null || u.isBefore(m) ? u : m);
    _holdTimer?.cancel();
    if (soonest != null) {
      _holdTimer = Timer(soonest.difference(now) + const Duration(milliseconds: 20), () {
        _held.removeWhere((_, h) => !DateTime.now().isBefore(h.until));
        _updateHolds(platformMeet ?? next);
        notifyListeners();
      });
    }
  }

  // ---------------------------------------------------------------------------
  // Sessions and days

  /// The lifter at the top of a platform's order (the attempt being lifted
  /// or the next one, across a break between sessions).
  Lifter? runningLifter(String? platform) => orderFor(platform).current?.lifter;

  /// Non-null when [l]'s next attempt is in a later session or on a later
  /// day than what their platform is lifting now.
  LaterSession? laterSession(Lifter l) {
    final m = meet;
    if (m == null || nextFor(l) == null) return null;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final dayDate = m.day(l.day)?.date;
    final laterDay = dayDate != null && DateTime(dayDate.year, dayDate.month, dayDate.day).isAfter(today);
    final run = runningLifter(l.platformId);
    final laterSession = run != null &&
        run.id != l.id &&
        (l.day > run.day || (l.day == run.day && l.session > run.session));
    if (!laterDay && !laterSession) return null;
    return LaterSession(
      label: m.sessionLabel(l),
      start: m.sessionInfo(l.day, l.session)?.start,
      dayDate: laterDay ? dayDate : null,
      after: run == null ? '' : m.sessionLabel(run),
    );
  }

  /// "Session 3 · Flight A" (with the day for multi-day meets).
  String sessionAndFlight(Lifter l) =>
      '${platformMeet?.sessionLabel(l) ?? tr('Session {0}', [l.session])} · ${tr('Flight {0}', [l.flight])}';

  /// "Platform 1", from a platform's name ("1", "A" or "Platform 2").
  String platformLabel(String? id) {
    final name = platformMeet?.platform(id)?.name.trim() ?? '';
    if (name.isEmpty) return '';
    return RegExp(r'^[A-Za-z0-9]{1,3}$').hasMatch(name) ? tr('Platform {0}', [name]) : name;
  }

  /// Where and when [l] lifts: "Platform 1 · Session 2 · Flight B".
  String placeLabel(Lifter l) {
    final p = platformLabel(l.platformId);
    return [if (p.isNotEmpty) p, sessionAndFlight(l)].join(' · ');
  }

  /// The platform runs more than one session (or the meet more than one day).
  bool hasSessions(String? platform) {
    final m = meet;
    if (m == null) return false;
    if (m.multiDay) return true;
    return {for (final l in m.lifters.values) if (platform == null || l.platformId == platform) l.session}.length > 1;
  }

  // ---------------------------------------------------------------------------
  // Verification

  OplMeetRef? _oplRef;

  /// The latest comparison with OpenPowerlifting, if one was run.
  CrossCheckResult? lastCrossCheck;

  /// The live feed's own full checks (LiftingCast), or null.
  FeedCheck? get feedCheck => _feed is FeedCheck ? _feed as FeedCheck : null;

  /// The meet's own data (a replay from OpenPowerlifting has nothing
  /// independent to be checked against there).
  bool get canCrossCheck => meet != null && !meet!.id.startsWith('replay-opl-') && meet!.source != MeetSource.roster;

  Object? _issuesKey;
  List<ScoringIssue> _issues = const [];

  /// Rule and consistency problems in the meet's results.
  List<ScoringIssue> get issues {
    final m = meet;
    if (m == null) return const [];
    if (!identical(_issuesKey, m.lifters)) {
      _issuesKey = m.lifters;
      _issues = ScoringChecks.run(m);
    }
    return _issues;
  }

  /// Compares the meet's results with its OpenPowerlifting page.
  Future<CrossCheckResult> crossCheckOpl({OplMeetsClient? client}) async {
    final m = meet;
    if (m == null) throw OplException('No meet is open.');
    final c = client ?? OplMeetsClient();
    try {
      final ref = _oplRef ?? await _findOnOpl(m, c);
      if (ref == null) {
        throw OplException('"${m.name}" is not on OpenPowerlifting yet. Results are usually added a few weeks after a meet.');
      }
      final path = await c.resolvePath(ref);
      _oplRef = ref.withPath(path);
      final page = await c.loadMeet(path);
      lastCrossCheck = OplCrossCheck.compare(m, page);
      notifyListeners();
      return lastCrossCheck!;
    } finally {
      if (client == null) c.close();
    }
  }

  /// OpenPowerlifting's federation code for a LiftingCast federation name.
  static String oplFed(String federation) {
    final f = federation.trim().toUpperCase();
    if (f.contains('POWERLIFTING AMERICA')) return 'amp';
    if (f == 'USA POWERLIFTING') return 'usapl';
    return f.toLowerCase().replaceAll(RegExp(r'[^a-z0-9-]'), '');
  }

  Future<OplMeetRef?> _findOnOpl(MeetState m, OplMeetsClient c) async {
    final date = LcMeetSummary.parseDate(m.date, null) ?? DateTime.tryParse(m.date);
    final fed = oplFed(m.federation);
    if (date == null || fed.isEmpty) return null;
    OplMeetRef? best;
    var bestScore = 0.0;
    for (final r in await c.fetchList(fed, date.year)) {
      final d = r.day;
      if (d == null || d.difference(date).inDays.abs() > 2) continue;
      final s = MeetDirectory.nameSimilarity(m.name, r.name);
      if (s > bestScore) {
        bestScore = s;
        best = r;
      }
    }
    return bestScore >= 0.5 ? best : null;
  }

  // ---------------------------------------------------------------------------
  // Scouting and imported rosters

  /// Formula picked by the user instead of the meet's own (null = meet's).
  ScoringFormula? get scoringOverride => _scoringOverride;

  void setScoring(ScoringFormula? f) {
    _scoringOverride = f;
    _redecorate();
  }

  bool get canScout => _raw != null && (_raw!.source == MeetSource.liftingCast || _raw!.source == MeetSource.roster);

  /// Lifters scouted, still being looked up, and not on OpenPowerlifting.
  int get scoutedCount => meet?.scouting.length ?? 0;
  int get scoutPending => scout.pendingCount;
  bool scoutMissing(Lifter l) => scout.isKnown(l.name) && !scout.isPending(l.name) && meet?.scouting[l.id] == null;

  /// Looks up every lifter of the meet (or [ids]) on OpenPowerlifting.
  Future<void> scoutLifters([Iterable<String>? ids]) async {
    final m = meet;
    if (m == null || !canScout) return;
    final ls = ids == null ? m.lifters.values : [for (final id in ids) if (m.lifter(id) != null) m.lifter(id)!];
    await scout.scout(ls.map((l) => l.name));
  }

  void _autoScout(MeetState m) {
    if (!canScout || !m.notStarted) return;
    final all = m.lifters.values.toList();
    final names = all.length <= autoScoutLimit
        ? all.map((l) => l.name)
        : all.where((l) => watched.contains(l.id) || l.imported).map((l) => l.name);
    unawaited(scout.scout(names));
  }

  /// Imported roster lifters for the meet [meetId].
  List<RosterEntry> importedFor(String meetId) => _imports[meetId] ??= () {
        final raw = _prefs?.getString('roster.import.$meetId');
        if (raw == null) return <RosterEntry>[];
        try {
          return [for (final e in (jsonDecode(raw) as List).cast<Map<String, Object?>>()) RosterEntry.fromJson(e)];
        } catch (_) {
          return <RosterEntry>[];
        }
      }();

  /// Adds lifters from a pasted or linked roster to the open meet.
  Future<void> importRoster(List<RosterEntry> entries) async {
    final m = _raw;
    if (m == null) return;
    final list = importedFor(m.id);
    final have = {for (final e in list) RosterScout.normalize(e.name)};
    list.addAll(entries.where((e) => have.add(RosterScout.normalize(e.name))));
    await _prefs?.setString('roster.import.${m.id}', jsonEncode([for (final e in list) e.toJson()]));
    _redecorate();
    await scout.scout(entries.map((e) => e.name));
  }

  Future<void> clearImported() async {
    final m = _raw;
    if (m == null) return;
    _imports[m.id] = [];
    await _prefs?.remove('roster.import.${m.id}');
    _redecorate();
  }

  /// Rosters saved for meets that are not on LiftingCast, newest first.
  List<RosterDraft> get savedRosters {
    final raw = _prefs?.getString('rosters.v1');
    if (raw == null) return const [];
    try {
      return [for (final e in (jsonDecode(raw) as List).cast<Map<String, Object?>>()) RosterDraft.fromJson(e)];
    } catch (_) {
      return const [];
    }
  }

  Future<void> saveRoster(RosterDraft draft) async {
    final list = [draft, ...savedRosters.where((d) => d.id != draft.id)].take(20).toList();
    await _prefs?.setString('rosters.v1', jsonEncode([for (final d in list) d.toJson()]));
  }

  Future<void> deleteRoster(String id) async {
    final list = savedRosters.where((d) => d.id != id).toList();
    await _prefs?.setString('rosters.v1', jsonEncode([for (final d in list) d.toJson()]));
    notifyListeners();
  }

  void _redecorate() {
    final raw = _raw;
    if (raw == null) return;
    _apply(raw);
    notifyListeners();
  }

  /// Decorates the feed's meet and narrows it to the part being shown:
  /// [platformMeet] gets the part's day with every lifter, [meet] only the
  /// part's lifters. Returns both.
  (MeetState, MeetState) _apply(MeetState raw) {
    final all = _decorate(raw);
    parts = all.parts;
    if (!parts.contains(part)) part = _defaultPart(all, parts);
    final key = _partsKey;
    if (key != null && (raw.source == MeetSource.liftingCast || raw.source == MeetSource.replay)) {
      partsMemory.remember(key, parts);
    }
    final onDay = all.only(MeetPart(day: part.day));
    final shown = onDay.only(MeetPart(equipment: part.equipment));
    _platformMeet = onDay;
    meet = shown;
    _orders.clear();
    return (onDay, shown);
  }

  /// Adds imported lifters, OpenPowerlifting scouting and the chosen
  /// scoring formula to the feed's meet.
  MeetState _decorate(MeetState raw) {
    var lifters = raw.lifters;
    final imported = importedFor(raw.id);
    if (imported.isNotEmpty) {
      final names = {for (final l in raw.lifters.values) RosterScout.normalize(l.name)};
      final platform = raw.platforms.isEmpty ? 'roster' : raw.platforms.first.id;
      lifters = {...lifters};
      for (var i = 0; i < imported.length; i++) {
        if (names.contains(RosterScout.normalize(imported[i].name))) continue;
        lifters['imp$i'] = imported[i].toLifter('imp$i', 900 + i, platform);
      }
    }
    final scouting = <String, ScoutLine>{};
    if (raw.source == MeetSource.liftingCast || raw.source == MeetSource.roster) {
      final date = LcMeetSummary.parseDate(raw.date, null) ?? DateTime.tryParse(raw.date) ?? DateTime.now();
      for (final l in lifters.values) {
        final line = scout.lineFor(l.name, gender: l.gender, equipment: l.equipment, meetDate: date);
        if (line != null) scouting[l.id] = line;
      }
      if (lifters.values.any((l) => l.gender.isEmpty && (scouting[l.id]?.sex.isNotEmpty ?? false))) {
        lifters = {
          for (final e in lifters.entries)
            e.key: e.value.gender.isEmpty && (scouting[e.key]?.sex.isNotEmpty ?? false)
                ? e.value.copyWith(gender: scouting[e.key]!.sex)
                : e.value,
        };
      }
    }
    if (identical(lifters, raw.lifters) && scouting.isEmpty && _scoringOverride == null) return raw;
    return raw.copyWith(
      lifters: identical(lifters, raw.lifters) ? null : lifters,
      scoring: _scoringOverride,
      scouting: scouting.isEmpty ? null : scouting,
    );
  }

  void selectPlatform(String id) {
    Haptic.select();
    platformId = id;
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Derived data

  LiftingOrder orderFor(String? platform) {
    final m = platformMeet;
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
    Haptic.select();
    if (!watched.remove(id)) watched.add(id);
    if (meet case final m?) _autoScout(m);
    if (primaryId == id && !watched.contains(id)) {
      primaryId = watched.isEmpty ? null : watched.first;
    }
    primaryId ??= watched.isEmpty ? null : watched.first;
    _saveWatch();
    notifyListeners();
  }

  void setPrimary(String id) {
    Haptic.select();
    watched.add(id);
    primaryId = id;
    _saveWatch();
    notifyListeners();
  }

  /// Watch lists are kept per account (the device's when signed out). An
  /// account with no list for a meet starts from the device's.
  void _loadWatch(String meetId) {
    final p = _prefs;
    final mine = account.storagePrefix;
    final key = p?.getStringList('${mine}watch.$meetId') != null ? mine : '';
    final saved = p?.getStringList('${key}watch.$meetId');
    if (saved != null) {
      watched = saved.toSet();
      primaryId = p?.getString('${key}primary.$meetId');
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
    final mine = account.storagePrefix;
    _prefs?.setStringList('${mine}watch.$id', watched.toList());
    if (primaryId != null) _prefs?.setString('${mine}primary.$id', primaryId!);
  }

  String? _accountKey;

  /// Signing in or out swaps in that account's watch list for the open meet.
  void _onAccount() {
    final key = account.storagePrefix;
    if (key == _accountKey) return;
    _accountKey = key;
    final id = _watchMeetId;
    if (id == null) return;
    _loadWatch(id);
    notifyListeners();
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
            if (_catchingUp) {
              // Results missed while offline: one summary, not a toast each.
              _caughtUp++;
              continue;
            }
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
    scout.removeListener(_redecorate);
    scout.dispose();
    _holdTimer?.cancel();
    account.removeListener(_onAccount);
    _netSub?.cancel();
    _notices.close();
    _events.close();
    super.dispose();
  }
}
