import 'package:flutter_test/flutter_test.dart';
import 'package:liftwatch/data/liftingcast_mapper.dart';
import 'package:liftwatch/data/roster_import.dart';
import 'package:liftwatch/models/meet_models.dart';

/// Anyone can publish a meet on LiftingCast, so every field it sends is
/// untrusted: a wrong type, a huge value or hidden text-direction characters
/// must never stop a meet from loading or disguise a lifter's name.
Map<String, Map<String, dynamic>> _meet() => {
      'mhost': {'_id': 'mhost', 'name': 'Hostile Open', 'units': 'KG', 'date': '11/21/2026', 'federation': 'USAPL'},
      'dopen': {
        '_id': 'dopen',
        'name': 'Open',
        'gender': 'MALE',
        'rawOrEquipped': 'RAW',
        'weightClasses': {
          'w93': {'name': '93', 'maxWeight': 93},
          'w105': {'name': '105', 'maxWeight': 105},
        },
      },
      'lone': {
        '_id': 'lone',
        'name': 'Alex Example',
        'gender': 'MALE',
        'team': 'Team A',
        'lot': 3,
        'session': 1,
        'flight': 'A',
        'platformId': 'pone',
        'bodyWeight': 92.4,
        'divisions': [
          {'divisionId': 'dopen', 'rawOrEquipped': 'RAW', 'declaredAwardsWeightClassId': 'w93'},
        ],
      },
      'a1s-lone': {
        '_id': 'a1s-lone',
        'lifterId': 'lone',
        'liftName': 'squat',
        'attemptNumber': '1',
        'weight': 200,
        'result': 'good',
        'decisions': {
          'left': {'decision': 'good', 'cards': {}},
          'head': {'decision': 'good', 'cards': {}},
          'right': {'decision': 'bad', 'cards': {'red': true}},
        },
      },
      'pone': {'_id': 'pone', 'name': '1', 'currentAttemptId': 'a1s-lone', 'clockState': 'started', 'clockTimerLength': 60000, 'barAndCollarsWeight': 25},
      'rleft': {'_id': 'rleft', 'platformId': 'pone', 'position': 'left', 'decision': 'good', 'cards': {}},
      'eentry': {'_id': 'eentry', 'description': 'Saturday November 21st\nSession 1\nLifting Begins - 9:00am'},
      'crecords': {
        '_id': 'crecords',
        'data': {
          'MALE': {
            'RAW': {
              'tested': {
                'O': {
                  '93': {
                    'FP': {
                      'T': {'W': 900},
                    },
                  },
                },
              },
            },
          },
        },
      },
    };

const _hostileValues = <Object?>[
  null,
  0,
  -1,
  1e308,
  double.nan,
  true,
  <Object?>[],
  <Object?>[1, 'x', null],
  <String, Object?>{},
  <String, Object?>{'a': 1},
  '',
  '\u202Egnp.exe',
  'not-a-number',
];

void main() {
  test('the sample meet maps', () {
    final m = LiftingCastMapper.map('mhost', _meet());
    expect(m.lifters['lone']!.name, 'Alex Example');
    expect(m.lifters['lone']!.attempt(Lift.squat, 1)!.isGood, isTrue);
  });

  test('no field of any document, of any type, stops a meet from loading', () {
    final failures = <String>[];
    var tried = 0;
    for (final docId in _meet().keys) {
      for (final field in _meet()[docId]!.keys) {
        for (final value in _hostileValues) {
          final docs = _meet();
          docs[docId]![field] = value;
          tried++;
          try {
            final m = LiftingCastMapper.map('mhost', docs);
            // Whatever else, the platform still comes through (unless its
            // own id was the broken field: then it is rightly skipped).
            if (!(docId == 'pone' && field == '_id')) expect(m.platforms, isNotEmpty);
          } catch (e) {
            failures.add('$docId.$field = ${'$value'.length > 20 ? '${'$value'.substring(0, 20)}…' : value}: ${e.runtimeType}');
          }
        }
      }
    }
    expect(failures, isEmpty, reason: '${failures.length} of $tried hostile documents broke the meet:\n${failures.take(25).join('\n')}');
  });

  test('a whole document of the wrong shape is skipped, not fatal', () {
    for (final docId in _meet().keys) {
      final docs = _meet();
      docs[docId] = {'_id': 42, 'weird': <Object?>[1, 2]};
      expect(() => LiftingCastMapper.map('mhost', docs), returnsNormally, reason: docId);
    }
  });

  test('hidden text-direction and control characters are removed, and long text is cut', () {
    final docs = _meet();
    docs['lone']!['name'] = 'Alex\u202E\u200F Ex\u0000ample\u2066';
    docs['lone']!['team'] = 'T' * 5000;
    docs['mhost']!['name'] = 'Hostile\u202D Open';
    final m = LiftingCastMapper.map('mhost', docs);
    final l = m.lifters['lone']!;
    expect(l.name, 'Alex Example');
    expect(l.team.length, lessThanOrEqualTo(120));
    expect(m.name, 'Hostile Open');
  });

  test('pasted or fetched rosters are cleaned the same way', () {
    final entries = RosterParser.parse('Sam\u202E Lee, 93, M\nJo Doe\u2067, 84, F');
    expect(entries.map((e) => e.name), ['Sam Lee', 'Jo Doe']);
  });
}
