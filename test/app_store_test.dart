import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liftwatch/data/roster_scout.dart';
import 'package:liftwatch/lockscreen/widget_bridge.dart';
import 'package:liftwatch/models/card_rules.dart';
import 'package:liftwatch/models/meet_models.dart';
import 'package:liftwatch/state/account.dart';
import 'package:liftwatch/state/meet_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Checks that keep LiftWatch inside Apple's App Review rules.
class _Provider implements SignInProvider {
  _Provider(this.method);
  @override
  final SignInMethod method;
  @override
  bool get available => true;
  int revokes = 0;
  @override
  Future<AppUser> signIn() async => AppUser(id: 'u1', method: method, name: 'Sam', email: 'sam@example.com');
  @override
  Future<void> signOut() async {}
  @override
  Future<void> revoke() async => revokes++;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('account deletion (Guideline 5.1.1(v))', () {
    test('deletes the account and everything saved under it, keeps signed-out lists, revokes access', () async {
      SharedPreferences.setMockInitialValues({'watch.m1': ['a'], 'settings.theme': 'dark'});
      final prefs = await SharedPreferences.getInstance();
      final google = _Provider(SignInMethod.google);
      final account = AccountController(prefs: prefs, providers: {SignInMethod.google: google, SignInMethod.apple: _Provider(SignInMethod.apple)});
      await account.signIn(SignInMethod.google);
      final mine = account.storagePrefix;
      await prefs.setStringList('${mine}watch.m1', ['b']);
      await prefs.setString('${mine}primary.m1', 'b');

      await account.deleteAccount();
      expect(account.signedIn, isFalse);
      expect(prefs.getString(AccountController.storageKey), isNull);
      expect(prefs.getKeys().where((k) => k.startsWith(mine)), isEmpty);
      expect(prefs.getStringList('watch.m1'), ['a']); // the phone's own list
      expect(prefs.getString('settings.theme'), 'dark');
      expect(google.revokes, 1);

      final reopened = AccountController(prefs: prefs, providers: {SignInMethod.google: google});
      await reopened.load();
      expect(reopened.signedIn, isFalse);
    });
  });

  group('no permission prompts or controls without a purpose (Guidelines 2.1, 5.1.1)', () {
    late List<MethodCall> notificationCalls;
    setUp(() {
      notificationCalls = [];
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(const MethodChannel('dexterous.com/flutter/local_notifications'), (call) async {
        notificationCalls.add(call);
        return null;
      });
      messenger.setMockMethodCallHandler(const MethodChannel('liftwatch/live_activity'), (call) async {
        return call.method == 'supported' ? false : null;
      });
    });
    tearDown(() => debugDefaultTargetPlatformOverride = null);

    test('on iPhone without the widget extension: no notification prompt and no lock-screen controls', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final c = MeetController(prefs, RosterScout(prefs: prefs, lookup: (_) async => const []));
      await LockScreenBridge(c).init();
      expect(c.lockScreenAvailable, isFalse);
      expect(notificationCalls, isEmpty);
      c.dispose();
    });
  });

  group('card reasons are official only where the federation uses IPF cards', () {
    test('IPF-rules federations get the rule, others get it labelled', () {
      for (final f in ['USAPL', 'Powerlifting America', 'IPF', 'USA Powerlifting']) {
        expect(CardRules.reasonIn(f, Lift.squat, CardColor.red), 'Depth', reason: f);
      }
      for (final f in ['USPA', 'WRPF', 'SPF', '']) {
        expect(CardRules.reasonIn(f, Lift.squat, CardColor.red), 'Depth (IPF meaning)', reason: f);
      }
    });
  });

  group('iOS submission files', () {
    test('privacy manifest: no tracking, nothing collected, UserDefaults reasons, bundled in the app', () {
      final manifest = File('ios/Runner/PrivacyInfo.xcprivacy').readAsStringSync();
      expect(manifest, contains('<key>NSPrivacyTracking</key>\n\t<false/>'));
      expect(manifest, contains('NSPrivacyAccessedAPICategoryUserDefaults'));
      expect(manifest, contains('CA92.1'));
      expect(manifest, contains('1C8F.1'));
      final project = File('ios/Runner.xcodeproj/project.pbxproj').readAsStringSync();
      expect(project, contains('PrivacyInfo.xcprivacy in Resources */,'));
    });

    test('export compliance is declared', () {
      final plist = File('ios/Runner/Info.plist').readAsStringSync();
      expect(plist, contains('<key>ITSAppUsesNonExemptEncryption</key>\n\t<false/>'));
    });

    test('the App Store icon is ours and has no alpha channel', () {
      final png = File('ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-1024x1024@1x.png').readAsBytesSync();
      expect(png.sublist(16, 24), [0, 0, 4, 0, 0, 0, 4, 0]); // 1024 x 1024
      expect(png[25], 2, reason: 'colour type 2 = RGB, no alpha (ITMS-90717)');
    });
  });
}
