/// Reading data LiftWatch does not control: LiftingCast (anyone can publish
/// a meet there), rosters people paste or link, and other public pages.
///
/// Values are read by type instead of cast, so one field of the wrong type
/// is skipped rather than stopping a whole meet from loading, and text is
/// cleaned so it can neither break a layout nor disguise itself: a name with
/// U+202E (right-to-left override) would otherwise show reversed, and
/// zero-width characters can make two different names look the same.
library;

/// Control characters, hidden text-direction marks and invisible spacers.
/// (U+200D and U+200C are kept: emoji and some scripts need them.)
final _hidden = RegExp(
  r'[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F-\u009F\u061C\u200B\u200E\u200F\u202A-\u202E\u2060-\u2064\u2066-\u2069\uFEFF]',
);
final _space = RegExp(r'\s+');

/// [v] as display text: hidden characters removed, whitespace collapsed,
/// at most [max] characters. Anything that is not text gives ''.
String cleanText(Object? v, {int max = 120}) {
  if (v is! String) return '';
  final s = v.replaceAll(_hidden, '').replaceAll(_space, ' ').trim();
  if (s.runes.length <= max) return s;
  return String.fromCharCodes(s.runes.take(max)).trim();
}

/// [s] with hidden characters removed but line breaks kept (pasted lists).
String stripHidden(String s) => s.replaceAll(_hidden, '');

/// [v] if it is a string, else null (ids, keys, codes: not cleaned).
String? asString(Object? v) => v is String ? v : null;

/// [v] as a finite number (a number or numeric text), else null.
double? asNumber(Object? v) {
  final d = v is num ? v.toDouble() : (v is String ? double.tryParse(v.trim()) : null);
  return d == null || !d.isFinite ? null : d;
}

/// [v] as a whole number within [min]..[max], else null.
int? asInt(Object? v, {int min = -1 << 31, int max = 1 << 31}) {
  final d = asNumber(v);
  if (d == null || d != d.roundToDouble() || d < min || d > max) return null;
  return d.toInt();
}
