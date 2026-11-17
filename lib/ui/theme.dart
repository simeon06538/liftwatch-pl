import 'package:flutter/material.dart';

import '../models/meet_models.dart';

/// LiftWatch palette: chalk-white lights on iron-black glass.
class LW {
  LW._();

  static const bg = Color(0xFF07080D);
  static const text = Color(0xFFF2F3F7);
  static const text2 = Color(0xFFA2A8BC);
  static const text3 = Color(0xFF666C82);
  static const accent = Color(0xFF8B7CFF);
  static const accent2 = Color(0xFF3DDBFF);
  static const good = Color(0xFF3DDC97);
  static const white = Color(0xFFFFFFFF);
  static const red = Color(0xFFFF3B30);
  static const blue = Color(0xFF2F7BFF);
  static const yellow = Color(0xFFFFD23F);
  static const glassBorder = Color(0x1FFFFFFF);

  static const mesh = [
    Color(0xFF0B0B1A),
    Color(0xFF241056),
    Color(0xFF3B0F2E),
    Color(0xFF07263A),
  ];

  static Color card(CardColor c) => switch (c) {
        CardColor.red => red,
        CardColor.blue => blue,
        CardColor.yellow => yellow,
      };

  /// Stable color per team name.
  static Color team(String name) {
    if (name.trim().isEmpty) return text3;
    final h = name.toLowerCase().codeUnits.fold<int>(7, (a, b) => (a * 31 + b) & 0x7fffffff);
    return HSLColor.fromAHSL(1, (h % 360).toDouble(), 0.65, 0.62).toColor();
  }

  static const tabular = [FontFeature.tabularFigures()];

  static ThemeData theme() {
    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorSchemeSeed: accent,
      scaffoldBackgroundColor: bg,
    );
    return base.copyWith(
      textTheme: base.textTheme.apply(bodyColor: text, displayColor: text),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: Color(0xFF10121A),
        surfaceTintColor: Colors.transparent,
      ),
      chipTheme: base.chipTheme.copyWith(
        backgroundColor: const Color(0x14FFFFFF),
        side: const BorderSide(color: glassBorder),
        labelStyle: const TextStyle(color: text, fontSize: 12.5),
      ),
      dividerTheme: const DividerThemeData(color: glassBorder, space: 1),
    );
  }
}
