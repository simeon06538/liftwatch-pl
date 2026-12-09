import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../models/meet_models.dart';
import '../state/meet_feed.dart';
import 'opl_meets.dart';
import 'safe_text.dart';

import '../l10n/l10n.dart';
/// One name on a roster someone pasted or linked.
class RosterEntry {
  const RosterEntry({required this.name, this.gender = '', this.weightClass = '', this.team = ''});

  final String name;

  /// 'M', 'F' or '' (filled in from OpenPowerlifting when scouted).
  final String gender;
  final String weightClass;
  final String team;

  Map<String, String> toJson() => {
        'n': name,
        if (gender.isNotEmpty) 'g': gender,
        if (weightClass.isNotEmpty) 'c': weightClass,
        if (team.isNotEmpty) 't': team,
      };

  static RosterEntry fromJson(Map<String, Object?> j) => RosterEntry(
        name: j['n'] as String? ?? '',
        gender: j['g'] as String? ?? '',
        weightClass: j['c'] as String? ?? '',
        team: j['t'] as String? ?? '',
      );

  Lifter toLifter(String id, int lot, String platformId) => Lifter(
        id: id,
        name: name,
        gender: gender,
        team: team,
        division: 'Open',
        weightClass: weightClass,
        lot: lot,
        platformId: platformId,
        imported: true,
      );
}

/// A roster saved on the device, for a meet that is not on LiftingCast.
class RosterDraft {
  const RosterDraft({required this.id, required this.name, required this.entries, this.date = '', this.federation = ''});

  final String id;
  final String name;
  final String date;
  final String federation;
  final List<RosterEntry> entries;

  Map<String, Object?> toJson() => {
        'i': id, 'n': name, 'd': date, 'f': federation, //
        'e': [for (final e in entries) e.toJson()],
      };

  static RosterDraft fromJson(Map<String, Object?> j) => RosterDraft(
        id: j['i'] as String? ?? '',
        name: j['n'] as String? ?? '',
        date: j['d'] as String? ?? '',
        federation: j['f'] as String? ?? '',
        entries: [for (final e in (j['e'] as List? ?? const []).cast<Map<String, Object?>>()) RosterEntry.fromJson(e)],
      );

  MeetState toMeetState() {
    const platform = 'roster';
    return MeetState(
      id: id,
      name: name,
      source: MeetSource.roster,
      date: date,
      federation: federation,
      lifters: {
        for (var i = 0; i < entries.length; i++) 'r$i': entries[i].toLifter('r$i', i + 1, platform),
      },
      platforms: const [PlatformState(id: platform, name: 'Roster')],
      scoring: ScoringFormulaX.forMeet(name, federation),
      note: tr('Roster you imported. Forecasts come from each lifter\'s OpenPowerlifting history.'),
    );
  }
}

/// Turns a pasted list, a CSV or a web page into roster entries.
class RosterParser {
  RosterParser._();

  static const maxEntries = 400;

  static final _classPattern = RegExp(r'^(?:[-uU]?\s*)?(\d{2,3}(?:\.\d)?\+?)\s*(?:kg|KG|lbs?)?$');
  static final _sexPattern = RegExp(r'^(m|f|male|female|men|women|man|woman|mens|womens)$', caseSensitive: false);
  static final _nameWord = RegExp(r"^[A-Za-zÀ-ÖØ-öø-ÿĀ-žŁłŃńŚśŹźŻż'’.\-]+$");

  /// Entries from text: one lifter per line, with optional class, sex and
  /// team in other columns (tab, comma, semicolon, pipe or " - ").
  /// A CSV header row with a "name" column is used when present.
  static List<RosterEntry> parse(String input) {
    // Pasted or fetched text: no hidden characters (they could disguise a name).
    input = stripHidden(input);
    final lines = input.split(RegExp(r'\r?\n')).map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
    if (lines.isEmpty) return const [];
    final out = <RosterEntry>[];
    final seen = <String>{};
    void add(RosterEntry e) {
      final key = e.name.toLowerCase();
      if (out.length < maxEntries && seen.add(key)) out.add(e);
    }

    // CSV / TSV with a header.
    final header = _split(lines.first).map((h) => h.toLowerCase().trim()).toList();
    final nameCol = header.indexWhere((h) => h == 'name' || h == 'lifter' || h == 'athlete' || h == 'full name');
    if (nameCol >= 0) {
      int col(List<String> keys) => header.indexWhere((h) => keys.any(h.contains));
      final sexCol = col(['sex', 'gender']);
      final classCol = col(['class', 'weight class', 'category']);
      final teamCol = col(['team', 'club', 'nation', 'country', 'school']);
      for (final line in lines.skip(1)) {
        final cells = _split(line);
        String at(int i) => i >= 0 && i < cells.length ? cells[i].trim() : '';
        final name = _cleanName(at(nameCol));
        if (name == null) continue;
        add(RosterEntry(name: name, gender: _sex(at(sexCol)), weightClass: _class(at(classCol)), team: cleanText(at(teamCol))));
      }
      return out;
    }

    for (final line in lines) {
      final cells = _split(line.replaceFirst(RegExp(r'^(\d+[.)]|[-*•·])\s+'), ''));
      String? name;
      var gender = '', cls = '', team = '';
      for (final raw in cells) {
        final c = raw.trim();
        if (c.isEmpty) continue;
        if (cls.isEmpty && _classPattern.hasMatch(c)) {
          cls = _class(c);
        } else if (gender.isEmpty && _sexPattern.hasMatch(c)) {
          gender = _sex(c);
        } else if (name == null && _cleanName(c) != null) {
          name = _cleanName(c);
        } else if (team.isEmpty && name != null) {
          team = c;
        }
      }
      if (name != null) add(RosterEntry(name: name, gender: gender, weightClass: cls, team: cleanText(team)));
    }
    return out;
  }

  /// Visible text of a web page, one table row or list item per line with
  /// cells separated by tabs.
  static String htmlToText(String html) {
    var s = html
        .replaceAll(RegExp(r'<(script|style|noscript|svg|head)[^>]*>.*?</\1>', dotAll: true, caseSensitive: false), ' ')
        .replaceAll(RegExp(r'<!--.*?-->', dotAll: true), ' ');
    s = s
        .replaceAll(RegExp(r'</t[dh]>', caseSensitive: false), '\t')
        .replaceAll(RegExp(r'<(br|/tr|/li|/p|/div|/h\d|/option)[^>]*>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'<[^>]*>'), ' ');
    s = OplMeetsClient.decodeEntities(s);
    return s
        .split('\n')
        .map((l) => l.replaceAll(RegExp(r'[  ]+'), ' ').replaceAll(RegExp(r' *\t *'), '\t').trim())
        .where((l) => l.replaceAll('\t', '').trim().isNotEmpty)
        .join('\n');
  }

  static List<String> _split(String line) {
    if (line.contains('\t')) return line.split('\t');
    if (line.contains('|')) return line.split('|');
    if (line.contains(';')) return line.split(';');
    if (line.contains(',')) return line.split(',');
    if (line.contains(' - ')) return line.split(' - ');
    if (line.contains(' – ')) return line.split(' – ');
    // "Will Ball 93" / "Will Ball (USA) 93kg": peel trailing tokens off.
    final m = RegExp(r'^(.*?)(?:\s+\(([^)]*)\))?(?:\s+(-?\d{2,3}(?:\.\d)?\+?\s*(?:kg|KG)?))?$').firstMatch(line);
    if (m == null) return [line];
    return [m.group(1)!, if (m.group(2) != null) m.group(2)!, if (m.group(3) != null) m.group(3)!];
  }

  /// A plausible person's name (2–5 words of letters), or null.
  static String? _cleanName(String s) {
    final words = s.replaceAll(RegExp(r'\s+'), ' ').trim().split(' ').where((w) => w.isNotEmpty).toList();
    if (words.length < 2 || words.length > 5) return null;
    if (!words.every(_nameWord.hasMatch)) return null;
    if (!words.any((w) => w.length > 1 && w[0] == w[0].toUpperCase() && w[0] != w[0].toLowerCase())) return null;
    const junk = {'the', 'and', 'for', 'with', 'from', 'about', 'home', 'menu', 'login', 'sign', 'privacy', 'terms', 'contact', 'results', 'news'};
    if (words.any((w) => junk.contains(w.toLowerCase()))) return null;
    final name = words.join(' ');
    // ALL CAPS → Title Case.
    if (name == name.toUpperCase()) {
      return words.map((w) => w[0] + w.substring(1).toLowerCase()).join(' ');
    }
    return name;
  }

  static String _sex(String s) {
    final v = s.trim().toLowerCase();
    if (v.isEmpty) return '';
    if (v.startsWith('f') || v.startsWith('w')) return 'F';
    if (v.startsWith('m')) return 'M';
    return '';
  }

  static String _class(String s) =>
      (RegExp(r'(\d{2,3}(?:\.\d)?\+?)').firstMatch(s)?.group(1) ?? '').replaceAll(RegExp(r'\.0$'), '');
}

/// Downloads a roster page. The web build goes through the `/fetch` proxy
/// of `tool/serve_web.mjs` (other sites send no CORS headers).
class RosterFetcher {
  RosterFetcher({http.Client? client}) : _client = client ?? http.Client();
  final http.Client _client;

  /// Most bytes read from a linked page.
  static const maxBytes = 3 * 1024 * 1024;

  Future<String> fetchText(String url) async {
    final uri = Uri.tryParse(url.trim());
    if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https') || uri.host.isEmpty) {
      throw const FormatException('Paste a full http(s):// link');
    }
    final target = kIsWeb ? Uri.parse('${Uri.base.origin}/fetch').replace(queryParameters: {'url': uri.toString()}) : uri;
    final req = http.Request('GET', target)..headers['User-Agent'] = 'LiftWatch roster import';
    final res = await _client.send(req).timeout(const Duration(seconds: 25));
    if (res.statusCode != 200) throw http.ClientException('The page returned ${res.statusCode}');
    final type = res.headers['content-type'] ?? '';
    if (type.contains('pdf')) throw const FormatException('That link is a PDF. Copy the names from it and paste them instead.');
    // A line-up page is a few hundred kB at most: stop reading past 3 MB so
    // a huge (or endless) download cannot exhaust the phone's memory.
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in res.stream.timeout(const Duration(seconds: 25))) {
      bytes.add(chunk);
      if (bytes.length > maxBytes) break;
    }
    final body = utf8.decode(bytes.takeBytes(), allowMalformed: true);
    return type.contains('html') || body.trimLeft().startsWith('<') ? RosterParser.htmlToText(body) : body;
  }

  void close() => _client.close();
}

/// A roster with no live feed: the lifters, scouted from OpenPowerlifting.
class RosterFeed implements MeetFeed {
  RosterFeed(this.draft);

  final RosterDraft draft;
  final _states = StreamController<MeetState>.broadcast();
  MeetState? _current;

  @override
  Stream<MeetState> get states => _states.stream;
  @override
  MeetState? get current => _current;
  @override
  String get status => 'Roster';
  @override
  bool get isLive => false;
  @override
  List<String> get suggestedWatch => const [];
  @override
  String? get suggestedQtMeet => null;

  @override
  Future<void> start() async {
    _current = draft.toMeetState();
    _states.add(_current!);
  }

  @override
  void dispose() => _states.close();
}
