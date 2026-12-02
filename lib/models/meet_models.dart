
import '../l10n/l10n.dart';// Core domain model for a powerlifting meet.
//
// Both data sources (the offline simulator and LiftingCast) map into these
// immutable classes, so every screen and the lock-screen widget share one
// shape.

enum Lift { squat, bench, deadlift }

extension LiftX on Lift {
  String get label => switch (this) {
        Lift.squat => tr('Squat'),
        Lift.bench => tr('Bench'),
        Lift.deadlift => tr('Deadlift'),
      };

  String get short => switch (this) {
        Lift.squat => 'S',
        Lift.bench => 'B',
        Lift.deadlift => 'D',
      };

  /// Name LiftingCast uses in its documents.
  String get liftingCastKey => switch (this) {
        Lift.squat => 'squat',
        Lift.bench => 'bench',
        Lift.deadlift => 'dead',
      };

  static Lift? fromLiftingCast(String? key) => switch (key) {
        'squat' => Lift.squat,
        'bench' => Lift.bench,
        'dead' || 'deadlift' => Lift.deadlift,
        _ => null,
      };
}

/// The three referees. "Head" is the centre (chief) referee.
enum RefPosition { left, head, right }

extension RefPositionX on RefPosition {
  String get label => switch (this) {
        RefPosition.left => tr('Left'),
        RefPosition.head => tr('Head'),
        RefPosition.right => tr('Right'),
      };
}

/// Failure cards a referee shows alongside a red light.
enum CardColor { red, blue, yellow }

enum LiftResult { pending, good, bad }

class RefDecision {
  const RefDecision({this.good, this.cards = const {}});

  /// `true` = white light, `false` = red light, `null` = not decided yet.
  final bool? good;
  final Set<CardColor> cards;

  bool get decided => good != null;

  static const empty = RefDecision();

  @override
  bool operator ==(Object other) =>
      other is RefDecision &&
      other.good == good &&
      other.cards.length == cards.length &&
      other.cards.containsAll(cards);

  @override
  int get hashCode => Object.hash(good, Object.hashAllUnordered(cards));
}

class Attempt {
  const Attempt({
    required this.lift,
    required this.number,
    this.weight,
    this.result = LiftResult.pending,
    this.decisions = const {},
    this.juryOverride = false,
  });

  final Lift lift;

  /// 1, 2 or 3. 4 is a record attempt that never counts toward the total.
  final int number;

  /// Declared bar weight in the meet's units, or `null` if not declared yet.
  final double? weight;
  final LiftResult result;
  final Map<RefPosition, RefDecision> decisions;

  /// The jury reversed the referees' decision.
  final bool juryOverride;

  bool get declared => weight != null && weight! > 0;
  bool get done => result != LiftResult.pending;
  bool get isGood => result == LiftResult.good;

  int get whiteLights => decisions.values.where((d) => d.good == true).length;
  int get redLights => decisions.values.where((d) => d.good == false).length;

  /// All cards shown on this attempt, most common first.
  List<CardColor> get cards {
    final counts = <CardColor, int>{};
    for (final d in decisions.values) {
      for (final c in d.cards) {
        counts[c] = (counts[c] ?? 0) + 1;
      }
    }
    final list = counts.keys.toList()
      ..sort((a, b) => counts[b]!.compareTo(counts[a]!));
    return list;
  }

  Attempt copyWith({
    double? weight,
    LiftResult? result,
    Map<RefPosition, RefDecision>? decisions,
    bool? juryOverride,
  }) =>
      Attempt(
        lift: lift,
        number: number,
        weight: weight ?? this.weight,
        result: result ?? this.result,
        decisions: decisions ?? this.decisions,
        juryOverride: juryOverride ?? this.juryOverride,
      );
}

class Lifter {
  const Lifter({
    required this.id,
    required this.name,
    required this.gender,
    this.team = '',
    this.division = 'Open',
    this.equipment = 'Raw',
    this.weightClass = '',
    this.bodyweight,
    this.lot = 0,
    this.session = 1,
    this.flight = 'A',
    this.platformId = '',
    this.state = '',
    this.attempts = const {},
    this.isDemo = false,
    this.imported = false,
    this.day = 1,
  });

  final String id;
  final String name;

  /// 'M' or 'F'.
  final String gender;
  final String team;
  final String division;
  final String equipment;

  /// Weight class label, e.g. `83` or `120+`.
  final String weightClass;
  final double? bodyweight;
  final int lot;
  final int session;
  final String flight;
  final String platformId;
  final String state;

  /// Attempts per lift, ordered by attempt number.
  final Map<Lift, List<Attempt>> attempts;

  /// Fictional lifter from the offline simulator.
  final bool isDemo;

  /// Added from a roster the user imported (paste or link), not from the
  /// meet's own entries.
  final bool imported;

  /// Day of a multi-day meet this lifter lifts on (1 = first day).
  final int day;

  List<Attempt> attemptsFor(Lift lift) => attempts[lift] ?? const [];

  Attempt? attempt(Lift lift, int number) {
    for (final a in attemptsFor(lift)) {
      if (a.number == number) return a;
    }
    return null;
  }

  String get firstName => name.split(' ').first;

  String get shortName {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.length < 2) return name;
    final s = '${parts.first} ${parts.last[0]}.';
    // In right-to-left text a Latin "Nia O." would show as ".Nia O":
    // isolate it so it reads in its own direction.
    return L.rtl ? '\u2068$s\u2069' : s;
  }

  /// 'Raw' or 'Equipped': raw, classic and wraps lift raw; single-ply,
  /// multi-ply and other gear count as equipped.
  String get kind => equipmentKind(equipment);

  static String equipmentKind(String equipment) {
    final e = equipment.trim().toLowerCase();
    return e.isEmpty || e.startsWith('raw') || e.contains('wraps') || e.contains('classic') || e.contains('sleeves')
        ? 'Raw'
        : 'Equipped';
  }

  String get initials {
    final parts = name.trim().split(RegExp(r'\s+'));
    return parts.take(2).map((p) => p.isEmpty ? '' : p[0]).join().toUpperCase();
  }

  Lifter copyWith({
    Map<Lift, List<Attempt>>? attempts,
    double? bodyweight,
    String? gender,
    String? weightClass,
    int? day,
  }) =>
      Lifter(
        id: id,
        name: name,
        gender: gender ?? this.gender,
        team: team,
        division: division,
        equipment: equipment,
        weightClass: weightClass ?? this.weightClass,
        bodyweight: bodyweight ?? this.bodyweight,
        lot: lot,
        session: session,
        flight: flight,
        platformId: platformId,
        state: state,
        attempts: attempts ?? this.attempts,
        isDemo: isDemo,
        imported: imported,
        day: day ?? this.day,
      );
}

/// Identifies one attempt of one lifter.
class AttemptRef {
  const AttemptRef(this.lifterId, this.lift, this.number);

  final String lifterId;
  final Lift lift;
  final int number;

  @override
  bool operator ==(Object other) =>
      other is AttemptRef &&
      other.lifterId == lifterId &&
      other.lift == lift &&
      other.number == number;

  @override
  int get hashCode => Object.hash(lifterId, lift, number);

  @override
  String toString() => '$lifterId ${lift.short}$number';
}

enum ClockState { initial, started, stopped }

class PlatformState {
  const PlatformState({
    required this.id,
    required this.name,
    this.current,
    this.clockState = ClockState.initial,
    this.clockStartedAt,
    this.clockLength = const Duration(seconds: 60),
    this.liveRefs = const {},
    this.barAndCollars = 25,
    this.day = 1,
  });

  final String id;
  final String name;

  /// The attempt on the platform right now.
  final AttemptRef? current;
  final ClockState clockState;
  final DateTime? clockStartedAt;
  final Duration clockLength;

  /// Lights as the referees enter them, before the result is saved.
  final Map<RefPosition, RefDecision> liveRefs;

  /// Bar plus collars, used for the plate-loading picture.
  final double barAndCollars;

  /// Day of a multi-day meet this platform runs (merged day meets).
  final int day;

  Duration clockRemaining(DateTime now) {
    if (clockState != ClockState.started || clockStartedAt == null) {
      return clockLength;
    }
    final left = clockLength - now.difference(clockStartedAt!);
    return left.isNegative ? Duration.zero : left;
  }
}

enum MeetSource { demo, liftingCast, replay, roster }

/// How Best Lifter is decided.
enum ScoringFormula {
  /// DOTS: USAPL, USPA and most non-IPF meets.
  dots,

  /// IPF GL points: IPF and its affiliates (Powerlifting America, …).
  gl,

  /// Total as a percentage of the world record total in the lifter's class
  /// (the Sheffield format).
  recordPct,
}

extension ScoringFormulaX on ScoringFormula {
  String get label => switch (this) {
        ScoringFormula.dots => 'DOTS',
        ScoringFormula.gl => 'GL',
        ScoringFormula.recordPct => tr('% of WR'),
      };

  String get explain => switch (this) {
        ScoringFormula.dots => tr('DOTS: bodyweight-adjusted total'),
        ScoringFormula.gl => tr('IPF GL points: bodyweight-adjusted total'),
        ScoringFormula.recordPct => tr('Total as a % of the world record total in the lifter\'s class'),
      };

  /// "402.1 DOTS", "121.3 GL", "101.3% of WR".
  String format(double v) => switch (this) {
        ScoringFormula.recordPct => tr('{0}% of WR', [_dec(v)]),
        _ => '${_dec(v)} $label',
      };

  /// The formula a meet is scored by, from its name and federation.
  static ScoringFormula forMeet(String name, String federation, {bool hasRecords = false}) {
    final n = name.toLowerCase();
    final f = federation.toLowerCase();
    if (n.contains('sheffield') && hasRecords) return ScoringFormula.recordPct;
    final ipf = f == 'ipf' ||
        f.contains('powerlifting america') ||
        RegExp(r'\bipf\b').hasMatch(n) ||
        n.contains('powerlifting america');
    return ipf ? ScoringFormula.gl : ScoringFormula.dots;
  }
}

/// A lifter's competition history from OpenPowerlifting, used before (or
/// instead of) attempts in this meet. Weights are in kilograms.
class ScoutLine {
  const ScoutLine({
    required this.oplName,
    required this.username,
    this.sex = '',
    this.equipment = '',
    this.weightClass = '',
    this.bodyweight,
    this.squat,
    this.bench,
    this.deadlift,
    this.total,
    this.totalDate = '',
    this.totalMeet = '',
    this.lastDate = '',
    this.lastMeet = '',
    this.lastTotal,
    this.meets = 0,
    this.recent = true,
    this.namesakes = 0,
  });

  final String oplName;
  final String username;

  /// 'M' or 'F' from their results ('' when unknown).
  final String sex;
  final String equipment;

  /// Weight class and bodyweight at their latest meet.
  final String weightClass;
  final double? bodyweight;

  /// Best lifts and total over the two years before this meet (or ever,
  /// when [recent] is false).
  final double? squat;
  final double? bench;
  final double? deadlift;
  final double? total;
  final String totalDate;
  final String totalMeet;

  final String lastDate;
  final String lastMeet;
  final double? lastTotal;

  /// Meets on record before this one.
  final int meets;
  final bool recent;

  /// Other lifters with this name active in the last three years: this
  /// line is the most recently active one, so it may be the wrong person.
  final int namesakes;

  ScoutLine withNamesakes(int n) => ScoutLine(
        oplName: oplName, username: username, sex: sex, equipment: equipment, weightClass: weightClass, //
        bodyweight: bodyweight, squat: squat, bench: bench, deadlift: deadlift, total: total,
        totalDate: totalDate, totalMeet: totalMeet, lastDate: lastDate, lastMeet: lastMeet, lastTotal: lastTotal,
        meets: meets, recent: recent, namesakes: n,
      );

  String get profileUrl => 'https://www.openpowerlifting.org/u/$username';

  double? best(Lift lift) => switch (lift) {
        Lift.squat => squat,
        Lift.bench => bench,
        Lift.deadlift => deadlift,
      };

  bool get hasLifts => (squat ?? 0) > 0 || (bench ?? 0) > 0 || (deadlift ?? 0) > 0;

  Map<String, Object?> toJson() => {
        'n': oplName, 'u': username, 'x': sex, 'e': equipment, 'c': weightClass, 'w': bodyweight, //
        's': squat, 'b': bench, 'd': deadlift, 't': total, 'td': totalDate, 'tm': totalMeet,
        'ld': lastDate, 'lm': lastMeet, 'lt': lastTotal, 'm': meets, 'r': recent, 'ns': namesakes,
      };

  static ScoutLine fromJson(Map<String, Object?> j) {
    double? d(String k) => (j[k] as num?)?.toDouble();
    String s(String k) => j[k] as String? ?? '';
    return ScoutLine(
      oplName: s('n'), username: s('u'), sex: s('x'), equipment: s('e'), weightClass: s('c'), //
      bodyweight: d('w'), squat: d('s'), bench: d('b'), deadlift: d('d'), total: d('t'),
      totalDate: s('td'), totalMeet: s('tm'), lastDate: s('ld'), lastMeet: s('lm'), lastTotal: d('lt'),
      meets: (j['m'] as num?)?.toInt() ?? 0, recent: j['r'] as bool? ?? true, namesakes: (j['ns'] as num?)?.toInt() ?? 0,
    );
  }
}

/// One day of a multi-day meet.
class MeetDay {
  const MeetDay({required this.number, this.date, this.sourceId = '', this.label = ''});

  final int number;
  final DateTime? date;

  /// The LiftingCast meet for this day, when each day is its own meet.
  final String sourceId;

  /// "Day 2", or the name the meet gives it.
  final String label;

  String get title => label.isNotEmpty ? label : tr('Day {0}', [number]);
}

/// One of the separate meets inside what a source publishes as one: a day
/// of a multi-day meet, and/or its raw or its equipped lifters. Raw and
/// equipped lifters compete separately, and each day of a multi-day meet
/// is followed on its own.
class MeetPart {
  const MeetPart({this.day, this.equipment});

  /// The day (1 = first); null for a one-day meet.
  final int? day;

  /// 'Raw' or 'Equipped'; null when the meet (or day) has only one kind.
  final String? equipment;

  static const all = MeetPart();

  bool get isAll => day == null && equipment == null;

  /// Stored form: "2|Raw", "|Equipped", "1|".
  String get key => '${day ?? ''}|${equipment ?? ''}';

  static MeetPart? parse(String? key) {
    if (key == null || !key.contains('|')) return null;
    final i = key.indexOf('|');
    final e = key.substring(i + 1);
    return MeetPart(day: int.tryParse(key.substring(0, i)), equipment: e.isEmpty ? null : e);
  }

  /// "Day 2 · Raw", "Equipped", "Day 1".
  String get label => [
        if (day != null) tr('Day {0}', [day]),
        if (equipment != null) tr(equipment!),
      ].join(' · ');

  bool includes(Lifter l) => (day == null || l.day == day) && (equipment == null || l.kind == equipment);

  @override
  bool operator ==(Object other) => other is MeetPart && other.day == day && other.equipment == equipment;

  @override
  int get hashCode => Object.hash(day, equipment);

  @override
  String toString() => 'MeetPart($key)';
}

/// When a session lifts, from the meet's published schedule.
class SessionInfo {
  const SessionInfo({required this.day, required this.number, this.label = '', this.start});

  final int day;
  final int number;

  /// The schedule's own name for it ("Primetime"), if any.
  final String label;

  /// Lifting begins (local time), when the schedule says.
  final DateTime? start;

  static String key(int day, int session) => '$day:$session';
}

class MeetState {
  const MeetState({
    required this.id,
    required this.name,
    required this.source,
    required this.lifters,
    required this.platforms,
    this.date = '',
    this.federation = '',
    this.units = 'KG',
    this.updatedAt,
    this.scoring = ScoringFormula.dots,
    this.worldRecords = const {},
    this.scouting = const {},
    this.note = '',
    this.days = const [],
    this.sessions = const {},
  });

  final String id;
  final String name;
  final MeetSource source;
  final String date;
  final String federation;

  /// 'KG' or 'LBS'. Weights are stored in these units.
  final String units;
  final Map<String, Lifter> lifters;
  final List<PlatformState> platforms;
  final DateTime? updatedAt;

  /// How Best Lifter is decided in this meet.
  final ScoringFormula scoring;

  /// World record totals in kg, keyed by [recordKey].
  final Map<String, double> worldRecords;

  /// OpenPowerlifting history per lifter id, for lifters scouted before
  /// they have lifted.
  final Map<String, ScoutLine> scouting;

  /// Caveat about where the data came from, shown with the meet.
  final String note;

  /// The meet's days when it runs over more than one (empty = one day).
  final List<MeetDay> days;

  /// Session schedule keyed by [SessionInfo.key].
  final Map<String, SessionInfo> sessions;

  bool get multiDay => days.length > 1;

  /// Day [number] of the meet, if it lists its days.
  MeetDay? day(int number) {
    for (final d in days) {
      if (d.number == number) return d;
    }
    return null;
  }

  SessionInfo? sessionInfo(int day, int session) => sessions[SessionInfo.key(day, session)];

  /// "Session 3", "Day 2 · Session 1", "Primetime".
  String sessionLabel(Lifter l) {
    final info = sessionInfo(l.day, l.session);
    final name = info != null && info.label.isNotEmpty ? info.label : tr('Session {0}', [l.session]);
    return multiDay ? '${day(l.day)?.title ?? tr('Day {0}', [l.day])} · $name' : name;
  }

  /// The days lifters lift on, when there is more than one.
  List<int> get dayNumbers {
    final fromDays = [for (final d in days) d.number]..sort();
    if (fromDays.length > 1) return fromDays;
    final fromLifters = {for (final l in lifters.values) l.day}.toList()..sort();
    return fromLifters.length > 1 ? fromLifters : const [];
  }

  /// The separate meets in this one: one per day of a multi-day meet, and
  /// raw and equipped apart where both lift (Raw first). A meet with one
  /// day and one kind is a single part, [MeetPart.all].
  List<MeetPart> get parts {
    final out = <MeetPart>[];
    final dayList = dayNumbers;
    for (final d in dayList.isEmpty ? const <int?>[null] : dayList) {
      final kinds = {
        for (final l in lifters.values)
          if (d == null || l.day == d) l.kind,
      };
      if (kinds.length > 1) {
        for (final k in const ['Raw', 'Equipped']) {
          if (kinds.contains(k)) out.add(MeetPart(day: d, equipment: k));
        }
      } else {
        out.add(MeetPart(day: d));
      }
    }
    return out;
  }

  /// This meet narrowed to one [part]: its lifters, and for a day, that
  /// day's platforms (when days have their own) and schedule entry.
  MeetState only(MeetPart part) {
    if (part.isAll) return this;
    final d = part.day;
    final platformDays = {for (final p in platforms) p.day};
    return MeetState(
      id: id,
      name: name,
      source: source,
      lifters: {
        for (final e in lifters.entries)
          if (part.includes(e.value)) e.key: e.value,
      },
      platforms: d != null && platformDays.length > 1 ? [for (final p in platforms) if (p.day == d) p] : platforms,
      date: date,
      federation: federation,
      units: units,
      updatedAt: updatedAt,
      scoring: scoring,
      worldRecords: worldRecords,
      scouting: scouting,
      note: note,
      days: d == null ? days : [for (final x in days) if (x.number == d) x],
      sessions: sessions,
    );
  }

  /// 'M|Raw|74', 'F|Equipped|84+'.
  static String recordKey(String gender, String equipment, String weightClass) {
    final e = equipment.toLowerCase();
    final raw = e.isEmpty || e.startsWith('raw') || e == 'wraps' || e == 'classic';
    return '${gender.toUpperCase().startsWith('F') ? 'F' : 'M'}|${raw ? 'Raw' : 'Equipped'}|$weightClass';
  }

  /// No attempt has been taken yet.
  bool get notStarted => !lifters.values.any((l) => l.attempts.values.any((list) => list.any((a) => a.done)));

  MeetState copyWith({
    Map<String, Lifter>? lifters,
    ScoringFormula? scoring,
    Map<String, ScoutLine>? scouting,
  }) =>
      MeetState(
        id: id,
        name: name,
        source: source,
        lifters: lifters ?? this.lifters,
        platforms: platforms,
        date: date,
        federation: federation,
        units: units,
        updatedAt: updatedAt,
        scoring: scoring ?? this.scoring,
        worldRecords: worldRecords,
        scouting: scouting ?? this.scouting,
        note: note,
        days: days,
        sessions: sessions,
      );

  bool get isKg => units.toUpperCase() != 'LBS';
  String get unitLabel => isKg ? 'kg' : 'lb';

  /// Converts a weight in the meet's units to kilograms.
  double toKg(double w) => isKg ? w : w / 2.20462;

  Lifter? lifter(String? id) => id == null ? null : lifters[id];

  PlatformState? platform(String? id) {
    for (final p in platforms) {
      if (p.id == id) return p;
    }
    return null;
  }

  Attempt? attemptFor(AttemptRef? ref) {
    if (ref == null) return null;
    return lifters[ref.lifterId]?.attempt(ref.lift, ref.number);
  }

  Set<String> get teams => {
        for (final l in lifters.values)
          if (l.team.trim().isNotEmpty) l.team.trim(),
      };
}

/// One decimal with the language's decimal mark.
String _dec(double v) => decimalMark == '.' ? v.toStringAsFixed(1) : v.toStringAsFixed(1).replaceAll('.', decimalMark);
