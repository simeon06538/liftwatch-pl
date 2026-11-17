import 'package:http/http.dart' as http;

/// One row of qualifying totals: a category (Open, Junior, Varsity, …) of
/// one national meet, for one sex and equipment, across weight classes.
class QtStandard {
  const QtStandard({
    required this.federation,
    required this.meet,
    required this.category,
    required this.sex,
    required this.equipment,
    this.totals = const {},
    this.note,
    this.updated,
  });

  final String federation;
  final String meet;
  final String category;

  /// 'F', 'M' or '' when it applies to everyone.
  final String sex;

  /// 'Raw', 'Equipped', 'Raw/Equipped' or ''.
  final String equipment;

  /// Weight class label ("83", "120+") → total in kg.
  final Map<String, double> totals;

  /// Text rule when there is no per-class table (e.g. "75 kg total").
  final String? note;
  final String? updated;

  double? totalFor(String weightClass) => totals[normalizeClass(weightClass)];

  static String normalizeClass(String raw) {
    var s = raw.trim().toLowerCase().replaceAll('kg', '').replaceAll(' ', '');
    if (s.startsWith('-')) s = s.substring(1);
    return s;
  }
}

/// A national meet that has qualifying totals.
class QtMeet {
  const QtMeet({
    required this.federation,
    required this.name,
    this.when,
    this.where,
    this.window,
    this.source,
  });

  final String federation;
  final String name;
  final String? when;
  final String? where;
  final String? window;
  final String? source;
}

class QualifyingTotals {
  QualifyingTotals(this.standards, {this.fetchedAt, this.live = false});

  final List<QtStandard> standards;
  final DateTime? fetchedAt;

  /// Parsed from the live USAPL sheet rather than the bundled snapshot.
  final bool live;

  /// Published CSV export of the sheet embedded on
  /// usapowerlifting.com/national-qualifying-totals.
  static const usaplSheetCsv =
      'https://docs.google.com/spreadsheets/d/e/2PACX-1vRQ4hxqV6Rx-xqG0L212wPJYlvKpOMhcEV18O3oYh6ZszHOuLlVFLkHRCk-ekW4U7ekygKkiS3l_laK/pub?gid=0&single=true&output=csv';

  static const usaplPage =
      'https://www.usapowerlifting.com/national-qualifying-totals';

  /// Event details gathered from the federations' event pages (2026-11-17).
  static const meets = <QtMeet>[
    QtMeet(
      federation: 'USAPL',
      name: '2027 USA Powerlifting Nationals',
      window: 'On or after Jan 1, 2026, before the entry deadline',
      source: usaplPage,
    ),
    QtMeet(
      federation: 'USAPL',
      name: 'USAPL Collegiate Nationals',
      when: 'Apr 8–11, 2027',
      where: 'Sioux Falls, SD',
      window: 'Jan 1, 2026 to the entry deadline',
      source: usaplPage,
    ),
    QtMeet(
      federation: 'USAPL',
      name: 'USAPL High School Nationals',
      window: 'From Jan 1 of the previous year',
      source: usaplPage,
    ),
    QtMeet(
      federation: 'USAPL',
      name: '2026 USAPL Regionals',
      source: usaplPage,
    ),
    QtMeet(
      federation: 'USAPL',
      name: 'USAPL Bench & Special Nationals',
      source: usaplPage,
    ),
    QtMeet(
      federation: 'Powerlifting America',
      name: '2027 PA Age Division Nationals',
      when: 'Apr 27 – May 2, 2027',
      where: 'Lake Tahoe, NV',
      window: 'PA, NAPF, IPF or IPF-affiliate meet on or after Jan 1, 2025',
      source: 'https://powerlifting-america.com/age-division-nationals/',
    ),
    QtMeet(
      federation: 'Powerlifting America',
      name: '2027 PA Collegiate Nationals',
      when: 'Apr 15–18, 2027',
      where: 'Richmond, VA',
      source: 'https://powerlifting-america.com/collegiate/',
    ),
    QtMeet(
      federation: 'Powerlifting America',
      name: '2027 PA Bench Press Nationals',
      when: 'Jan 22–24, 2027',
      where: 'Corpus Christi, TX',
      window: 'PA, NAPF, IPF or IPF-affiliate meet on or after Jan 1, 2025',
      source: 'https://powerlifting-america.com/bench-press-nationals/',
    ),
  ];

  /// Powerlifting America rules (no per-class tables).
  static const powerliftingAmerica = <QtStandard>[
    QtStandard(
      federation: 'Powerlifting America',
      meet: '2027 PA Age Division Nationals',
      category: 'Sub-Junior, Junior, Masters I–IV, Youth',
      sex: '',
      equipment: 'Raw/Equipped',
      note: '75 kg total in any weight class. Flights are seeded by '
          'qualifying total from the same or a lower class.',
    ),
    QtStandard(
      federation: 'Powerlifting America',
      meet: '2027 PA Collegiate Nationals',
      category: 'Collegiate (age 17–25)',
      sex: '',
      equipment: 'Raw/Equipped',
      note: 'No qualifying total. Must be a registered degree-seeking student.',
    ),
    QtStandard(
      federation: 'Powerlifting America',
      meet: '2027 PA Bench Press Nationals',
      category: 'All age divisions',
      sex: '',
      equipment: 'Raw/Equipped',
      note: '25 kg bench press from any weight class.',
    ),
  ];

  List<String> meetNames(String federation) => [
        for (final m in meets)
          if (m.federation == federation &&
              standards.any((s) => s.meet == m.name))
            m.name,
      ];

  QtMeet? meetInfo(String name) {
    for (final m in meets) {
      if (m.name == name) return m;
    }
    return null;
  }

  List<QtStandard> forMeet(String meet) =>
      standards.where((s) => s.meet == meet).toList();

  /// Best-matching standard for a lifter.
  QtStandard? match({
    required String meet,
    required String sex,
    required String equipment,
    String category = '',
  }) {
    final rows = forMeet(meet).where((s) {
      final sexOk = s.sex.isEmpty || s.sex == sex;
      final eqOk = s.equipment.isEmpty ||
          s.equipment == 'Raw/Equipped' ||
          s.equipment.toLowerCase() == equipment.toLowerCase();
      return sexOk && eqOk;
    }).toList();
    if (rows.isEmpty) return null;
    final want = category.toLowerCase();
    for (final r in rows) {
      if (want.isNotEmpty && r.category.toLowerCase().startsWith(want)) {
        return r;
      }
    }
    for (final r in rows) {
      if (r.category.toLowerCase().startsWith('open') ||
          r.category.toLowerCase().startsWith('team')) {
        return r;
      }
    }
    return rows.first;
  }

  /// Downloads the current USAPL sheet and parses it.
  static Future<QualifyingTotals> fetchLive({http.Client? client}) async {
    final c = client ?? http.Client();
    try {
      final res = await c
          .get(Uri.parse(usaplSheetCsv))
          .timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) {
        throw Exception('USAPL sheet returned ${res.statusCode}');
      }
      return QualifyingTotals(
        [...parseUsaplCsv(res.body), ...powerliftingAmerica],
        fetchedAt: DateTime.now(),
        live: true,
      );
    } finally {
      if (client == null) c.close();
    }
  }

  static QualifyingTotals fromSnapshot(String csv) =>
      QualifyingTotals([...parseUsaplCsv(csv), ...powerliftingAmerica]);

  /// Parses the USAPL national qualifying totals sheet.
  ///
  /// The sheet is laid out for people, not machines: section headings,
  /// "WOMEN'S RAW" class-header rows, then category rows of totals or a
  /// sentence. This walks it row by row and keeps track of context.
  static List<QtStandard> parseUsaplCsv(String csv) {
    final rows = parseCsv(csv);
    final out = <QtStandard>[];
    String? meet;
    String? variant;
    String? updated;
    String? sex;
    String? equipment;
    List<String>? classes;

    String? updatedIn(String s) =>
        RegExp(r'updated\s+(\d+\.\d+\.\d+)', caseSensitive: false)
            .firstMatch(s)
            ?.group(1);

    for (final row in rows) {
      final cells = row.map((c) => c.trim()).toList();
      if (cells.length < 2) continue;
      final a = cells[1];
      final rest = cells.skip(2).where((c) => c.isNotEmpty).toList();
      if (a.isEmpty) continue;
      final upper = a.toUpperCase();

      // Class header, e.g. "WOMEN'S RAW,-44kg,-48kg,…"
      if (RegExp(r"^(WOMEN|MEN)").hasMatch(upper) && rest.isNotEmpty) {
        sex = upper.startsWith('WOMEN') ? 'F' : 'M';
        equipment = upper.contains('/')
            ? 'Raw/Equipped'
            : upper.contains('EQUIPPED')
                ? 'Equipped'
                : 'Raw';
        classes = rest.map(QtStandard.normalizeClass).toList();
        continue;
      }

      // Section headings.
      if (upper.contains('COLLEGIATE NATIONALS')) {
        meet = 'USAPL Collegiate Nationals';
        updated = updatedIn(a) ?? updated;
        classes = null;
        continue;
      }
      if (upper.contains('HIGH SCHOOL NATIONALS')) {
        meet = 'USAPL High School Nationals';
        updated = updatedIn(a);
        variant = null;
        classes = null;
        continue;
      }
      if (upper.contains('REGIONALS')) {
        final year = RegExp(r'(20\d\d)').firstMatch(a)?.group(1) ?? '';
        meet = '$year USAPL Regionals'.trim();
        updated = updatedIn(a);
        variant = null;
        classes = null;
        continue;
      }
      if (RegExp(r'^20\d\d USA POWERLIFTING NATIONALS').hasMatch(upper)) {
        meet = a.replaceAll(RegExp(r'\s+'), ' ');
        variant = null;
        classes = null;
        continue;
      }
      if (upper.contains('BENCH MASTERS')) {
        meet = 'USAPL Bench & Special Nationals';
        classes = null;
        continue;
      }
      if (upper.contains('MASTERS/OPEN/JUNIOR')) {
        updated = updatedIn(a);
        classes = null;
        continue;
      }
      if (upper.contains('TEAM SCORING ROSTERS')) {
        variant = 'Team roster';
        continue;
      }
      if (upper.contains('INDEPENDENT ATHLETES')) {
        variant = 'Independent';
        continue;
      }
      if (upper.startsWith('TO QUALIFY')) continue;

      // Standalone special events: "Military/Police/Fire Nationals,A Total…"
      if (upper.contains('NATIONALS') && rest.isNotEmpty &&
          double.tryParse(rest.first) == null) {
        meet = 'USAPL Bench & Special Nationals';
        classes = null;
        out.add(QtStandard(
          federation: 'USAPL',
          meet: 'USAPL Bench & Special Nationals',
          category: a,
          sex: '',
          equipment: '',
          note: rest.first,
        ));
        continue;
      }
      if (meet == null || rest.isEmpty) continue;

      var category = a;
      final lower = a.toLowerCase();
      if (lower == 'kgs') category = variant ?? 'All';
      final m = RegExp(r'^kgs\s*\((.+)\)$').firstMatch(lower);
      if (m != null) {
        category = m.group(1)!.replaceFirstMapped(
            RegExp(r'^\w'), (x) => x.group(0)!.toUpperCase());
      }
      category = category.replaceAll('’', "'").replaceAll(RegExp(r'\s+'), ' ');

      final numbers = rest.map(double.tryParse).toList();
      if (numbers.first == null) {
        out.add(QtStandard(
          federation: 'USAPL',
          meet: meet,
          category: category,
          sex: classes == null ? '' : (sex ?? ''),
          equipment: classes == null ? '' : (equipment ?? ''),
          note: rest.first.replaceAll(RegExp(r'\s+'), ' '),
          updated: updated,
        ));
        continue;
      }
      if (classes == null) continue;
      final totals = <String, double>{};
      for (var i = 0; i < classes.length && i < numbers.length; i++) {
        final v = numbers[i];
        if (v != null) totals[classes[i]] = v;
      }
      out.add(QtStandard(
        federation: 'USAPL',
        meet: meet,
        category: category,
        sex: sex ?? '',
        equipment: equipment ?? '',
        totals: totals,
        updated: updated,
      ));
    }
    return out;
  }

  /// Minimal RFC 4180 CSV parser (handles quoted commas and newlines).
  static List<List<String>> parseCsv(String text) {
    final rows = <List<String>>[];
    var row = <String>[];
    final field = StringBuffer();
    var inQuotes = false;
    for (var i = 0; i < text.length; i++) {
      final ch = text[i];
      if (inQuotes) {
        if (ch == '"') {
          if (i + 1 < text.length && text[i + 1] == '"') {
            field.write('"');
            i++;
          } else {
            inQuotes = false;
          }
        } else {
          field.write(ch);
        }
      } else if (ch == '"') {
        inQuotes = true;
      } else if (ch == ',') {
        row.add(field.toString());
        field.clear();
      } else if (ch == '\n' || ch == '\r') {
        if (ch == '\r' && i + 1 < text.length && text[i + 1] == '\n') i++;
        row.add(field.toString());
        field.clear();
        rows.add(row);
        row = <String>[];
      } else {
        field.write(ch);
      }
    }
    if (field.isNotEmpty || row.isNotEmpty) {
      row.add(field.toString());
      rows.add(row);
    }
    return rows;
  }
}
