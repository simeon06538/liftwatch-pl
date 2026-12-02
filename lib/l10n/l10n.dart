import 'package:flutter/widgets.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';

import 'translations.g.dart';

/// The languages LiftWatch is written in, each named in its own language.
const appLanguages = [
  ('en', 'English'),
  ('es', 'Español'),
  ('fr', 'Français'),
  ('de', 'Deutsch'),
  ('pt', 'Português'),
  ('ja', '日本語'),
  ('ar', 'العربية'),
];

/// Locales handed to MaterialApp (the platform widgets, date pickers and
/// text direction follow them).
final supportedAppLocales = [for (final (tag, _) in appLanguages) Locale(tag)];

/// The language the app is showing.
///
/// Text is looked up by its English wording: `tr('Good lift')`. A missing
/// translation shows the English, never a blank or a key. The translation
/// files are `l10n/<language>.json`, compiled into translations.g.dart by
/// `python tool/l10n.py build`.
class L {
  L._();

  static String lang = 'en';
  static Map<String, String> _table = const {};
  static bool _dates = false;

  /// Right-to-left (Arabic).
  static bool get rtl => lang == 'ar';

  /// Loads date and month names for every language (once; synchronous
  /// despite the Future).
  static void ensureDates() {
    if (_dates) return;
    initializeDateFormatting();
    _dates = true;
  }

  /// Switches language; true when it changed.
  static bool use(Locale locale) {
    ensureDates();
    final code = translations.containsKey(locale.languageCode) ? locale.languageCode : 'en';
    if (code == lang) return false;
    lang = code;
    _table = translations[code] ?? const {};
    return true;
  }

  /// Picks the app language from the phone's preferred languages.
  static Locale resolve(List<Locale>? preferred, Iterable<Locale> supported) {
    for (final p in preferred ?? const <Locale>[]) {
      for (final s in supported) {
        if (s.languageCode == p.languageCode) return s;
      }
    }
    return const Locale('en');
  }
}

final _slot = RegExp(r'\{(\d+)\}');

/// [en] in the current language, with `{0}`, `{1}`… filled from [args].
String tr(String en, [List<Object?> args = const []]) {
  final s = L._table[en] ?? en;
  if (args.isEmpty) return s;
  return s.replaceAllMapped(_slot, (m) {
    final i = int.parse(m.group(1)!);
    return i < args.length ? '${args[i]}' : m.group(0)!;
  });
}

/// One or many: `trn(n, '{0} lifter', '{0} lifters', [n])`.
String trn(num n, String one, String other, [List<Object?>? args]) => tr(n == 1 ? one : other, args ?? [n]);

/// A date in the current language, e.g. `fmtDate(d, 'MMMEd')` → "Sat, Nov 14".
String fmtDate(DateTime d, String skeleton) {
  L.ensureDates();
  try {
    return DateFormat(skeleton, L.lang).format(d);
  } catch (_) {
    return DateFormat(skeleton, 'en').format(d);
  }
}

/// A time of day in the current language ("3:05 PM", "15:05").
String fmtTime(DateTime d) => fmtDate(d, 'jm');

/// Weekday and time ("Sun 2:00 PM", "So. 14:00").
String fmtWeekdayTime(DateTime d) {
  L.ensureDates();
  try {
    return DateFormat.E(L.lang).add_jm().format(d);
  } catch (_) {
    return DateFormat.E('en').add_jm().format(d);
  }
}

/// The decimal mark for the current language ("182.5" / "182,5").
String get decimalMark => const {'es', 'fr', 'de', 'pt'}.contains(L.lang) ? ',' : '.';
