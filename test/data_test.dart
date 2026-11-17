import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:liftwatch/data/liftingcast_client.dart';
import 'package:liftwatch/data/liftingcast_mapper.dart';
import 'package:liftwatch/data/qualifying_totals.dart';
import 'package:liftwatch/models/meet_models.dart';

void main() {
  group('USAPL qualifying totals sheet', () {
    late QualifyingTotals qts;
    setUpAll(() {
      qts = QualifyingTotals.fromSnapshot(File('assets/usapl_qt_snapshot.csv').readAsStringSync());
    });

    double? qt(String meet, String sex, String eq, String cat, String cls) =>
        qts.match(meet: meet, sex: sex, equipment: eq, category: cat)?.totalFor(cls);

    test('2027 Nationals raw open and junior', () {
      expect(qt('2027 USA Powerlifting Nationals', 'F', 'Raw', 'Open', '70'), 405);
      expect(qt('2027 USA Powerlifting Nationals', 'M', 'Raw', 'Open', '82.5'), 672.5);
      expect(qt('2027 USA Powerlifting Nationals', 'M', 'Raw', 'Junior', '93'), isNull);
      expect(qt('2027 USA Powerlifting Nationals', 'M', 'Raw', 'Junior', '90'), 680);
      expect(qt('2027 USA Powerlifting Nationals', 'M', 'Equipped', 'Open', '140+'), 757.5);
    });

    test('collegiate team-roster and independent totals', () {
      expect(qt('USAPL Collegiate Nationals', 'M', 'Raw', 'Team roster', '82.5'), 600);
      expect(qt('USAPL Collegiate Nationals', 'F', 'Raw', 'Independent', '70'), 410);
      expect(qt('USAPL Collegiate Nationals', 'F', 'Equipped', 'Team roster', '44'), 195);
    });

    test('high school varsity and regionals', () {
      expect(qt('USAPL High School Nationals', 'M', 'Raw', 'Varsity', '75'), 420);
      expect(qt('USAPL High School Nationals', 'F', 'Raw', 'JV', '52'), 140);
      expect(qt('2026 USAPL Regionals', 'M', 'Raw', 'Open', '90'), 477.5);
    });

    test('text-only rules keep their note', () {
      final master3 = qts.match(
          meet: '2027 USA Powerlifting Nationals', sex: 'F', equipment: 'Raw', category: 'Master 3');
      expect(master3?.note, contains('75kg'));
      expect(qts.forMeet('USAPL Bench & Special Nationals'), isNotEmpty);
      expect(qts.forMeet('2027 PA Age Division Nationals').single.note, contains('75 kg'));
    });

    test('weight class labels normalise', () {
      expect(QtStandard.normalizeClass('-44kg'), '44');
      expect(QtStandard.normalizeClass('100kg+'), '100+');
      expect(QtStandard.normalizeClass('82.5'), '82.5');
    });

    test('CSV parser handles quoted commas and newlines', () {
      final rows = QualifyingTotals.parseCsv('a,"b, c","line1\nline2"\nd,e,f\n');
      expect(rows, [
        ['a', 'b, c', 'line1\nline2'],
        ['d', 'e', 'f'],
      ]);
    });
  });

  group('LiftingCast', () {
    test('parses meet ids from links', () {
      expect(LiftingCastClient.parseMeetId('https://liftingcast.com/meets/m08rajjluqzy/lifters'), 'm08rajjluqzy');
      expect(LiftingCastClient.parseMeetId('m03hurbr0ull'), 'm03hurbr0ull');
      expect(LiftingCastClient.parseMeetId('not a meet'), isNull);
    });

    test('maps CouchDB documents to a meet', () {
      // Shapes copied from a real read-only meet database; values are made up.
      final docs = <String, Map<String, dynamic>>{
        'mtest00000001': {
          '_id': 'mtest00000001', 'name': 'Test Open', 'date': '11/15/2026',
          'units': 'KG', 'federation': 'POWERLIFTING_AMERICA',
          'contactEmail': 'ignored@example.com',
        },
        'pplat1': {
          '_id': 'pplat1', 'name': '1', 'clockState': 'started', 'clockTimerLength': 60000,
          'currentAttemptId': 'a2s-llifter1', 'barAndCollarsWeight': 25,
        },
        'rleft-pplat1': {'_id': 'rleft-pplat1', 'platformId': 'pplat1', 'position': 'left', 'decision': 'bad', 'cards': {'red': true}},
        'rhead-pplat1': {'_id': 'rhead-pplat1', 'platformId': 'pplat1', 'position': 'head', 'decision': 'good', 'cards': null},
        'ddiv1': {
          '_id': 'ddiv1', 'name': "Men's Raw Open", 'gender': 'MALE', 'rawOrEquipped': 'RAW',
          'weightClasses': {
            'w-1': {'_id': 'w-1', 'name': '83', 'maxWeight': 83},
            'w-2': {'_id': 'w-2', 'name': '93', 'maxWeight': 93},
          },
        },
        'llifter1': {
          '_id': 'llifter1', 'name': 'ALEX SAMPLE', 'team': ' LSU  Powerlifting ', 'gender': 'MALE',
          'birthDate': '01/01/2000', 'session': 2, 'flight': 'B', 'lot': 14, 'platformId': 'pplat1',
          'bodyWeight': 82.1,
          'divisions': [{'divisionId': 'ddiv1', 'rawOrEquipped': 'RAW', 'declaredAwardsWeightClassId': 'w-1'}],
        },
        'a1s-llifter1': {
          '_id': 'a1s-llifter1', 'lifterId': 'llifter1', 'liftName': 'squat', 'attemptNumber': '1',
          'weight': 200, 'result': 'bad',
          'decisions': {
            'left': {'decision': 'bad', 'cards': {'red': true, 'blue': false, 'yellow': false}},
            'head': {'decision': 'bad', 'cards': {'red': true}},
            'right': {'decision': 'good', 'cards': {'red': false}},
          },
        },
        'a2s-llifter1': {
          '_id': 'a2s-llifter1', 'lifterId': 'llifter1', 'liftName': 'squat', 'attemptNumber': '2', 'weight': 200,
        },
        'a1d-llifter1': {
          '_id': 'a1d-llifter1', 'lifterId': 'llifter1', 'liftName': 'dead', 'attemptNumber': '1',
          'weight': 280, 'result': 'good', 'juryOverride': true,
        },
      };
      final meet = LiftingCastMapper.map('mtest00000001', docs);
      expect(meet.name, 'Test Open');
      expect(meet.federation, 'Powerlifting America');
      final l = meet.lifter('llifter1')!;
      expect(l.name, 'Alex Sample');
      expect(l.team, 'LSU Powerlifting');
      expect(l.weightClass, '83');
      expect(l.equipment, 'Raw');
      expect((l.session, l.flight, l.lot), (2, 'B', 14));
      final s1 = l.attempt(Lift.squat, 1)!;
      expect(s1.result, LiftResult.bad);
      expect(s1.redLights, 2);
      expect(s1.whiteLights, 1);
      expect(s1.cards, [CardColor.red]);
      expect(l.attempt(Lift.deadlift, 1)!.juryOverride, isTrue);
      final p = meet.platforms.single;
      expect(p.current, const AttemptRef('llifter1', Lift.squat, 2));
      expect(p.clockState, ClockState.started);
      expect(p.liveRefs[RefPosition.left]!.good, isFalse);
      expect(p.liveRefs[RefPosition.left]!.cards, {CardColor.red});
      expect(p.liveRefs[RefPosition.head]!.good, isTrue);
      expect(p.liveRefs[RefPosition.right], isNull);
    });
  });
}
