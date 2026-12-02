import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Appearance, language and feel, saved on the device.
class AppSettings extends ChangeNotifier {
  AppSettings([this._prefs]);

  SharedPreferences? _prefs;

  /// System (follows the phone), light or dark.
  ThemeMode themeMode = ThemeMode.system;

  /// The app's language; null = the phone's language.
  Locale? locale;

  /// Light taps under buttons, tabs and toggles.
  bool haptics = true;

  Future<void> load() async {
    _prefs ??= await SharedPreferences.getInstance();
    final p = _prefs!;
    themeMode = ThemeMode.values.firstWhere((m) => m.name == p.getString('settings.theme'), orElse: () => ThemeMode.system);
    final tag = p.getString('settings.locale');
    locale = tag == null || tag.isEmpty ? null : _parse(tag);
    haptics = p.getBool('settings.haptics') ?? true;
    notifyListeners();
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    themeMode = mode;
    notifyListeners();
    await _prefs?.setString('settings.theme', mode.name);
  }

  Future<void> setLocale(Locale? value) async {
    locale = value;
    notifyListeners();
    await _prefs?.setString('settings.locale', value?.toLanguageTag() ?? '');
  }

  Future<void> setHaptics(bool on) async {
    haptics = on;
    notifyListeners();
    await _prefs?.setBool('settings.haptics', on);
  }

  static Locale _parse(String tag) {
    final parts = tag.split(RegExp('[-_]'));
    return parts.length > 1 ? Locale(parts[0], parts[1]) : Locale(parts[0]);
  }
}

/// Haptic taps, off when the user turns them off in Settings.
class Haptic {
  Haptic._();

  static bool enabled = true;

  /// Tabs, chips, segmented choices.
  static void select() {
    if (enabled) HapticFeedback.selectionClick();
  }

  /// Buttons that do something (open, compare, watch).
  static void tap() {
    if (enabled) HapticFeedback.lightImpact();
  }

  /// A result or a warning that matters.
  static void heavy() {
    if (enabled) HapticFeedback.mediumImpact();
  }
}
