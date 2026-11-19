import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'opl_meets.dart';
import 'qualifying_totals.dart';

class OplResult {
  const OplResult({
    required this.date,
    required this.meetName,
    required this.federation,
    required this.equipment,
    required this.division,
    required this.weightClass,
    this.bodyweight,
    this.squat,
    this.bench,
    this.deadlift,
    this.total,
    this.dots,
    this.place = '',
    this.sex = '',
    this.event = '',
  });

  final String date;
  final String meetName;
  final String federation;
  final String equipment;
  final String division;
  final String weightClass;
  final double? bodyweight;
  final double? squat;
  final double? bench;
  final double? deadlift;
  final double? total;
  final double? dots;
  final String place;

  /// 'M' / 'F' and 'SBD', 'B', 'D', …
  final String sex;
  final String event;

  Map<String, Object?> toJson() => {
        'd': date, 'm': meetName, 'f': federation, 'e': equipment, 'v': division, 'c': weightClass, //
        'w': bodyweight, 's': squat, 'b': bench, 'l': deadlift, 't': total, 'p': place, 'x': sex, 'k': event,
      };

  static OplResult fromJson(Map<String, Object?> j) {
    double? n(String k) => (j[k] as num?)?.toDouble();
    String t(String k) => j[k] as String? ?? '';
    return OplResult(
      date: t('d'), meetName: t('m'), federation: t('f'), equipment: t('e'), division: t('v'), //
      weightClass: t('c'), bodyweight: n('w'), squat: n('s'), bench: n('b'), deadlift: n('l'),
      total: n('t'), place: t('p'), sex: t('x'), event: t('k'),
    );
  }
}

class OplLifter {
  const OplLifter({
    required this.name,
    required this.username,
    required this.results,
  });

  final String name;
  final String username;

  /// Newest first.
  final List<OplResult> results;

  String get profileUrl => 'https://www.openpowerlifting.org/u/$username';

  OplResult? get bestTotal {
    OplResult? best;
    for (final r in results) {
      if ((r.total ?? 0) > (best?.total ?? 0)) best = r;
    }
    return best;
  }

  double? get bestDots =>
      results.map((r) => r.dots ?? 0).fold<double>(0, (a, b) => a > b ? a : b);
}

/// OpenPowerlifting lookups. [lifterPage] reads a lifter's public profile
/// page (`/u/{username}`); [lookup] tries that first and falls back to the
/// site search (search → username → CSV history) for names it cannot guess.
///
/// openpowerlifting.org sends no CORS headers, so the web build calls it
/// through the `/opl` proxy served by `tool/serve_web.mjs`.
class OpenPowerliftingClient {
  OpenPowerliftingClient({http.Client? client, String? baseUrl})
      : _client = client ?? http.Client(),
        baseUrl = baseUrl ??
            (kIsWeb
                ? '${Uri.base.origin}/opl'
                : 'https://www.openpowerlifting.org');

  final http.Client _client;
  final String baseUrl;
  final _cache = <String, OplLifter?>{};

  /// The lifter's full history. With [accept], search hits whose name it
  /// rejects are skipped (up to [tries] hits): the search matches on parts
  /// of names, so the first hit for "Will Ball" can be "Will Ballard".
  Future<OplLifter?> lookup(String name, {bool Function(String foundName)? accept, int tries = 4}) async {
    final key = '${name.trim().toLowerCase()}${accept == null ? '' : '|exact'}';
    if (name.trim().isEmpty) return null;
    if (_cache.containsKey(key)) return _cache[key];

    // The profile page of the exact name, most recently active lifter first.
    try {
      final pages = await lifterPage(usernameFor(name));
      final ok = [for (final p in pages) if (p.results.isNotEmpty && (accept == null || accept(p.name))) p]
        ..sort((a, b) => b.results.first.date.compareTo(a.results.first.date));
      if (ok.isNotEmpty) return _cache[key] = ok.first;
    } catch (_) {
      // Fall back to the search below.
    }

    String? foundName, username;
    var start = 0;
    for (var t = 0; t < (accept == null ? 1 : tries); t++) {
      final search = await _get('/api/search/rankings', {'q': name, 'start': '$start'});
      final index = (jsonDecode(search) as Map)['next_index'];
      if (index is! int) break;
      final ranking = await _get('/api/rankings', {
        'start': '$index',
        'end': '$index',
        'lang': 'en',
        'units': 'kg',
      });
      final rows = (jsonDecode(ranking) as Map)['rows'] as List? ?? const [];
      if (rows.isEmpty) break;
      final row = rows.first as List;
      if (accept == null || accept('${row[2]}')) {
        foundName = '${row[2]}';
        username = '${row[3]}';
        break;
      }
      start = index + 1;
    }
    if (foundName == null || username == null) return _cache[key] = null;

    final csv = await _get('/api/liftercsv/$username');
    final table = QualifyingTotals.parseCsv(csv)
        .where((r) => r.length > 1)
        .toList();
    if (table.isEmpty) return _cache[key] = null;
    final header = table.first;
    int col(String n) => header.indexOf(n);
    double? num(List<String> r, String n) {
      final i = col(n);
      return i < 0 || i >= r.length ? null : double.tryParse(r[i]);
    }

    String str(List<String> r, String n) {
      final i = col(n);
      return i < 0 || i >= r.length ? '' : r[i];
    }

    final results = [
      for (final r in table.skip(1))
        OplResult(
          date: str(r, 'Date'),
          meetName: str(r, 'MeetName'),
          federation: str(r, 'Federation'),
          equipment: str(r, 'Equipment'),
          division: str(r, 'Division'),
          weightClass: str(r, 'WeightClassKg'),
          bodyweight: num(r, 'BodyweightKg'),
          squat: num(r, 'Best3SquatKg'),
          bench: num(r, 'Best3BenchKg'),
          deadlift: num(r, 'Best3DeadliftKg'),
          total: num(r, 'TotalKg'),
          dots: num(r, 'Dots'),
          place: str(r, 'Place'),
          sex: str(r, 'Sex'),
          event: str(r, 'Event'),
        ),
    ]..sort((a, b) => b.date.compareTo(a.date));

    return _cache[key] =
        OplLifter(name: foundName, username: username, results: results);
  }

  /// A lifter's profile page: one lifter, or for a name several lifters
  /// share, the disambiguation page listing each of them with results.
  /// Empty when there is no such page.
  Future<List<OplLifter>> lifterPage(String username) async {
    if (username.isEmpty) return const [];
    final res = await _client.get(Uri.parse('$baseUrl/u/$username')).timeout(const Duration(seconds: 20));
    if (res.statusCode == 404) return const [];
    if (res.statusCode != 200) throw Exception('OpenPowerlifting returned ${res.statusCode}');
    return parseLifterPage(res.body, username);
  }

  /// OpenPowerlifting's username for a name: "Amélie Picher-Plante" →
  /// "ameliepicherplante". Names in other scripts have none we can guess.
  static String usernameFor(String name) => foldName(name).replaceAll(' ', '');

  /// Lower case, accents folded, no punctuation or "#1" disambiguator.
  static String foldName(String name) {
    const from = 'àáâãäåāăąçćčďèéêëēėęěğìíîïīįıłñńňòóôõöøōőřśšşťùúûüūůűųýÿžźżß';
    const to = 'aaaaaaaaacccdeeeeeeeegiiiiiiilnnnoooooooorssstuuuuuuuuyyzzzs';
    final b = StringBuffer();
    for (final ch in name.toLowerCase().replaceAll(RegExp(r'#\d+'), '').split('')) {
      final i = from.indexOf(ch);
      b.write(i >= 0 ? to[i] : ch);
    }
    return b.toString().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
  }

  static List<OplLifter> parseLifterPage(String html, String username) {
    String clean(String s) => OplMeetsClient.text(s).replaceAll(RegExp(r'\s+#\d+$'), '');
    final out = <OplLifter>[];
    if (html.contains('Lifter Disambiguation')) {
      for (final part in html.split('<h2>').skip(1)) {
        final m = RegExp(r'^\s*<a href="/u/([^"]+)">\s*<span[^>]*>(.*?)</span>\s*\((\w+)\)', dotAll: true).firstMatch(part);
        if (m == null) continue;
        final table = RegExp(r'<table>(.*?)</table>', dotAll: true).firstMatch(part)?.group(1) ?? '';
        out.add(OplLifter(name: clean(m.group(2)!), username: m.group(1)!, results: _results(table, m.group(3)!)));
      }
      return out;
    }
    final h1 = RegExp(r'<h1>\s*<span[^>]*>(.*?)</span>\s*\((\w+)\)', dotAll: true).firstMatch(html);
    if (h1 == null) return out;
    final at = html.indexOf('Competition Results');
    final table = at < 0 ? '' : RegExp(r'<table>(.*?)</table>', dotAll: true).firstMatch(html.substring(at))?.group(1) ?? '';
    out.add(OplLifter(name: clean(h1.group(1)!), username: username, results: _results(table, h1.group(2)!)));
    return out;
  }

  /// Rows of a profile results table. Lift cells carry class="squat" etc.:
  /// one cell (best) or four (attempts 1–4).
  static List<OplResult> _results(String table, String sex) {
    final head = [
      for (final th in RegExp(r'<th[^>]*>(.*?)</th>', dotAll: true).allMatches(table)) OplMeetsClient.text(th.group(1)!),
    ];
    const lifts = ['Squat', 'Bench', 'Deadlift'];
    final other = head.where((h) => !lifts.contains(h)).toList();
    final out = <OplResult>[];
    final body = RegExp(r'<tbody>(.*?)</tbody>', dotAll: true).firstMatch(table)?.group(1) ?? '';
    for (final tr in RegExp(r'<tr[^>]*>(.*?)</tr>', dotAll: true).allMatches(body)) {
      final cells = <String>[];
      final liftCells = {for (final l in lifts) l: <String>[]};
      for (final td in RegExp(r'<td([^>]*)>(.*?)</td>', dotAll: true).allMatches(tr.group(1)!)) {
        final cls = RegExp(r'class="(squat|bench|deadlift)"').firstMatch(td.group(1)!)?.group(1);
        final v = OplMeetsClient.text(td.group(2)!);
        if (cls != null) {
          liftCells[cls[0].toUpperCase() + cls.substring(1)]!.add(v);
        } else {
          cells.add(v);
        }
      }
      String col(String n) {
        final i = other.indexOf(n);
        return i < 0 || i >= cells.length ? '' : cells[i];
      }

      double? best(String lift) {
        final c = liftCells[lift]!;
        final vals = (c.length >= 4 ? c.take(3) : c).map((v) => double.tryParse(v.replaceAll('~', ''))).whereType<double>().where((v) => v > 0);
        return vals.isEmpty ? null : vals.reduce((a, b) => a > b ? a : b);
      }

      double? num(String n) => double.tryParse(col(n).replaceAll('~', ''));
      final s = best('Squat'), b = best('Bench'), d = best('Deadlift');
      final date = col('Date');
      if (date.isEmpty) continue;
      out.add(OplResult(
        date: date,
        meetName: col('Competition'),
        federation: col('Fed'),
        equipment: col('Equip'),
        division: col('Division'),
        weightClass: col('Class'),
        bodyweight: num('Weight'),
        squat: s,
        bench: b,
        deadlift: d,
        total: num('Total'),
        place: col('Place'),
        sex: sex.toUpperCase().startsWith('F') ? 'F' : 'M',
        event: [if (s != null) 'S', if (b != null) 'B', if (d != null) 'D'].join(),
      ));
    }
    return out..sort((a, b) => b.date.compareTo(a.date));
  }

  Future<String> _get(String path, [Map<String, String>? query]) async {
    final uri = Uri.parse('$baseUrl$path').replace(queryParameters: query);
    final res = await _client.get(uri).timeout(const Duration(seconds: 20));
    if (res.statusCode != 200) {
      throw Exception('OpenPowerlifting returned ${res.statusCode}');
    }
    return res.body;
  }
}
