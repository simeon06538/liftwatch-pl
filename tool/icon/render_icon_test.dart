// Draws the LiftWatch app icon at every size the iPhone/iPad and Android
// builds need, as raw RGBA, for tool/icon/make_icons.py to save as PNGs.
//
//   flutter test tool/icon/render_icon_test.dart
//   python tool/icon/make_icons.py
//
// The icon: three referee lights (white, white, red) over a barbell loaded
// with red, blue and yellow plates, on LiftWatch's dark purple. Full bleed,
// no transparency (the App Store rejects icons with an alpha channel).
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const sizes = [20, 29, 40, 48, 58, 60, 72, 76, 80, 87, 96, 120, 144, 152, 167, 180, 192, 1024];

void paintIcon(Canvas canvas, double s) {
  canvas.scale(s / 1024);
  const full = Rect.fromLTWH(0, 0, 1024, 1024);
  canvas.drawRect(
    full,
    Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF2C1763), Color(0xFF0B0A18)],
      ).createShader(full),
  );
  canvas.drawCircle(
    const Offset(512, 470),
    430,
    Paint()
      ..shader = const RadialGradient(colors: [Color(0x557B5CFF), Color(0x007B5CFF)]).createShader(
        Rect.fromCircle(center: const Offset(512, 470), radius: 430),
      ),
  );

  // Referee lights.
  void light(double x, Color c) {
    canvas.drawCircle(Offset(x, 330), 96, Paint()..color = c.withValues(alpha: 0.28));
    canvas.drawCircle(Offset(x, 330), 70, Paint()..color = c);
  }

  light(322, const Color(0xFFF4F5F8));
  light(512, const Color(0xFFF4F5F8));
  light(702, const Color(0xFFFF3B4C));

  // Barbell: bar, sleeves, plates (red 25, blue 20, yellow 15) and collars.
  const y = 650.0;
  final bar = Paint()..color = const Color(0xFFD6D9E2);
  canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTRB(96, y - 14, 928, y + 14), const Radius.circular(14)), bar);
  void plate(double cx, double h, double w, Color c) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(cx, y), width: w, height: h), const Radius.circular(14)),
      Paint()..color = c,
    );
  }

  for (final side in [-1.0, 1.0]) {
    double x(double fromCentre) => 512 + side * fromCentre;
    plate(x(214), 322, 60, const Color(0xFFE8303C)); // red
    plate(x(280), 286, 52, const Color(0xFF2F6BEA)); // blue
    plate(x(338), 244, 44, const Color(0xFFF4C430)); // yellow
    plate(x(176), 96, 22, const Color(0xFFB9BDC8)); // collar
  }
}

void main() {
  test('render the app icon', () async {
    final out = Directory('build/icon')..createSync(recursive: true);
    for (final s in sizes) {
      final recorder = ui.PictureRecorder();
      paintIcon(Canvas(recorder), s.toDouble());
      final image = await recorder.endRecording().toImage(s, s);
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      File('${out.path}/icon_$s.rgba').writeAsBytesSync(data!.buffer.asUint8List());
    }
  });
}
