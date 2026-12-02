import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liftwatch/data/demo_meet.dart';
import 'package:liftwatch/data/roster_scout.dart';
import 'package:liftwatch/l10n/l10n.dart';
import 'package:liftwatch/l10n/translations.g.dart';
import 'package:liftwatch/state/meet_controller.dart';
import 'package:liftwatch/ui/app.dart';
import 'package:liftwatch/ui/format.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Every English key the code looks up with a literal: tr('…') and
/// trn(n, '…', '…'), plus the `// l10n: keys` lists. (tool/l10n.py does the
/// same, more thoroughly; this keeps the test free of Python.)
Set<String> keysInCode() {
  String unescape(String s) => s
      .replaceAllMapped(RegExp(r'\\(.)'), (m) => switch (m[1]) { 'n' => '\n', 't' => '\t', final c => c! });
  const lit = r"'((?:[^'\\\n]|\\.)*)'";
  final trCall = RegExp(r'(?<![\w.])tr\(\s*' + lit + r'\s*[,)]');
  final trnCall = RegExp(r'(?<![\w.])trn\([^,]+,\s*' + lit + r',\s*' + lit);
  final keys = <String>{};
  for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
    if (!f.path.endsWith('.dart') || f.path.endsWith('.g.dart')) continue;
    final raw = f.readAsStringSync();
    // Code only: examples in comments are not lookups.
    final src = raw.split('\n').where((l) => !l.trimLeft().startsWith('//')).join('\n');
    for (final m in trCall.allMatches(src)) {
      if (!m[1]!.contains(r'$')) keys.add(unescape(m[1]!));
    }
    for (final m in trnCall.allMatches(src)) {
      keys
        ..add(unescape(m[1]!))
        ..add(unescape(m[2]!));
    }
    final marker = raw.indexOf('// l10n: keys');
    if (marker >= 0) {
      final list = raw.indexOf('];', marker);
      final map = raw.indexOf('};', marker);
      final end = list >= 0 && (map < 0 || list < map) ? list : map;
      for (final m in RegExp(lit).allMatches(raw.substring(marker, end))) {
        keys.add(unescape(m[1]!));
      }
    }
  }
  return keys;
}

Set<String> slots(String s) => RegExp(r'\{\d+\}').allMatches(s).map((m) => m[0]!).toSet();

void main() {
  tearDown(() => L.use(const Locale('en')));

  test('every language has every piece of text, with the same placeholders', () {
    final keys = keysInCode();
    expect(keys.length, greaterThan(500));
    expect(keys, containsAll(['Squat', 'Good lift {0}–{1}', 'Depth: hip crease not below the top of the knee', 'Live']));
    for (final (lang, _) in appLanguages.skip(1)) {
      final table = translations[lang]!;
      final missing = keys.where((k) => !table.containsKey(k)).toList();
      expect(missing, isEmpty, reason: '$lang is missing ${missing.take(5)}');
      for (final k in keys) {
        expect(slots(table[k]!), slots(k), reason: '$lang: "$k" → "${table[k]}"');
        expect(table[k]!.trim(), isNotEmpty, reason: '$lang: "$k"');
      }
    }
  });

  test('looks text up, fills placeholders and falls back to English', () {
    expect(tr('Squat'), 'Squat');
    L.use(const Locale('de'));
    expect(tr('Squat'), 'Kniebeuge');
    expect(tr('Good lift {0}–{1}', [3, 0]), 'Gültig 3–0');
    expect(trn(1, '{0} missed update fixed', '{0} missed updates fixed'), '1 verpasste Aktualisierung behoben');
    expect(trn(4, '{0} missed update fixed', '{0} missed updates fixed'), '4 verpasste Aktualisierungen behoben');
    expect(tr('Not a key {0}', ['x']), 'Not a key x');
    L.use(const Locale('ja'));
    expect(tr('Live'), 'ライブ');
    L.use(const Locale('zz'));
    expect(L.lang, 'en');
    expect(tr('Squat'), 'Squat');
  });

  test("the phone's language is used when it is one of ours", () {
    final supported = supportedAppLocales;
    expect(L.resolve(const [Locale('fr', 'CA'), Locale('en')], supported), const Locale('fr'));
    expect(L.resolve(const [Locale('ko'), Locale('es', 'MX')], supported), const Locale('es'));
    expect(L.resolve(const [Locale('ko')], supported), const Locale('en'));
    expect(L.resolve(null, supported), const Locale('en'));
  });

  test('numbers and dates follow the language', () {
    expect(fmtNum(182.5), '182.5');
    L.use(const Locale('de'));
    expect(fmtNum(182.5), '182,5');
    expect(fmtNum(180), '180');
    expect(fmtDate(DateTime(2026, 11, 14), 'MMMd'), '14. Nov.');
    L.use(const Locale('fr'));
    expect(fmtDate(DateTime(2026, 11, 14), 'MMMEd'), contains('nov.'));
    L.use(const Locale('ja'));
    expect(fmtDate(DateTime(2026, 11, 14), 'MMMd'), '11月14日');
  });

  group('the app in another language', () {
    late MeetController c;
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      c = MeetController(prefs, RosterScout(prefs: prefs, lookup: (_) async => const []));
      final sim = DemoMeetSimulator();
      c.meet = sim.state;
      sim.dispose();
    });
    tearDown(() => c.dispose());

    testWidgets('Arabic lays out right to left with Arabic tabs', (tester) async {
      c.settings.locale = const Locale('ar');
      await tester.pumpWidget(LiftWatchApp(controller: c));
      await tester.pump(const Duration(milliseconds: 300));
      expect(Directionality.of(tester.element(find.byType(AppShell))), TextDirection.rtl);
      expect(find.text('ترتيب الرفع', skipOffstage: false), findsWidgets);
      expect(find.text('Lifting order', skipOffstage: false), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('changing the language in Settings redraws everything at once', (tester) async {
      await tester.pumpWidget(LiftWatchApp(controller: c));
      await tester.pump(const Duration(milliseconds: 300));
      // The Order tab sits behind Live: look off screen too.
      expect(find.text('Lifting order', skipOffstage: false), findsWidgets);
      await c.settings.setLocale(const Locale('de'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Hebereihenfolge', skipOffstage: false), findsWidgets);
      expect(find.text('Lifting order', skipOffstage: false), findsNothing);
      expect(Directionality.of(tester.element(find.byType(AppShell))), TextDirection.ltr);
      await c.settings.setLocale(null);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Lifting order', skipOffstage: false), findsWidgets);
      await tester.pumpWidget(const SizedBox());
    });
  });
}
