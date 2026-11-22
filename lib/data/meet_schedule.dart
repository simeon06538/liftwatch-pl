import '../models/meet_models.dart';

/// Days and session times read from a meet's published schedule (the
/// registration description on LiftingCast), e.g.
///
/// ```
/// SCHEDULE
/// Saturday November 21st
/// Session 1
/// Lifting Begins - 11:00am
/// Primetime
/// Lifting Begins - 4:00pm
/// Sunday November 22nd
/// Session 3
/// Lifting begins - 9:00am
/// ```
///
/// LiftingCast stores one date per meet and no dates for sessions, so this
/// is the only place a two-day meet says it runs into a second day.
class MeetSchedule {
  const MeetSchedule({required this.days, required this.sessions});

  /// Distinct dates the schedule mentions, in order (the first is the meet date).
  final List<DateTime> days;

  /// Sessions by number with their day (1-based) and start, in schedule order.
  final Map<int, SessionInfo> sessions;

  DateTime? get endDate => days.isEmpty ? null : days.last;
  bool get multiDay => days.length > 1;

  static const _months = {
    'jan': 1, 'feb': 2, 'mar': 3, 'apr': 4, 'may': 5, 'jun': 6, //
    'jul': 7, 'aug': 8, 'sep': 9, 'oct': 10, 'nov': 11, 'dec': 12,
  };
  static const _weekdays = ['monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday', 'sunday'];

  static final _monthDay = RegExp(
    r'\b(jan|feb|mar|apr|may|jun|jul|aug|sep|sept|oct|nov|dec)[a-z]*\.?\s+(\d{1,2})(?:st|nd|rd|th)?\b',
    caseSensitive: false,
  );
  static final _numeric = RegExp(r'\b(\d{1,2})/(\d{1,2})(?:/(\d{2,4}))?\b');
  static final _time = RegExp(r'\b(\d{1,2})(?::(\d{2}))?\s*([ap])\.?m\b', caseSensitive: false);
  static final _sessionHead = RegExp(r'^\s*(?:[-*•]\s*)?(session|primetime|prime time|morning|afternoon|evening)\b(?:\s*#?\s*(\d+))?',
      caseSensitive: false);

  /// Parses [text]; [start] is the meet's date. Dates more than two weeks
  /// from it (deadlines, other events) are ignored.
  static MeetSchedule parse(String text, DateTime start) {
    final first = DateTime(start.year, start.month, start.day);
    final days = <DateTime>[first];
    final sessions = <int, SessionInfo>{};
    var dayIndex = 1;
    var order = 0;
    int? current; // session the following lines belong to

    DateTime? dateIn(String line) {
      final l = line.toLowerCase();
      DateTime? d;
      final m = _monthDay.firstMatch(l);
      if (m != null) {
        final month = _months[m.group(1)!.substring(0, 3)]!;
        final day = int.parse(m.group(2)!);
        d = _near(first, month, day);
      } else {
        final n = _numeric.firstMatch(l);
        if (n != null && _weekdays.any(l.contains)) {
          d = _near(first, int.parse(n.group(1)!), int.parse(n.group(2)!));
        } else if (_weekdays.any((w) => l.trim().startsWith(w)) && l.trim().length < 20) {
          // "Sunday" on its own: the next such weekday on or after the start.
          final w = _weekdays.indexWhere((w) => l.trim().startsWith(w)) + 1;
          d = first.add(Duration(days: (w - first.weekday) % 7));
        }
      }
      if (d == null || d.isBefore(first) || d.difference(first).inDays > 14) return null;
      return d;
    }

    for (final raw in text.split(RegExp(r'\r?\n'))) {
      final line = raw.trim();
      if (line.isEmpty) continue;
      final d = dateIn(line);
      // A date line that is a heading (short, not a deadline sentence).
      if (d != null && line.length <= 60 && !RegExp(r'deadline|by |before|until|register', caseSensitive: false).hasMatch(line)) {
        if (!days.contains(d)) days.add(d);
        days.sort();
        dayIndex = days.indexOf(d) + 1;
        current = null;
        continue;
      }
      final head = _sessionHead.firstMatch(line);
      if (head != null && line.length <= 40) {
        order++;
        final n = int.tryParse(head.group(2) ?? '') ?? order;
        final named = head.group(2) == null ? _title(head.group(1)!) : '';
        sessions[n] = SessionInfo(day: dayIndex, number: n, label: named);
        current = n;
        continue;
      }
      if (current != null && RegExp(r'lift|start|begin', caseSensitive: false).hasMatch(line)) {
        final t = _time.firstMatch(line);
        final s = sessions[current];
        if (t != null && s != null && s.start == null) {
          var h = int.parse(t.group(1)!) % 12;
          if (t.group(3)!.toLowerCase() == 'p') h += 12;
          final dayDate = days[s.day - 1];
          sessions[current] = SessionInfo(
            day: s.day,
            number: s.number,
            label: s.label,
            start: DateTime(dayDate.year, dayDate.month, dayDate.day, h, int.tryParse(t.group(2) ?? '') ?? 0),
          );
        }
      }
    }
    return MeetSchedule(days: days, sessions: sessions);
  }

  static DateTime _near(DateTime first, int month, int day) {
    if (month < 1 || month > 12 || day < 1 || day > 31) return DateTime(0);
    var d = DateTime(first.year, month, day);
    if (d.isBefore(first.subtract(const Duration(days: 180)))) d = DateTime(first.year + 1, month, day);
    return d;
  }

  static String _title(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1).toLowerCase();
}
