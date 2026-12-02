import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liftwatch/data/demo_meet.dart';
import 'package:liftwatch/data/liftingcast_client.dart';
import 'package:liftwatch/data/meet_directory.dart';
import 'package:liftwatch/data/roster_scout.dart';
import 'package:liftwatch/l10n/l10n.dart';
import 'package:liftwatch/models/meet_models.dart';
import 'package:liftwatch/state/meet_controller.dart';
import 'package:liftwatch/state/network_status.dart';
import 'package:liftwatch/ui/app.dart';
import 'package:liftwatch/ui/compare_sheet.dart';
import 'package:liftwatch/ui/lifter_sheet.dart';
import 'package:liftwatch/ui/meet_picker_screen.dart';
import 'package:liftwatch/ui/roster_sheet.dart';
import 'package:liftwatch/ui/settings_sheet.dart';
import 'package:liftwatch/ui/theme.dart';
import 'package:liftwatch/ui/verification_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A screen to lay the app out on: logical size in points, and a vertical
/// fold where the device reports one (book-style foldables, unfolded).
class Device {
  const Device(this.name, this.width, this.height, {this.hingeAt});
  final String name;
  final double width;
  final double height;
  final double? hingeAt;
  bool get phone => width < 600 || height < 600;
}

const devices = [
  // iPhone
  Device('iPhone SE (1st gen)', 320, 568),
  Device('iPhone SE', 375, 667),
  Device('iPhone 13 mini', 375, 812),
  Device('iPhone 17', 402, 874),
  Device('iPhone 17 Pro Max', 440, 956),
  Device('iPhone landscape', 874, 402),
  // iPhone Duo (Apple's foldable): 5.4" outer, 7.6" inner
  Device('iPhone Duo folded', 466, 678),
  Device('iPhone Duo open', 626, 890),
  Device('iPhone Duo open, landscape', 890, 626),
  // Other phones and foldables
  Device('Small phone', 360, 640),
  Device('Pixel 9', 412, 923),
  Device('Galaxy Z Fold cover', 344, 882),
  Device('Galaxy Z Fold open', 712, 832, hingeAt: 356),
  Device('Pixel Fold open', 841, 701, hingeAt: 420.5),
  // Tablets
  Device('iPad mini', 744, 1133),
  Device('iPad 11"', 820, 1180),
  Device('iPad Pro 13" landscape', 1376, 1032),
  Device('Tablet 10"', 800, 1280),
];

Future<MeetController> _controller({required bool dark, String? lang}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final c = MeetController(prefs, RosterScout(prefs: prefs, lookup: (_) async => const []));
  c.settings.themeMode = dark ? ThemeMode.dark : ThemeMode.light;
  c.settings.locale = lang == null ? null : Locale(lang);
  final sim = DemoMeetSimulator();
  final demo = sim.state;
  sim.dispose();
  // The demo meet, plus a second session (a later-session badge) and a
  // second platform.
  final extra = {
    for (final l in demo.lifters.values.take(4))
      'late-${l.id}': Lifter(
        id: 'late-${l.id}',
        name: '${l.name} Montgomery-Vasquez',
        gender: l.gender,
        team: l.team,
        weightClass: l.weightClass,
        session: 2,
        flight: 'A',
        platformId: l.platformId,
        attempts: {Lift.squat: [Attempt(lift: Lift.squat, number: 1, weight: (l.attempt(Lift.squat, 1)?.weight ?? 150) + 10)]},
      ),
  };
  c.meet = demo.copyWith(lifters: {...demo.lifters, ...extra});
  c.watched = {DemoMeetSimulator.myLifterId, ...DemoMeetSimulator.rivalIds, extra.keys.first};
  c.primaryId = DemoMeetSimulator.myLifterId;
  // A meet split into days and raw / equipped: the switch in every header.
  c.parts = const [MeetPart(day: 1, equipment: 'Raw'), MeetPart(day: 1, equipment: 'Equipped'), MeetPart(day: 2)];
  c.part = c.parts.first;
  return c;
}

void _setDevice(WidgetTester tester, Device d, {double text = 1.0}) {
  tester.view.physicalSize = Size(d.width * 3, d.height * 3);
  tester.view.devicePixelRatio = 3;
  tester.view.padding = const FakeViewPadding(top: 47 * 3, bottom: 34 * 3);
  tester.view.displayFeatures = [
    if (d.hingeAt != null)
      DisplayFeature(
        bounds: Rect.fromLTWH(d.hingeAt! * 3, 0, 0, d.height * 3),
        type: DisplayFeatureType.fold,
        state: DisplayFeatureState.postureFlat,
      ),
  ];
  tester.platformDispatcher.textScaleFactorTestValue = text;
}

void _reset(WidgetTester tester) {
  tester.view.reset();
  tester.platformDispatcher.clearTextScaleFactorTestValue();
  LW.dark = true;
  L.use(const Locale('en'));
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

void main() {
  for (final dark in [false, true]) {
    for (final d in devices) {
      for (final text in d.phone ? [1.0, 1.3] : [1.0]) {
        final label = '${d.name} ${d.width.toInt()}×${d.height.toInt()} · ${dark ? 'dark' : 'light'} · text ×$text';
        testWidgets('every tab lays out: $label', (tester) async {
          _setDevice(tester, d, text: text);
          addTearDown(() => _reset(tester));
          final c = await _controller(dark: dark);
          await tester.pumpWidget(LiftWatchApp(controller: c));
          await _settle(tester);
          // IndexedStack lays out every tab, so one pump checks all six.
          expect(tester.takeException(), isNull, reason: label);
          expect(LW.dark, dark);
          await tester.pumpWidget(const SizedBox());
          await _settle(tester);
          c.dispose();
        });
      }
    }
  }

  // Long words (German, French), right to left (Arabic) and CJK (Japanese)
  // on the narrowest phones, the folds, landscape and iPad.
  const tight = [
    Device('iPhone SE (1st gen)', 320, 568),
    Device('Galaxy Z Fold cover', 344, 882),
    Device('iPhone 17', 402, 874),
    Device('iPhone Duo folded', 466, 678),
    Device('iPhone landscape', 874, 402),
    Device('Pixel Fold open', 841, 701, hingeAt: 420.5),
    Device('iPad mini', 744, 1133),
  ];
  for (final lang in ['de', 'fr', 'ar', 'ja']) {
    for (final d in tight) {
      for (final text in d.phone ? [1.0, 1.3] : [1.0]) {
        final label = '${d.name} · $lang · text ×$text';
        testWidgets('every tab lays out in another language: $label', (tester) async {
          _setDevice(tester, d, text: text);
          addTearDown(() => _reset(tester));
          final c = await _controller(dark: true, lang: lang);
          await tester.pumpWidget(LiftWatchApp(controller: c));
          await _settle(tester);
          expect(tester.takeException(), isNull, reason: label);
          expect(L.lang, lang);
          await tester.pumpWidget(const SizedBox());
          await _settle(tester);
          c.dispose();
        });
      }
    }
  }

  for (final (d, lang) in const [
    (Device('iPhone SE (1st gen)', 320, 568), null),
    (Device('iPhone 17', 402, 874), null),
    (Device('iPad 11"', 820, 1180), null),
    (Device('iPhone SE (1st gen)', 320, 568), 'de'),
    (Device('iPhone SE (1st gen)', 320, 568), 'ar'),
  ]) {
    for (final dark in [false, true]) {
      final label = '${d.name} · ${dark ? 'dark' : 'light'} · ${lang ?? 'en'}';
      testWidgets('sheets and the start screen fit: $label', (tester) async {
        _setDevice(tester, d);
        addTearDown(() => _reset(tester));
        final c = await _controller(dark: dark, lang: lang);
        final network = NetworkStatus(changes: const Stream.empty(), check: () async => const []);
        c.attachNetwork(network);
        await tester.pumpWidget(LiftWatchApp(controller: c));
        await _settle(tester);
        final ctx = tester.element(find.byType(AppShell));
        final me = c.meet!.lifter(DemoMeetSimulator.myLifterId)!;
        for (final open in <(String, void Function())>[
          ('lifter', () => showLifterSheet(ctx, c, me)),
          ('compare', () => showCompareSheet(ctx, meId: me.id, themId: DemoMeetSimulator.rivalIds.first)),
          ('roster', () => showRosterSheet(ctx)),
          ('verification', () => showVerificationSheet(ctx)),
          ('settings', () => showSettingsSheet(ctx)),
        ]) {
          open.$2();
          await _settle(tester);
          expect(tester.takeException(), isNull, reason: '$label · ${open.$1}');
          Navigator.of(ctx).pop();
          await _settle(tester);
        }
        // Offline: the banner and the error toast.
        network.set(false);
        await _settle(tester);
        expect(find.textContaining(tr("You're offline. Live results are paused and will catch up from here when you're back.").substring(0, 8)), findsWidgets);
        expect(tester.takeException(), isNull, reason: '$label · offline');
        network.set(true);
        await _settle(tester);
        // The start screen.
        c.closeMeet();
        await tester.pumpWidget(LiftWatchApp(controller: c));
        final directory = MeetDirectory(
          fetch: () async => [LcMeetSummary(id: 'm1', name: 'A Very Long Collegiate Championship Name Day 1', date: DateTime.now())],
        );
        await tester.pumpWidget(MeetScope(
          controller: c,
          child: MaterialApp(
            theme: LW.theme(dark ? Brightness.dark : Brightness.light),
            locale: lang == null ? null : Locale(lang),
            supportedLocales: supportedAppLocales,
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            builder: (context, child) => AppFrame(child: child!),
            home: MeetPickerScreen(directory: directory),
          ),
        ));
        await _settle(tester);
        expect(tester.takeException(), isNull, reason: '$label · start screen');
        await tester.pumpWidget(const SizedBox());
        directory.dispose();
        // Let the offline / back-online toasts time out.
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(seconds: 1));
        }
        network.dispose();
        c.dispose();
      });
    }
  }
}
