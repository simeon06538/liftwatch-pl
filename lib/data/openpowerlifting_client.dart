import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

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

/// OpenPowerlifting lookups: search → username → full CSV history.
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

  Future<OplLifter?> lookup(String name) async {
    final key = name.trim().toLowerCase();
    if (key.isEmpty) return null;
    if (_cache.containsKey(key)) return _cache[key];

    final search = await _get('/api/search/rankings', {'q': name, 'start': '0'});
    final index = (jsonDecode(search) as Map)['next_index'];
    if (index is! int) return _cache[key] = null;

    final ranking = await _get('/api/rankings', {
      'start': '$index',
      'end': '$index',
      'lang': 'en',
      'units': 'kg',
    });
    final rows = (jsonDecode(ranking) as Map)['rows'] as List? ?? const [];
    if (rows.isEmpty) return _cache[key] = null;
    final row = rows.first as List;
    final foundName = '${row[2]}';
    final username = '${row[3]}';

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
        ),
    ]..sort((a, b) => b.date.compareTo(a.date));

    return _cache[key] =
        OplLifter(name: foundName, username: username, results: results);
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
