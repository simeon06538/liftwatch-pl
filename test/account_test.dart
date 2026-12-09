import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liftwatch/data/demo_meet.dart';
import 'package:liftwatch/data/roster_scout.dart';
import 'package:liftwatch/state/account.dart';
import 'package:liftwatch/state/meet_controller.dart';
import 'package:liftwatch/state/meet_feed.dart';
import 'package:liftwatch/ui/app.dart';
import 'package:liftwatch/ui/settings_sheet.dart';
import 'package:liftwatch/ui/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A sign-in provider that answers with whatever the test queued.
class FakeProvider implements SignInProvider {
  FakeProvider(this.method, {this.available = true});

  @override
  final SignInMethod method;
  @override
  final bool available;
  final answers = <Object>[];
  int signOuts = 0;

  @override
  Future<AppUser> signIn() async {
    final a = answers.removeAt(0);
    if (a is AppUser) return a;
    throw a;
  }

  @override
  Future<void> signOut() async => signOuts++;
  int revokes = 0;

  @override
  Future<void> revoke() async => revokes++;
}

void main() {
  late SharedPreferences prefs;
  late FakeProvider apple;
  late FakeProvider google;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    apple = FakeProvider(SignInMethod.apple);
    google = FakeProvider(SignInMethod.google);
  });

  AccountController account() =>
      AccountController(prefs: prefs, providers: {SignInMethod.apple: apple, SignInMethod.google: google});

  group('AccountController', () {
    test('signs in with Google and is remembered on the next launch', () async {
      google.answers.add(const AppUser(id: 'g-1', method: SignInMethod.google, name: 'Sam Lee', email: 'sam@example.com'));
      final a = account();
      await a.load();
      expect(a.signedIn, isFalse);
      expect(await a.signIn(SignInMethod.google), isTrue);
      expect(a.user!.displayName, 'Sam Lee');
      expect(a.busy, isNull);

      final next = account();
      await next.load();
      expect(next.user!.id, 'g-1');
      expect(next.user!.method, SignInMethod.google);
    });

    test('Apple shares the name only the first time: it is kept', () async {
      apple.answers
        ..add(const AppUser(id: 'a-1', method: SignInMethod.apple, name: 'Riley Park', email: 'r@privaterelay.appleid.com'))
        ..add(const AppUser(id: 'a-1', method: SignInMethod.apple));
      final a = account();
      await a.signIn(SignInMethod.apple);
      await a.signIn(SignInMethod.apple);
      expect(a.user!.name, 'Riley Park');
      expect(a.user!.email, 'r@privaterelay.appleid.com');
    });

    test('closing the sign-in sheet is not an error; a failure says why', () async {
      apple.answers
        ..add(SignInFailure('Sign-in cancelled.', cancelled: true))
        ..add(SignInFailure('Sign in with Apple failed: network'));
      final a = account();
      expect(await a.signIn(SignInMethod.apple), isFalse);
      expect(a.error, isNull);
      expect(await a.signIn(SignInMethod.apple), isFalse);
      expect(a.error, contains('network'));
      expect(a.signedIn, isFalse);
    });

    test('signing out forgets the account here and tells the provider', () async {
      google.answers.add(const AppUser(id: 'g-2', method: SignInMethod.google));
      final a = account();
      await a.signIn(SignInMethod.google);
      await a.signOut();
      expect(a.signedIn, isFalse);
      expect(google.signOuts, 1);
      expect(prefs.getString(AccountController.storageKey), isNull);
    });

    test('offers only the ways that work in this build, Apple first', () {
      final a = AccountController(prefs: prefs, providers: {
        SignInMethod.google: google,
        SignInMethod.apple: FakeProvider(SignInMethod.apple, available: false),
      });
      expect(a.methods, [SignInMethod.google]);
      expect(account().methods, [SignInMethod.apple, SignInMethod.google]);
    });
  });

  test('watch lists are kept per account; signing out brings back the device list', () async {
    final c = MeetController(prefs, RosterScout(prefs: prefs, lookup: (_) async => const []));
    c.account = account();
    await c.init();
    await c.openFeed(DemoFeed(), 'demo');
    final me = DemoMeetSimulator.myLifterId;
    final rival = DemoMeetSimulator.rivalIds.first;
    c.watched = {};
    c.toggleWatch(me);
    expect(c.watched, {me});

    // Signing in starts from the device's list...
    apple.answers.add(const AppUser(id: 'a-9', method: SignInMethod.apple, name: 'Coach'));
    await c.account.signIn(SignInMethod.apple);
    expect(c.watched, {me});
    // ...and changes stay with the account.
    c.toggleWatch(rival);
    expect(c.watched, {me, rival});

    await c.account.signOut();
    expect(c.watched, {me});

    apple.answers.add(const AppUser(id: 'a-9', method: SignInMethod.apple));
    await c.account.signIn(SignInMethod.apple);
    expect(c.watched, {me, rival});
    c.dispose();
  });

  for (final available in [true, false]) {
    testWidgets('the account panel shows ${available ? 'both buttons' : 'no dead buttons'}', (tester) async {
      final a = AccountController(prefs: prefs, providers: {
        SignInMethod.apple: FakeProvider(SignInMethod.apple, available: available),
        SignInMethod.google: FakeProvider(SignInMethod.google, available: available),
      });
      final c = MeetController(prefs, RosterScout(prefs: prefs, lookup: (_) async => const []))..account = a;
      await tester.pumpWidget(MeetScope(
        controller: c,
        child: MaterialApp(theme: LW.theme(), home: const Scaffold(body: SettingsSheet())),
      ));
      await tester.pump();
      expect(find.text('Sign in with Google'), available ? findsOneWidget : findsNothing);
      expect(find.text('Sign in with Apple'), available ? findsOneWidget : findsNothing);
      expect(find.textContaining("isn't set up in this build"), available ? findsNothing : findsOneWidget);
      c.dispose();
    });
  }
}
