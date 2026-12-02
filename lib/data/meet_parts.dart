import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/meet_models.dart';

/// Which separate meets (days, raw / equipped) each source meet turned out
/// to hold, remembered on the device.
///
/// LiftingCast's meet list says nothing about equipment, so the list can
/// only show a meet's raw and equipped lifters as two meets once the meet
/// has been opened (live, replay or results). From then on it does.
class MeetPartsMemory extends ChangeNotifier {
  MeetPartsMemory({this.prefs});

  /// The one the app uses (tests make their own).
  static final instance = MeetPartsMemory();

  SharedPreferences? prefs;
  static const storageKey = 'parts.v1';
  final _parts = <String, List<MeetPart>>{};
  bool _loaded = false;

  Future<void> load() async {
    if (_loaded) return;
    prefs ??= await SharedPreferences.getInstance();
    _loaded = true;
    final raw = prefs!.getString(storageKey);
    if (raw == null) return;
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      for (final e in j.entries) {
        _parts[e.key] = [for (final k in e.value as List) ?MeetPart.parse(k as String)];
      }
    } catch (_) {
      // A damaged entry is simply forgotten.
    }
    notifyListeners();
  }

  /// The parts of source meet [key] (a LiftingCast id, or `opl:<key>`), or
  /// empty when not known.
  List<MeetPart> partsOf(String key) => _parts[key] ?? const [];

  /// Remembers [parts] for [key]; only meets that split are kept.
  void remember(String key, List<MeetPart> parts) {
    final keep = parts.length > 1 ? List<MeetPart>.unmodifiable(parts) : const <MeetPart>[];
    if (listEquals(_parts[key] ?? const <MeetPart>[], keep)) return;
    if (keep.isEmpty) {
      _parts.remove(key);
    } else {
      _parts[key] = keep;
    }
    prefs?.setString(storageKey, jsonEncode({for (final e in _parts.entries) e.key: [for (final p in e.value) p.key]}));
    notifyListeners();
  }
}
