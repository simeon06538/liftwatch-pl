import '../models/meet_models.dart';

/// "182.5 kg", "180 kg", "405 lb".
String fmtW(MeetState meet, double w) => '${fmtNum(w)} ${meet.unitLabel}';

String fmtNum(double w) =>
    w == w.roundToDouble() ? w.toStringAsFixed(0) : w.toStringAsFixed(1);

String fmtClock(Duration d) {
  final s = d.inSeconds.clamp(0, 5999);
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}
