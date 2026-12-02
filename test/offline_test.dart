import 'dart:async';
import 'dart:convert';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:liftwatch/data/liftingcast_client.dart';
import 'package:liftwatch/data/roster_scout.dart';
import 'package:liftwatch/models/meet_models.dart';
import 'package:liftwatch/state/meet_controller.dart';
import 'package:liftwatch/state/meet_feed.dart';
import 'package:liftwatch/state/network_status.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A LiftingCast meet that moves on by itself, and can be cut off as if the
/// phone went into airplane mode.
class FakeMeet {
  FakeMeet() {
    for (final d in [
      {'_id': 'mo', '_rev': '1-a', 'name': 'Offline Test', 'units': 'KG'},
      {'_id': 'lo', '_rev': '1-a', 'name': 'Olive O', 'gender': 'FEMALE', 'platformId': 'po'},
      {'_id': 'po', '_rev': '1-a', 'name': '1'},
      _attempt(1, 1, null),
      _attempt(2, 1, null),
      _attempt(3, 1, null),
    ]) {
      docs[d['_id']! as String] = d;
    }
  }

  final docs = <String, Map<String, Object?>>{};
  final changes = <(int, Map<String, Object?>)>[];
  int seq = 7;
  bool reachable = true;

  /// The `since` of every one-second check, in order.
  final quickSince = <String>[];

  static Map<String, Object?> _attempt(int n, int rev, String? result) => {
        '_id': 'a${n}s-lo',
        '_rev': '$rev-x',
        'lifterId': 'lo',
        'liftName': 'squat',
        'attemptNumber': '$n',
        'weight': 100 + 5 * n,
        'result': ?result,
      };

  /// The judges' lights for attempt [n].
  void judge(int n, String result) {
    final doc = _attempt(n, 2, result);
    docs[doc['_id']! as String] = doc;
    changes.add((++seq, doc));
  }

  late final client = LiftingCastClient(
    couchUrl: 'https://couch.test',
    client: MockClient((r) async {
      if (!reachable) throw http.ClientException('Failed host lookup: couch.test');
      if (!r.url.path.endsWith('/_changes')) {
        return http.Response(
          jsonEncode({
            'update_seq': '$seq',
            'rows': [for (final d in docs.values) {'id': d['_id'], 'doc': d}],
          }),
          200,
        );
      }
      if (r.url.queryParameters['feed'] == 'longpoll') {
        await Future<void>.delayed(const Duration(milliseconds: 30));
        if (!reachable) throw http.ClientException('Connection closed');
        return http.Response(jsonEncode({'results': [], 'last_seq': '$seq'}), 200);
      }
      final since = r.url.queryParameters['since']!;
      quickSince.add(since);
      final after = int.parse(since);
      return http.Response(
        jsonEncode({
          'results': [
            for (final (s, doc) in changes)
              if (s > after) {'id': doc['_id'], 'doc': doc},
          ],
          'last_seq': '$seq',
        }),
        200,
      );
    }),
  );
}

Future<void> _wait([int ms = 150]) => Future<void>.delayed(Duration(milliseconds: ms));

void main() {
  group('NetworkStatus', () {
    test('starts offline in airplane mode and reports each change once', () async {
      final changes = StreamController<List<ConnectivityResult>>();
      var now = DateTime(2026, 3, 14, 10);
      final n = NetworkStatus(
        changes: changes.stream,
        check: () async => [ConnectivityResult.none],
        clock: () => now,
      );
      final seen = <bool>[];
      n.transitions.listen(seen.add);
      await n.start();
      expect(n.online, isFalse);
      expect(n.offlineSince, DateTime(2026, 3, 14, 10));

      now = DateTime(2026, 3, 14, 10, 5);
      changes.add([ConnectivityResult.wifi]);
      changes.add([ConnectivityResult.wifi, ConnectivityResult.mobile]); // still online
      await _wait(10);
      expect(n.online, isTrue);
      expect(n.offlineSince, isNull);

      changes.add([ConnectivityResult.none]);
      await _wait(10);
      expect(n.online, isFalse);
      expect(n.offlineSince, DateTime(2026, 3, 14, 10, 5));
      expect(seen, [false, true, false]);
      await changes.close();
      n.dispose();
    });

    test('assumes online when the platform cannot say', () async {
      final n = NetworkStatus(
        changes: const Stream.empty(),
        check: () async => throw UnsupportedError('no plugin'),
      );
      await n.start();
      expect(n.online, isTrue);
      n.dispose();
    });
  });

  group('the live feed in airplane mode', () {
    test('stops asking while paused and resumes from the last update it saw', () async {
      final meet = FakeMeet();
      final feed = LiftingCastFeed('mo', client: meet.client, checkEvery: const Duration(hours: 1), quickEvery: const Duration(milliseconds: 20));
      await feed.start();
      await _wait(80);
      expect(feed.status, 'Live');
      expect(meet.quickSince, isNotEmpty);
      expect(meet.quickSince.toSet(), {'7'});

      // Airplane mode on: the meet carries on without us.
      meet.reachable = false;
      feed.pause();
      expect(feed.status, 'Offline');
      final asked = meet.quickSince.length;
      meet.judge(1, 'good');
      meet.judge(2, 'bad');
      await _wait(200);
      expect(meet.quickSince.length, asked, reason: 'no requests while offline');
      expect(feed.status, 'Offline', reason: 'a failed request in flight does not say "Reconnecting"');
      expect(feed.current!.lifter('lo')!.attempt(Lift.squat, 1)!.done, isFalse);

      // Back on: the first check asks for everything since the last update seen.
      meet.reachable = true;
      await feed.resume();
      expect(meet.quickSince[asked], '7');
      final lo = feed.current!.lifter('lo')!;
      expect(lo.attempt(Lift.squat, 1)!.isGood, isTrue);
      expect(lo.attempt(Lift.squat, 2)!.done, isTrue);
      expect(lo.attempt(Lift.squat, 2)!.isGood, isFalse);
      expect(lo.attempt(Lift.squat, 3)!.done, isFalse);
      expect(feed.status, 'Live');
      await _wait(60);
      expect(meet.quickSince.last, '9', reason: 'then only what is newer');
      feed.dispose();
    });
  });

  group('MeetController offline', () {
    late SharedPreferences prefs;
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
    });

    MeetController controller() => MeetController(prefs, RosterScout(prefs: prefs, lookup: (_) async => const []));

    test('says so, then catches up with one summary instead of a toast per result', () async {
      final meet = FakeMeet();
      final c = controller();
      final network = NetworkStatus(changes: const Stream.empty(), check: () async => [ConnectivityResult.wifi]);
      await network.start();
      c.attachNetwork(network);
      final notices = <ConnectionNotice>[];
      final results = <AttemptResultEvent>[];
      c.notices.listen(notices.add);
      c.events.listen((e) {
        if (e is AttemptResultEvent) results.add(e);
      });
      await c.openFeed(
        LiftingCastFeed('mo', client: meet.client, checkEvery: const Duration(hours: 1), quickEvery: const Duration(milliseconds: 20)),
        'mo',
      );
      expect(c.meet, isNotNull);
      expect(c.error, isNull);

      meet.reachable = false;
      network.set(false);
      await _wait(20);
      expect(c.offline, isTrue);
      expect(c.status, 'Offline');
      expect(notices.single.online, isFalse);

      meet.judge(1, 'good');
      meet.judge(2, 'bad');
      await _wait(150);
      expect(c.meet!.lifter('lo')!.attempt(Lift.squat, 1)!.done, isFalse);

      meet.reachable = true;
      network.set(true);
      await _wait(600);
      expect(c.offline, isFalse);
      expect(c.status, 'Live');
      final back = notices.last;
      expect(back.online, isTrue);
      expect(back.caughtUp, 2);
      expect(results, isEmpty, reason: 'one summary, not a toast per result');
      final lo = c.meet!.lifter('lo')!;
      expect(lo.attempt(Lift.squat, 1)!.isGood, isTrue);
      expect(lo.attempt(Lift.squat, 2)!.done && !lo.attempt(Lift.squat, 2)!.isGood, isTrue);

      // Live again: the next result is a normal event.
      meet.judge(3, 'good');
      await _wait(150);
      expect(results, hasLength(1));
      c.dispose();
      network.dispose();
    });

    test('opening a live meet in airplane mode explains what to do', () async {
      final meet = FakeMeet()..reachable = false;
      final c = controller();
      final network = NetworkStatus(changes: const Stream.empty(), check: () async => [ConnectivityResult.none]);
      await network.start();
      c.attachNetwork(network);
      await c.openFeed(LiftingCastFeed('mo', client: meet.client), 'mo');
      expect(c.meet, isNull);
      expect(c.loading, isFalse);
      expect(c.error, contains('airplane mode'));
      expect(meet.quickSince, isEmpty);
      c.dispose();
      network.dispose();
    });

    test('a network error reads as words, not an exception', () {
      expect(friendlyError(http.ClientException('Failed host lookup: couch.test')), isNot(contains('ClientException')));
      expect(friendlyError(TimeoutException('slow')), isNot(contains('TimeoutException')));
    });
  });
}
