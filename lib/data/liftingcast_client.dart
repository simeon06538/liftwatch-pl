import 'dart:convert';

import 'package:http/http.dart' as http;

import 'safe_text.dart';

import 'meet_schedule.dart';

import '../l10n/l10n.dart';
/// A meet listed on liftingcast.com.
class LcMeetSummary {
  const LcMeetSummary({required this.id, required this.name, this.date});

  final String id;
  final String name;
  final DateTime? date;

  static DateTime? parseDate(String? s, String? format) {
    if (s == null || s.isEmpty) return null;
    final parts = s.split(RegExp(r'[/\-.]'));
    if (parts.length != 3) return null;
    final nums = parts.map(int.tryParse).toList();
    if (nums.any((n) => n == null)) return null;
    final f = (format ?? 'MM/DD/YYYY').toUpperCase();
    if (f.startsWith('DD')) return DateTime(nums[2]!, nums[1]!, nums[0]!);
    if (f.startsWith('YYYY')) return DateTime(nums[0]!, nums[1]!, nums[2]!);
    return DateTime(nums[2]!, nums[0]!, nums[1]!);
  }
}

/// Read-only access to LiftingCast.
///
/// LiftingCast has no documented API. Its web app reads each meet from a
/// public, read-only CouchDB database (`{meetId}_readonly`) and follows the
/// `_changes` feed for live updates, so this client does the same.
class LiftingCastClient {
  LiftingCastClient({
    http.Client? client,
    this.siteUrl = 'https://liftingcast.com',
    this.couchUrl = 'https://couchdb.liftingcast.com',
  }) : _client = client ?? http.Client();

  final http.Client _client;
  final String siteUrl;
  final String couchUrl;

  static final _idPattern = RegExp(r'\b(m[a-z0-9]{8,16})\b');

  /// Accepts a meet id or any liftingcast.com meet URL.
  static String? parseMeetId(String input) =>
      _idPattern.firstMatch(input.trim().toLowerCase())?.group(1);

  Uri _db(String meetId, String path, [Map<String, String>? query]) =>
      Uri.parse('$couchUrl/${meetId}_readonly/$path')
          .replace(queryParameters: query);

  Future<List<LcMeetSummary>> fetchMeets() async {
    final res = await _client
        .get(Uri.parse('$siteUrl/api/meets'))
        .timeout(const Duration(seconds: 20));
    _check(res, tr('meet list'));
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    final list = body['docs'];
    // One malformed meet in LiftingCast's public list must not empty ours.
    final docs = list is List ? list.whereType<Map>() : const <Map>[];
    final meets = [
      for (final d in docs)
        if (d['showOnHomePage'] != false && d['_id'] is String)
          LcMeetSummary(
            id: asString(d['_id']) ?? '',
            name: cleanText(d['name']),
            date: LcMeetSummary.parseDate(
                asString(d['date']), asString(d['dateFormat'])),
          ),
    ];
    meets.sort((a, b) =>
        (b.date ?? DateTime(1970)).compareTo(a.date ?? DateTime(1970)));
    return meets;
  }

  /// Loads every document of a meet plus the sequence to follow from.
  Future<(Map<String, Map<String, dynamic>>, String)> loadMeet(
      String meetId) async {
    final res = await _client.get(_db(meetId, '_all_docs', {
      'include_docs': 'true',
      'update_seq': 'true',
    })).timeout(const Duration(seconds: 40));
    _check(res, tr('meet {0}', [meetId]));
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    final docs = <String, Map<String, dynamic>>{};
    final rows = body['rows'];
    for (final row in rows is List ? rows.whereType<Map>() : const <Map>[]) {
      final doc = row['doc'];
      final id = asString(row['id']);
      if (doc is Map<String, dynamic> && id != null) docs[id] = doc;
    }
    return (docs, '${body['update_seq'] ?? 'now'}');
  }

  /// Waits up to [timeout] for changes after [since].
  /// Returns the changed (or deleted) documents and the new sequence.
  Future<(List<Map<String, dynamic>>, String)> pollChanges(
    String meetId,
    String since, {
    Duration timeout = const Duration(seconds: 25),
  }) async {
    final res = await _client
        .get(_db(meetId, '_changes', {
          'feed': 'longpoll',
          'since': since,
          'include_docs': 'true',
          'timeout': '${timeout.inMilliseconds}',
        }))
        .timeout(timeout + const Duration(seconds: 15));
    _check(res, 'changes');
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    final changed = <Map<String, dynamic>>[];
    final results = body['results'];
    for (final r in results is List ? results.whereType<Map>() : const <Map>[]) {
      if (r['deleted'] == true) {
        changed.add({'_id': r['id'], '_deleted': true});
      } else if (r['doc'] is Map<String, dynamic>) {
        changed.add(r['doc'] as Map<String, dynamic>);
      }
    }
    return (changed, '${body['last_seq'] ?? since}');
  }

  /// The meet's published schedule (its registration description), or
  /// null when it has none. One small request: only the entry document.
  Future<MeetSchedule?> fetchSchedule(String meetId, DateTime start) async {
    final res = await _client
        .get(_db(meetId, '_all_docs', {'include_docs': 'true', 'startkey': '"e"', 'endkey': '"f"'}))
        .timeout(const Duration(seconds: 15));
    _check(res, 'schedule');
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    for (final row in (body['rows'] as List? ?? const []).cast<Map>()) {
      final doc = row['doc'];
      if (doc is Map && '${doc['_id']}'.startsWith('e') && doc['description'] is String) {
        return MeetSchedule.parse(doc['description'] as String, start);
      }
    }
    return null;
  }

  /// Everything changed after [since], answered at once (no waiting).
  Future<(List<Map<String, dynamic>>, String)> changesSince(String meetId, String since) async {
    final res = await _client
        .get(_db(meetId, '_changes', {'since': since, 'include_docs': 'true'}))
        .timeout(const Duration(seconds: 8));
    _check(res, 'changes');
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    final changed = <Map<String, dynamic>>[];
    for (final r in (body['results'] as List? ?? const []).cast<Map>()) {
      if (r['deleted'] == true) {
        changed.add({'_id': r['id'], '_deleted': true});
      } else if (r['doc'] is Map<String, dynamic>) {
        changed.add(r['doc'] as Map<String, dynamic>);
      }
    }
    return (changed, '${body['last_seq'] ?? since}');
  }

  void _check(http.Response res, String what) {
    if (res.statusCode == 404) {
      throw LiftingCastException('LiftingCast has no $what (404).');
    }
    if (res.statusCode != 200) {
      throw LiftingCastException(
          tr('LiftingCast {0} failed ({1}).', [what, res.statusCode]));
    }
  }

  void close() => _client.close();
}

class LiftingCastException implements Exception {
  LiftingCastException(this.message);
  final String message;
  @override
  String toString() => message;
}
