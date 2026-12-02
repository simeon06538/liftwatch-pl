import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../models/meet_models.dart';

import '../l10n/l10n.dart';
/// A meet listed on OpenPowerlifting.
class OplMeetRef {
  const OplMeetRef({
    required this.date,
    required this.fed,
    required this.name,
    this.location = '',
    this.lifters = 0,
    this.hasAttempts = false,
    this.path,
  });

  /// `YYYY-MM-DD`.
  final String date;
  final String fed;
  final String name;

  /// `USA-TX`, `UK`, `Australia-QLD`.
  final String location;
  final int lifters;

  /// Attempts are recorded, so the meet can be replayed.
  final bool hasAttempts;

  /// `usapl/TX-2026-40`, once known (the bundled index has no paths; they
  /// are looked up from the federation's yearly meet list when opened).
  final String? path;

  String get key => '$fed|$date|$name';
  DateTime? get day => DateTime.tryParse(date);
  String get url => path == null ? 'https://www.openpowerlifting.org/mlist/${fed.toLowerCase()}/${date.substring(0, 4)}' : 'https://www.openpowerlifting.org/m/$path';

  OplMeetRef withPath(String p, {bool? hasAttempts}) => OplMeetRef(
        date: date, fed: fed, name: name, location: location, lifters: lifters, //
        hasAttempts: hasAttempts ?? this.hasAttempts, path: p,
      );

  Map<String, Object?> toJson() => {
        'd': date, 'f': fed, 'n': name, 'l': location, 'c': lifters, 'a': hasAttempts, 'p': path, //
      };

  static OplMeetRef fromJson(Map<String, Object?> j) => OplMeetRef(
        date: j['d'] as String? ?? '',
        fed: j['f'] as String? ?? '',
        name: j['n'] as String? ?? '',
        location: j['l'] as String? ?? '',
        lifters: (j['c'] as num?)?.toInt() ?? 0,
        hasAttempts: j['a'] as bool? ?? false,
        path: j['p'] as String?,
      );
}

/// The bundled list of OpenPowerlifting meets (`assets/opl_meets.tsv`,
/// built by `tool/build_meet_index.py` from OpenPowerlifting's bulk export).
class OplMeetIndex {
  OplMeetIndex(this.meets, {this.snapshot = '', this.since = ''});

  final List<OplMeetRef> meets;

  /// Date of the export and the first date covered.
  final String snapshot;
  final String since;

  static OplMeetIndex parse(String tsv) {
    var snapshot = '', since = '';
    final out = <OplMeetRef>[];
    for (final line in tsv.split('\n')) {
      if (line.isEmpty) continue;
      if (line.startsWith('#')) {
        snapshot = RegExp(r'snapshot (\S+)').firstMatch(line)?.group(1) ?? snapshot;
        since = RegExp(r'since (\S+)').firstMatch(line)?.group(1) ?? since;
        continue;
      }
      final c = line.split('\t');
      if (c.length < 5) continue;
      out.add(OplMeetRef(
        date: c[0],
        fed: c[1],
        location: c[2],
        name: c[3],
        lifters: int.tryParse(c[4]) ?? 0,
        hasAttempts: c.length > 5 && c[5].contains('a'),
      ));
    }
    return OplMeetIndex(out, snapshot: snapshot, since: since);
  }
}

class OplException implements Exception {
  OplException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// One lifter's line on an OpenPowerlifting meet page (kg).
class OplEntry {
  const OplEntry({
    required this.name,
    required this.username,
    required this.sex,
    required this.equipment,
    required this.division,
    required this.weightClass,
    required this.place,
    this.bodyweight,
    this.attempts = const {},
    this.best = const {},
    this.total,
    this.points,
  });

  final String name;
  final String username;
  final String sex;
  final String equipment;
  final String division;
  final String weightClass;
  final String place;
  final double? bodyweight;

  /// Attempts 1–3 per lift: positive = good, negative = missed, null = not taken.
  final Map<Lift, List<double?>> attempts;
  final Map<Lift, double?> best;
  final double? total;
  final double? points;
}

/// A meet page from openpowerlifting.org (`/m/{path}/by-division`).
class OplMeetPage {
  const OplMeetPage({
    required this.path,
    required this.name,
    required this.date,
    required this.location,
    required this.fed,
    required this.entries,
    required this.hasAttempts,
    this.pointsLabel = '',
  });

  final String path;
  final String name;
  final String date;
  final String location;
  final String fed;
  final List<OplEntry> entries;
  final bool hasAttempts;

  /// The points column the page shows ('Dots', 'GLP', 'Wilks', …).
  final String pointsLabel;

  /// Divisions in page order with their entries.
  Map<String, List<OplEntry>> get byDivision {
    final out = <String, List<OplEntry>>{};
    for (final e in entries) {
      out.putIfAbsent('${e.sex == 'F' ? 'Women' : 'Men'} · ${e.equipment} · ${e.division}', () => []).add(e);
    }
    return out;
  }

  /// The meet as LiftWatch replays it. OpenPowerlifting records attempts
  /// but not flights, platforms, lot numbers or referee lights, so lifters
  /// are grouped into flights of up to [flightSize] by sex, equipment and
  /// class, three flights to a session, sessions shared across platforms.
  MeetState toMeetState({int flightSize = 14}) {
    final lifters = [
      for (final e in entries)
        if (e.attempts.values.any((l) => l.any((w) => w != null))) e,
    ];
    double cls(OplEntry e) {
      final n = double.tryParse(e.weightClass.replaceAll('+', '')) ?? (e.bodyweight ?? 999);
      return e.weightClass.endsWith('+') ? n + 0.5 : n;
    }

    lifters.sort((a, b) {
      final bySex = (a.sex == 'F' ? 0 : 1).compareTo(b.sex == 'F' ? 0 : 1);
      if (bySex != 0) return bySex;
      final byEq = a.equipment.compareTo(b.equipment);
      if (byEq != 0) return byEq;
      final byClass = cls(a).compareTo(cls(b));
      if (byClass != 0) return byClass;
      return a.name.compareTo(b.name);
    });
    final platformCount = lifters.length <= 60 ? 1 : (lifters.length <= 160 ? 2 : 3);
    final platforms = [
      for (var i = 0; i < platformCount; i++) PlatformState(id: 'opl-p${i + 1}', name: 'Platform ${i + 1}'),
    ];
    final out = <String, Lifter>{};
    for (var i = 0; i < lifters.length; i++) {
      final e = lifters[i];
      final flightNo = i ~/ flightSize;
      final sessionNo = flightNo ~/ 3;
      final id = 'o$i';
      out[id] = Lifter(
        id: id,
        name: e.name,
        gender: e.sex == 'F' ? 'F' : 'M',
        division: e.division,
        equipment: _equipment(e.equipment),
        weightClass: e.weightClass,
        bodyweight: e.bodyweight,
        lot: (e.username.hashCode % 90).abs() + 1,
        session: sessionNo ~/ platformCount + 1,
        flight: String.fromCharCode(65 + flightNo % 3),
        platformId: platforms[sessionNo % platformCount].id,
        attempts: {
          for (final lift in Lift.values)
            if (e.attempts[lift] case final list? when list.any((w) => w != null))
              lift: [
                for (var n = 0; n < 3; n++)
                  if (n < list.length && list[n] != null)
                    Attempt(
                      lift: lift,
                      number: n + 1,
                      weight: list[n]!.abs(),
                      result: list[n]! > 0 ? LiftResult.good : LiftResult.bad,
                    )
                  else
                    // Not taken: a pass, like LiftingCast's weightless result.
                    Attempt(lift: lift, number: n + 1, result: LiftResult.bad),
              ],
        },
      );
    }
    return MeetState(
      id: 'opl-$path',
      name: name,
      source: MeetSource.replay,
      date: date,
      federation: fed,
      units: 'KG',
      lifters: out,
      platforms: platforms,
      scoring: ScoringFormulaX.forMeet(name, fed),
      note: tr('Attempts from OpenPowerlifting. It does not record flights, platforms or referee lights, so lifters are grouped into flights by class and each result shows as 3 lights.'),
    );
  }

  static String _equipment(String v) {
    final s = v.toLowerCase();
    if (s.contains('wraps')) return 'Wraps';
    if (s == 'raw' || s.isEmpty || s.contains('straps')) return 'Raw';
    return 'Equipped';
  }
}

/// openpowerlifting.org meet lists and meet pages. These are its ordinary
/// HTML pages (not its /api/, which robots.txt asks bots to avoid); every
/// request comes from a user opening a meet or a list refresh a few times
/// a day. The web build goes through the `/opl` proxy (no CORS headers).
class OplMeetsClient {
  OplMeetsClient({http.Client? client, String? baseUrl})
      : _client = client ?? http.Client(),
        baseUrl = baseUrl ?? (kIsWeb ? '${Uri.base.origin}/opl' : 'https://www.openpowerlifting.org');

  final http.Client _client;
  final String baseUrl;
  final _lists = <String, List<OplMeetRef>>{};

  /// The latest meets added, across every federation (about 1000).
  Future<List<OplMeetRef>> fetchRecent() async => parseMeetList(await _get('/mlist'));

  /// One federation's meets in one year.
  Future<List<OplMeetRef>> fetchList(String fed, int year) async {
    final key = '${fed.toLowerCase()}/$year';
    return _lists[key] ??= parseMeetList(await _get('/mlist/$key'));
  }

  /// Finds the meet's page path from its federation's list for that year.
  Future<String> resolvePath(OplMeetRef ref) async {
    if (ref.path != null) return ref.path!;
    final year = int.tryParse(ref.date.substring(0, 4)) ?? DateTime.now().year;
    final list = await fetchList(ref.fed, year);
    final name = _norm(ref.name);
    OplMeetRef? hit;
    for (final m in list) {
      if (m.date == ref.date && _norm(m.name) == name) {
        if (hit == null || m.location == ref.location) hit = m;
      }
    }
    hit ??= list.where((m) => m.date == ref.date && (_norm(m.name).contains(name) || name.contains(_norm(m.name)))).firstOrNull;
    if (hit?.path == null) {
      throw OplException('Could not find "${ref.name}" (${ref.date}) on openpowerlifting.org.');
    }
    return hit!.path!;
  }

  Future<OplMeetPage> loadMeet(String path) async => parseMeetPage(await _get('/m/$path/by-division'), path);

  Future<String> _get(String path) async {
    final res = await _client.get(Uri.parse('$baseUrl$path')).timeout(const Duration(seconds: 30));
    if (res.statusCode == 404) throw OplException('OpenPowerlifting has no page $path.');
    if (res.statusCode != 200) throw OplException('OpenPowerlifting returned ${res.statusCode}.');
    return res.body;
  }

  void close() => _client.close();

  // ---------------------------------------------------------------------------
  // Parsing

  static String _norm(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();

  static final _tr = RegExp(r'<tr[^>]*>(.*?)</tr>', dotAll: true);
  static final _td = RegExp(r'<td([^>]*)>(.*?)</td>', dotAll: true);

  /// Rows of a `/mlist` page: Fed, Date, Location, Competition, Lifters.
  static List<OplMeetRef> parseMeetList(String html) {
    final out = <OplMeetRef>[];
    for (final row in _tr.allMatches(html)) {
      final cells = _td.allMatches(row.group(1)!).map((m) => m.group(2)!).toList();
      if (cells.length < 5) continue;
      final link = RegExp(r'href="/m/([^"]+)"[^>]*>(.*?)</a>', dotAll: true).firstMatch(cells[3]);
      if (link == null) continue;
      out.add(OplMeetRef(
        fed: text(cells[0]),
        date: text(cells[1]),
        location: text(cells[2]),
        name: text(link.group(2)!),
        lifters: int.tryParse(text(cells[4])) ?? 0,
        path: link.group(1),
        // Unknown from the list; checked when the meet page loads.
        hasAttempts: true,
      ));
    }
    return out;
  }

  /// A `/m/{path}/by-division` page.
  static OplMeetPage parseMeetPage(String html, String path) {
    final title = text(RegExp(r'<h1[^>]*id="meet"[^>]*>(.*?)</h1>', dotAll: true).firstMatch(html)?.group(1) ?? '');
    final sub = text(RegExp(r'</h1>\s*<p>(.*?)</p>', dotAll: true).firstMatch(html)?.group(1) ?? '');
    final subParts = sub.split(',').map((s) => s.trim()).toList();
    final date = subParts.isNotEmpty ? subParts.first : '';
    final location = subParts.length > 1 ? subParts.sublist(1).join(', ') : '';
    final fed = path.split('/').first.toUpperCase();

    // Column layout from the header: colspan 4 = attempts 1–4, 1 = best only.
    final head = RegExp(r'<thead>(.*?)</thead>', dotAll: true).firstMatch(html)?.group(1) ?? '';
    final cols = <String>[];
    for (final th in RegExp(r'<th([^>]*)>(.*?)</th>', dotAll: true).allMatches(head)) {
      final span = int.tryParse(RegExp(r'colspan="(\d+)"').firstMatch(th.group(1)!)?.group(1) ?? '1') ?? 1;
      final label = text(th.group(2)!);
      for (var i = 0; i < span; i++) {
        cols.add(span > 1 ? '$label${i + 1}' : label);
      }
    }
    int col(String name) => cols.indexOf(name);
    final hasAttempts = cols.contains('Squat1') || cols.contains('Bench1') || cols.contains('Deadlift1');
    final pointsLabel = cols.length > 1 ? cols.last : '';

    final body = RegExp(r'<tbody>(.*)</tbody>', dotAll: true).firstMatch(html)?.group(1) ?? '';
    final entries = <OplEntry>[];
    var division = 'Open';
    final token = RegExp(r'<td[^>]*class="divheader"[^>]*>(.*?)</td>|<tr[^>]*>(.*?)</tr>', dotAll: true);
    for (final m in token.allMatches(body)) {
      if (m.group(1) != null) {
        division = _division(text(m.group(1)!));
        continue;
      }
      final inner = RegExp(r'class="divheader"[^>]*>(.*?)</td>', dotAll: true).firstMatch(m.group(2)!);
      if (inner != null) {
        division = _division(text(inner.group(1)!));
        continue;
      }
      final raw = _td.allMatches(m.group(2)!).map((c) => c.group(2)!).toList();
      if (raw.length < cols.length - 1) continue;
      String cell(String name) {
        final i = col(name);
        return i < 0 || i >= raw.length ? '' : text(raw[i]);
      }

      double? num(String name) => double.tryParse(cell(name).replaceAll('~', ''));
      final lifterCell = col('Lifter') >= 0 && col('Lifter') < raw.length ? raw[col('Lifter')] : '';
      final user = RegExp(r'href="/u/([^"]+)"[^>]*>(.*?)</a>', dotAll: true).firstMatch(lifterCell);
      // OpenPowerlifting tells lifters with the same name apart with "#1".
      final name = (user != null ? text(user.group(2)!) : text(lifterCell)).replaceAll(RegExp(r'\s+#\d+$'), '');
      if (name.isEmpty) continue;
      Map<Lift, List<double?>> attempts = {};
      final best = <Lift, double?>{};
      for (final (lift, label) in [(Lift.squat, 'Squat'), (Lift.bench, 'Bench'), (Lift.deadlift, 'Deadlift')]) {
        if (hasAttempts && col('${label}1') >= 0) {
          final list = [for (var n = 1; n <= 3; n++) num('$label$n')];
          attempts[lift] = list;
          final good = list.whereType<double>().where((w) => w > 0);
          best[lift] = good.isEmpty ? null : good.reduce((a, b) => a > b ? a : b);
        } else {
          final b = num(label);
          best[lift] = b != null && b > 0 ? b : null;
        }
      }
      if (!hasAttempts) attempts = const {};
      entries.add(OplEntry(
        name: name,
        username: user?.group(1) ?? '',
        sex: cell('Sex').toUpperCase().startsWith('F') ? 'F' : 'M',
        equipment: cell('Equip'),
        division: division,
        weightClass: cell('Class'),
        place: cell('Place').isEmpty ? cell('Rank') : cell('Place'),
        bodyweight: num('Weight'),
        attempts: attempts,
        best: best,
        total: num('Total'),
        points: double.tryParse(cell(pointsLabel)),
      ));
    }
    return OplMeetPage(
      path: path,
      name: title,
      date: date,
      location: location,
      fed: fed,
      entries: entries,
      hasAttempts: hasAttempts && entries.any((e) => e.attempts.values.any((l) => l.any((w) => w != null))),
      pointsLabel: pointsLabel,
    );
  }

  /// "Women Raw 52 FR-Jr" → "FR-Jr"; "Men Raw  Open" → "Open".
  static String _division(String header) {
    final words = header.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.isNotEmpty && RegExp(r'^(men|women|mx)$', caseSensitive: false).hasMatch(words.first)) words.removeAt(0);
    if (words.isNotEmpty &&
        RegExp(r'^(raw|wraps|single(-ply)?|multi(-ply)?|unlimited|straps|equipped)$', caseSensitive: false).hasMatch(words.first)) {
      words.removeAt(0);
    }
    if (words.isNotEmpty && RegExp(r'^\d+(\.\d+)?\+?$').hasMatch(words.first)) words.removeAt(0);
    return words.isEmpty ? 'Open' : words.join(' ');
  }

  /// Inner text of an HTML fragment with entities decoded.
  static String text(String html) => decodeEntities(html.replaceAll(RegExp(r'<[^>]*>'), ' '))
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  static String decodeEntities(String s) => s.replaceAllMapped(RegExp(r'&(#x[0-9a-fA-F]+|#\d+|[a-zA-Z]+);'), (m) {
        final e = m.group(1)!;
        if (e.startsWith('#x')) return String.fromCharCode(int.parse(e.substring(2), radix: 16));
        if (e.startsWith('#')) return String.fromCharCode(int.parse(e.substring(1)));
        return switch (e) {
          'amp' => '&',
          'lt' => '<',
          'gt' => '>',
          'quot' => '"',
          'apos' => "'",
          'nbsp' => ' ',
          _ => m.group(0)!,
        };
      });
}
