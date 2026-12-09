import '../models/meet_models.dart';
import 'safe_text.dart';
import 'liftingcast_client.dart';
import 'meet_schedule.dart';

/// Turns LiftingCast CouchDB documents into a [MeetState].
///
/// Document id prefixes: `m` meet, `p` platform, `r` referee
/// (`r{position}-{platformId}`), `d` division, `l` lifter,
/// `a` attempt (`a{n}{lift initial}-{lifterId}`).
///
/// Birth dates, emails and other personal fields in the documents are
/// ignored and never stored.
class LiftingCastMapper {
  LiftingCastMapper._();

  static MeetState map(
    String meetId,
    Map<String, Map<String, dynamic>> docs, {
    Map<String, DateTime> clockStarts = const {},
  }) {
    Map<String, dynamic>? meetDoc = docs[meetId];
    final divisions = <String, Map<String, dynamic>>{};
    final lifterDocs = <Map<String, dynamic>>[];
    final attemptDocs = <Map<String, dynamic>>[];
    final platformDocs = <Map<String, dynamic>>[];
    final refDocs = <Map<String, dynamic>>[];
    var records = const <String, double>{};
    Map<String, dynamic>? entryDoc;

    for (final entry in docs.entries) {
      final id = entry.key;
      final doc = entry.value;
      if (doc['_deleted'] == true || id.isEmpty) continue;
      switch (id[0]) {
        case 'm':
          meetDoc ??= doc;
        case 'd':
          divisions[id] = doc;
        case 'l':
          lifterDocs.add(doc);
        case 'a':
          attemptDocs.add(doc);
        case 'p':
          platformDocs.add(doc);
        case 'r':
          refDocs.add(doc);
        case 'c' when id == 'crecords':
          records = worldRecordTotals(doc['data']);
        case 'e':
          entryDoc ??= doc;
      }
    }

    final attemptsByLifter = <String, Map<Lift, List<Attempt>>>{};
    final attemptRefs = <String, AttemptRef>{};
    for (final a in attemptDocs) {
      final lifterId = asString(a['lifterId']);
      final lift = LiftX.fromLiftingCast(asString(a['liftName']));
      // 1–3, and 4 for a record attempt.
      final number = asInt(a['attemptNumber'], min: 1, max: 4);
      if (lifterId == null || lift == null || number == null) continue;
      final attempt = Attempt(
        lift: lift,
        number: number,
        weight: _weight(a['weight']),
        result: _result(a['result']),
        decisions: _decisions(a['decisions']),
        juryOverride: a['juryOverride'] != null && a['juryOverride'] != false,
      );
      attemptsByLifter
          .putIfAbsent(lifterId, () => {})
          .putIfAbsent(lift, () => [])
          .add(attempt);
      final attemptId = asString(a['_id']);
      if (attemptId != null) attemptRefs[attemptId] = AttemptRef(lifterId, lift, number);
    }

    final lifters = <String, Lifter>{};
    for (final l in lifterDocs) {
      final id = asString(l['_id']);
      final name = cleanText(l['name'], max: 80);
      if (id == null || name.isEmpty) continue;
      final rawDivs = l['divisions'];
      final divs = rawDivs is List ? rawDivs.whereType<Map>().toList() : const <Map>[];
      final firstDiv = divs.isEmpty ? null : divs.first;
      final division = divisions[firstDiv?['divisionId']];
      final bw = _weight(l['bodyWeight']);
      final attempts = attemptsByLifter[id] ?? {};
      for (final list in attempts.values) {
        list.sort((a, b) => a.number.compareTo(b.number));
      }
      lifters[id] = Lifter(
        id: id,
        name: _titleCase(name),
        gender: '${l['gender'] ?? division?['gender'] ?? ''}'
                .toUpperCase()
                .startsWith('F')
            ? 'F'
            : 'M',
        team: cleanText(l['team']),
        division: switch (cleanText(division?['name'], max: 60)) {
          '' => 'Open',
          final d => d,
        },
        equipment: _equipment(
            firstDiv?['rawOrEquipped'] ?? division?['rawOrEquipped']),
        weightClass: _weightClass(
            division, firstDiv?['declaredAwardsWeightClassId'], bw),
        bodyweight: bw,
        lot: asInt(l['lot'], min: 0, max: 9999) ?? 0,
        session: asInt(l['session'], min: 1, max: 99) ?? 1,
        flight: switch (cleanText(l['flight'] is num ? '${l['flight']}' : l['flight'], max: 8)) {
          '' => 'A',
          final f => f,
        },
        platformId: asString(l['platformId']) ?? '',
        state: cleanText(l['state'], max: 40),
        attempts: attempts,
      );
    }

    final refsByPlatform = <String, Map<RefPosition, RefDecision>>{};
    for (final r in refDocs) {
      final pid = asString(r['platformId']);
      final pos = _position(r['position']);
      if (pid == null || pos == null) continue;
      refsByPlatform.putIfAbsent(pid, () => {})[pos] =
          _decision(r['decision'], r['cards']);
    }

    final platforms = <PlatformState>[
      for (final p in platformDocs)
        if (asString(p['_id']) case final pid?)
        PlatformState(
          id: pid,
          name: 'Platform ${cleanText(p['name'] is num ? '${p['name']}' : p['name'], max: 30)}'.trim(),
          current: attemptRefs[p['currentAttemptId']],
          clockState: switch (p['clockState']) {
            'started' => ClockState.started,
            'stopped' => ClockState.stopped,
            _ => ClockState.initial,
          },
          clockStartedAt: clockStarts[p['_id']],
          // 1 s to 10 min; anything else is not a real clock.
          clockLength: Duration(milliseconds: asInt(p['clockTimerLength'], min: 1000, max: 600000) ?? 60000),
          liveRefs: refsByPlatform[p['_id']] ?? const {},
          barAndCollars: _weight(p['barAndCollarsWeight']) ?? 25,
        ),
    ]..sort((a, b) => a.name.compareTo(b.name));

    final name = switch (cleanText(meetDoc?['name'])) {
      '' => 'LiftingCast meet',
      final n => n,
    };
    final federation = _federation(cleanText(meetDoc?['federation'], max: 60));

    // Days and session times from the published schedule (LiftingCast has
    // one date per meet and none per session).
    final start = LcMeetSummary.parseDate(asString(meetDoc?['date']), asString(meetDoc?['dateFormat']));
    final description = entryDoc?['description'];
    // An entry page is a few kB; a huge one is not a schedule.
    final schedule = start != null && description is String && description.length < 50000
        ? MeetSchedule.parse(description, start)
        : null;
    if (schedule != null && schedule.multiDay) {
      lifters.updateAll((_, l) => switch (schedule.sessions[l.session]?.day) {
            final d? when d != l.day => _withDay(l, d),
            _ => l,
          });
    }
    return MeetState(
      id: meetId,
      name: name,
      source: MeetSource.liftingCast,
      date: asString(meetDoc?['date']) ?? '',
      federation: federation,
      units: (asString(meetDoc?['units']) ?? '').toUpperCase() == 'LBS' ? 'LBS' : 'KG',
      lifters: lifters,
      platforms: platforms,
      updatedAt: DateTime.now(),
      worldRecords: records,
      scoring: ScoringFormulaX.forMeet(name, federation, hasRecords: records.isNotEmpty),
      days: schedule != null && schedule.multiDay
          ? [for (var i = 0; i < schedule.days.length; i++) MeetDay(number: i + 1, date: schedule.days[i], sourceId: meetId)]
          : const [],
      sessions: {
        if (schedule != null)
          for (final s in schedule.sessions.values) SessionInfo.key(schedule.multiDay ? s.day : 1, s.number): s,
      },
    );
  }

  static Lifter _withDay(Lifter l, int day) => l.copyWith(day: day);

  /// World record totals (kg) from the meet's `crecords` document:
  /// `data[GENDER][RAW|EQUIPPED][tested][division][class].FP.T.W`.
  /// Open-division records are used; other divisions fill classes open lacks.
  static Map<String, double> worldRecordTotals(Object? data) {
    final out = <String, double>{};
    if (data is! Map) return out;
    for (final g in data.entries) {
      final gender = '${g.key}'.toUpperCase().startsWith('F') ? 'F' : 'M';
      if (g.value is! Map) continue;
      for (final e in (g.value as Map).entries) {
        final equipment = _equipment(e.key) == 'Equipped' ? 'Equipped' : 'Raw';
        if (e.value is! Map) continue;
        for (final tested in (e.value as Map).values) {
          if (tested is! Map) continue;
          final divs = tested.entries.toList()
            ..sort((a, b) => (a.key == 'O' ? 0 : 1).compareTo(b.key == 'O' ? 0 : 1));
          for (final d in divs) {
            if (d.value is! Map) continue;
            for (final c in (d.value as Map).entries) {
              final w = c.value is Map ? (c.value as Map)['FP'] : null;
              final t = w is Map ? w['T'] : null;
              final kg = t is Map ? _weight(t['W']) : null;
              if (kg == null) continue;
              out.putIfAbsent(MeetState.recordKey(gender, equipment, '${c.key}'), () => kg);
            }
          }
        }
      }
    }
    return out;
  }

  /// A bar or body weight: positive, finite and under 2,000 (kg or lb).
  static double? _weight(Object? v) {
    final d = asNumber(v);
    return d == null || d <= 0 || d >= 2000 ? null : d;
  }

  static LiftResult _result(Object? v) => switch (v) {
        'good' => LiftResult.good,
        'bad' => LiftResult.bad,
        _ => LiftResult.pending,
      };

  static RefPosition? _position(Object? v) => switch (v) {
        'left' => RefPosition.left,
        'head' => RefPosition.head,
        'right' => RefPosition.right,
        _ => null,
      };

  static RefDecision _decision(Object? decision, Object? cards) {
    final set = <CardColor>{};
    if (cards is Map) {
      if (cards['red'] == true) set.add(CardColor.red);
      if (cards['blue'] == true) set.add(CardColor.blue);
      if (cards['yellow'] == true) set.add(CardColor.yellow);
    }
    return RefDecision(
      good: switch (decision) {
        'good' => true,
        'bad' => false,
        _ => null,
      },
      cards: set,
    );
  }

  static Map<RefPosition, RefDecision> _decisions(Object? v) {
    if (v is! Map) return const {};
    final out = <RefPosition, RefDecision>{};
    for (final e in v.entries) {
      final pos = _position(e.key);
      final d = e.value;
      if (pos == null || d is! Map) continue;
      out[pos] = _decision(d['decision'], d['cards']);
    }
    return out;
  }

  static String _equipment(Object? v) {
    final s = '${v ?? ''}'.toUpperCase();
    if (s.contains('WRAPS')) return 'Wraps';
    if (s.contains('EQUIP') || s.contains('SINGLE') || s.contains('MULTI')) {
      return 'Equipped';
    }
    return 'Raw';
  }

  /// The class the lifter weighed into; before weigh-ins, the class they
  /// declared when entering. (The weigh-in decides the class: a lifter who
  /// declared 82.5 and weighs 86.1 lifts in the 90s, as the official
  /// results show.)
  static String _weightClass(
      Map<String, dynamic>? division, Object? classId, double? bw) {
    final classes = division?['weightClasses'];
    if (classes is Map) {
      final declared = classes[classId];
      if (bw == null && declared is Map && declared['name'] != null) {
        return _className(declared['name']);
      }
      if (bw != null) {
        final sorted = classes.values
            .whereType<Map>()
            .where((c) => c['maxWeight'] is num)
            .toList()
          ..sort((a, b) =>
              (a['maxWeight'] as num).compareTo(b['maxWeight'] as num));
        for (final c in sorted) {
          if (bw <= (c['maxWeight'] as num)) return _className(c['name']);
        }
      }
      if (declared is Map && declared['name'] != null) return _className(declared['name']);
    }
    return '';
  }

  static String _className(Object? v) => cleanText(v is num ? '$v' : v, max: 12);

  static String _federation(String? v) => switch (v) {
        null || '' => '',
        'POWERLIFTING_AMERICA' => 'Powerlifting America',
        _ => v.replaceAll('_', ' '),
      };

  static String _titleCase(String name) {
    if (name != name.toUpperCase()) return name;
    return name
        .toLowerCase()
        .split(' ')
        .map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1))
        .join(' ');
  }
}
