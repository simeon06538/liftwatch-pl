import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/meet_models.dart';

/// LiftWatch palette, in a dark ("chalk-white lights on iron-black glass")
/// and a light ("daylight on frosted glass") version.
///
/// Colours are read through getters so every screen follows the current
/// brightness; [LW.dark] is set by the app from the system setting or the
/// user's choice, and the whole tree rebuilds when it changes.
class LW {
  LW._();

  /// The brightness every colour below is for.
  static bool dark = true;

  static Color _pick(int darkValue, int lightValue) => Color(dark ? darkValue : lightValue);

  static Color get bg => _pick(0xFF07080D, 0xFFF2F3F8);
  static Color get text => _pick(0xFFF2F3F7, 0xFF11131A);
  static Color get text2 => _pick(0xFFA2A8BC, 0xFF4A5066);
  static Color get text3 => _pick(0xFF666C82, 0xFF7A8097);
  static Color get accent => _pick(0xFF8B7CFF, 0xFF5B4BE8);
  static Color get accent2 => _pick(0xFF3DDBFF, 0xFF0A84B0);
  static Color get good => _pick(0xFF3DDC97, 0xFF0F9D63);
  static Color get red => _pick(0xFFFF3B30, 0xFFD92A20);
  static Color get blue => _pick(0xFF2F7BFF, 0xFF1E5FE0);
  static Color get yellow => _pick(0xFFFFD23F, 0xFFB57A00);
  static Color get orange => _pick(0xFFFF9F43, 0xFFD9700F);
  static Color get glassBorder => _pick(0x1FFFFFFF, 0x1A0B1020);

  /// The referee's white light itself: white in both themes.
  static const whiteLight = Color(0xFFFFFFFF);

  /// Words and outlines for a good lift ("GOOD LIFT"): white on dark,
  /// ink on light (white words would vanish on a light page).
  static Color get goodInk => _pick(0xFFFFFFFF, 0xFF11131A);

  /// Kept for the white light and good-lift accents.
  static Color get white => goodInk;

  /// A light that is not lit yet.
  static Color get lightOff => _pick(0xFF1A1D28, 0xFFE3E5EC);
  static Color get lightOffBorder => _pick(0x33FFFFFF, 0x33101528);

  /// A faint fill or line on glass (tracks, chips, grid lines).
  static Color faint([double alpha = 0.08]) => (dark ? const Color(0xFFFFFFFF) : const Color(0xFF0B1020)).withValues(alpha: alpha);

  static Color get sheet => _pick(0xFF10121A, 0xFFFAFAFD);
  static Color get navBar => _pick(0xCC0E1018, 0xE6FFFFFF);

  static List<Color> get mesh => dark
      ? const [Color(0xFF0B0B1A), Color(0xFF241056), Color(0xFF3B0F2E), Color(0xFF07263A)]
      : const [Color(0xFFEDEBFF), Color(0xFFD9D2FF), Color(0xFFFFE1EB), Color(0xFFD6F0FF)];

  /// Colour of the wash over the moving background.
  static Color get meshWash => dark ? const Color(0xFF000000) : const Color(0xFFFFFFFF);

  /// Referee card colours: the card's own colour in both themes.
  static Color card(CardColor c) => switch (c) {
    CardColor.red => const Color(0xFFFF3B30),
    CardColor.blue => const Color(0xFF2F7BFF),
    CardColor.yellow => const Color(0xFFFFD23F),
  };

  /// Stable color per team name.
  static Color team(String name) {
    if (name.trim().isEmpty) return text3;
    final h = name.toLowerCase().codeUnits.fold<int>(7, (a, b) => (a * 31 + b) & 0x7fffffff);
    return HSLColor.fromAHSL(1, (h % 360).toDouble(), 0.65, dark ? 0.62 : 0.45).toColor();
  }

  static const tabular = [FontFeature.tabularFigures()];

  /// Material theme for [brightness]. Page transitions and scrolling follow
  /// the platform (iOS slides and bounces, Android zooms), so nothing feels
  /// like a web page.
  static bool get _apple => !kIsWeb && (defaultTargetPlatform == TargetPlatform.iOS || defaultTargetPlatform == TargetPlatform.macOS);

  static ThemeData theme([Brightness brightness = Brightness.dark]) {
    final was = dark;
    dark = brightness == Brightness.dark;
    try {
      final base = ThemeData(
        useMaterial3: true,
        brightness: brightness,
        colorSchemeSeed: accent,
        scaffoldBackgroundColor: bg,
        // iPhone and iPad buttons dim when pressed; no ripple.
        splashFactory: _apple ? NoSplash.splashFactory : InkSparkle.splashFactory,
        pageTransitionsTheme: const PageTransitionsTheme(
          builders: {
            TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
            TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
            TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
          },
        ),
      );
      return base.copyWith(
        textTheme: base.textTheme.apply(bodyColor: text, displayColor: text),
        appBarTheme: AppBarTheme(
          backgroundColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
          centerTitle: false,
          systemOverlayStyle: dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
        ),
        bottomSheetTheme: BottomSheetThemeData(
          backgroundColor: sheet,
          surfaceTintColor: Colors.transparent,
          showDragHandle: true,
          // Sheets stay phone-width on tablets and unfolded foldables.
          constraints: const BoxConstraints(maxWidth: 640),
        ),
        chipTheme: base.chipTheme.copyWith(
          backgroundColor: faint(0.08),
          side: BorderSide(color: glassBorder),
          labelStyle: TextStyle(color: text, fontSize: 12.5),
        ),
        dividerTheme: DividerThemeData(color: glassBorder, space: 1),
        snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
        cupertinoOverrideTheme: CupertinoThemeData(brightness: brightness, primaryColor: accent),
      );
    } finally {
      dark = was;
    }
  }
}
