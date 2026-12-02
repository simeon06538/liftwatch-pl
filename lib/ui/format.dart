import '../l10n/l10n.dart';
import '../models/meet_models.dart';

/// "182.5 kg", "180 kg", "405 lb".
String fmtW(MeetState meet, double w) => '${fmtNum(w)} ${meet.unitLabel}';

String fmtNum(double w) => w == w.roundToDouble() ? w.toStringAsFixed(0) : fmtDec(w, 1);

/// [v] with [digits] decimals and the language's decimal mark ("182,5").
String fmtDec(double v, int digits) {
  final s = v.toStringAsFixed(digits);
  return decimalMark == '.' ? s : s.replaceAll('.', decimalMark);
}

String fmtClock(Duration d) {
  final s = d.inSeconds.clamp(0, 5999);
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}
