import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../engine/lifting_order.dart';
import '../models/card_rules.dart';
import '../models/meet_models.dart';
import 'format.dart';
import 'theme.dart';

import '../l10n/l10n.dart';

/// Frosted glass panel.
class Glass extends StatelessWidget {
  const Glass({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.radius = 22, this.tint, this.borderColor});

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final Color? tint;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(radius);
    return ClipRRect(
      borderRadius: r,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            borderRadius: r,
            border: Border.all(color: borderColor ?? LW.glassBorder),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                (tint ?? Colors.white).withValues(alpha: tint == null ? (LW.dark ? 0.09 : 0.62) : (LW.dark ? 0.16 : 0.22)),
                (tint ?? Colors.white).withValues(alpha: tint == null ? (LW.dark ? 0.03 : 0.40) : (LW.dark ? 0.05 : 0.10)),
              ],
            ),
          ),
          child: child,
        ),
      ),
    );
  }
}

/// One referee light: white = good lift, red = no lift.
class RefLight extends StatelessWidget {
  const RefLight({super.key, required this.decision, this.size = 54});

  final RefDecision? decision;
  final double size;

  @override
  Widget build(BuildContext context) {
    final good = decision?.good;
    final color = good == null ? LW.lightOff : (good ? LW.whiteLight : LW.red);
    final light = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: color,
        border: Border.all(
          // A white light needs an outline to show on a light page.
          color: good == null ? LW.lightOffBorder : (good && !LW.dark ? const Color(0xFFB9BDCB) : color.withValues(alpha: 0.9)),
          width: 2,
        ),
        boxShadow: good == null
            ? null
            : [
                BoxShadow(color: color.withValues(alpha: 0.75), blurRadius: size * 0.5, spreadRadius: 1),
                BoxShadow(color: color.withValues(alpha: 0.35), blurRadius: size, spreadRadius: size * 0.08),
              ],
      ),
    );
    if (good == null) return light;
    return light
        .animate(key: ValueKey(good))
        .scale(begin: const Offset(0.6, 0.6), duration: 260.ms, curve: Curves.easeOutBack)
        .fadeIn(duration: 160.ms);
  }
}

/// Small colored referee card.
class CardChip extends StatelessWidget {
  const CardChip({super.key, required this.card, this.width = 12, this.height = 16});

  final CardColor card;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) => Container(
    width: width,
    height: height,
    margin: const EdgeInsets.symmetric(horizontal: 1.5),
    decoration: BoxDecoration(
      color: LW.card(card),
      borderRadius: BorderRadius.circular(2.5),
      boxShadow: [BoxShadow(color: LW.card(card).withValues(alpha: 0.5), blurRadius: 6)],
    ),
  );
}

/// Left / head / right lights with the cards under each red light.
class LightsRow extends StatelessWidget {
  const LightsRow({super.key, required this.decisions, this.size = 54, this.showLabels = true});

  final Map<RefPosition, RefDecision> decisions;
  final double size;
  final bool showLabels;

  @override
  Widget build(BuildContext context) {
    return Row(
      // Left, head, right as the referees sit, in every language (right to
      // left included): the lights board is physical, not text.
      textDirection: TextDirection.ltr,
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        for (final pos in RefPosition.values)
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              RefLight(decision: decisions[pos], size: size),
              SizedBox(height: size * 0.18),
              SizedBox(
                height: size * 0.34,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final c in decisions[pos]?.cards ?? const <CardColor>{})
                      CardChip(card: c, width: size * 0.2, height: size * 0.3).animate().slideY(begin: 0.6, duration: 240.ms).fadeIn(),
                  ],
                ),
              ),
              if (showLabels) Text(pos.label.toUpperCase(), style: TextStyle(color: LW.text3, fontSize: 10, letterSpacing: 1.2)),
            ],
          ),
      ],
    );
  }
}

/// Three tiny dots summarising an attempt's lights.
class MiniLights extends StatelessWidget {
  const MiniLights({super.key, required this.attempt, this.size = 6});

  final Attempt attempt;
  final double size;

  @override
  Widget build(BuildContext context) => Row(
    textDirection: TextDirection.ltr,
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final p in RefPosition.values)
        Container(
          width: size,
          height: size,
          margin: const EdgeInsets.symmetric(horizontal: 0.8),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: switch (attempt.decisions[p]?.good) {
              true => LW.whiteLight,
              false => LW.red,
              null => LW.lightOffBorder,
            },
            border: LW.dark ? null : Border.all(color: const Color(0x33101528), width: 0.8),
          ),
        ),
    ],
  );
}

/// Attempt weight cell used in grids and the lifter sheet.
class AttemptCell extends StatelessWidget {
  const AttemptCell({super.key, required this.attempt, this.compact = false});

  final Attempt? attempt;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final a = attempt;
    final bg = switch (a?.result) {
      LiftResult.good => LW.good.withValues(alpha: 0.16),
      LiftResult.bad => LW.red.withValues(alpha: 0.16),
      _ => Colors.transparent,
    };
    final fg = switch (a?.result) {
      LiftResult.good => LW.good,
      LiftResult.bad => const Color(0xFFFF7A70),
      _ => a?.declared == true ? LW.text : LW.text3,
    };
    return Container(
      padding: EdgeInsets.symmetric(vertical: compact ? 5 : 7, horizontal: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: a?.done == false && a?.declared == true ? LW.glassBorder : Colors.transparent),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            a?.declared == true ? fmtNum(a!.weight!) : '—',
            style: TextStyle(
              color: fg,
              fontWeight: FontWeight.w700,
              fontSize: compact ? 12.5 : 14,
              fontFeatures: LW.tabular,
              decoration: a?.result == LiftResult.bad ? TextDecoration.lineThrough : null,
              decorationColor: fg,
            ),
          ),
          if (!compact && a != null && a.done) ...[const SizedBox(height: 3), MiniLights(attempt: a, size: 5)],
        ],
      ),
    );
  }
}

/// "3 OUT" style badge.
class OutBadge extends StatelessWidget {
  const OutBadge({super.key, required this.out, this.estimated = false, this.big = false, this.session});

  final int? out;
  final bool estimated;
  final bool big;

  /// Shown instead of a count when the lifter is in a later session
  /// ("SESSION 4"): the count would run across a break.
  final String? session;

  @override
  Widget build(BuildContext context) {
    if (session != null) {
      return Container(
        padding: EdgeInsets.symmetric(horizontal: big ? 14 : 8, vertical: big ? 10 : 5),
        decoration: BoxDecoration(
          color: LW.text3.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(big ? 16 : 10),
          border: Border.all(color: LW.text3.withValues(alpha: 0.45)),
        ),
        child: Text(
          session!.toUpperCase(),
          style: TextStyle(color: LW.text2, fontWeight: FontWeight.w900, fontSize: big ? 14 : 10, letterSpacing: 1),
        ),
      );
    }
    final color = switch (out) {
      0 => LW.good,
      1 => LW.yellow,
      2 => LW.orange,
      null => LW.text3,
      _ => LW.accent2,
    };
    final number = out == null ? '✓' : (out! <= 2 ? '' : '${estimated ? '~' : ''}$out');
    final label = switch (out) {
      null => tr('DONE'),
      0 => tr('LIFTING'),
      1 => tr('ON DECK'),
      2 => tr('IN THE HOLE'),
      _ => tr('OUT'),
    };
    return Container(
      padding: EdgeInsets.symmetric(horizontal: big ? 14 : 8, vertical: big ? 8 : 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(big ? 16 : 10),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          if (number.isNotEmpty) ...[
            Text(
              number,
              style: TextStyle(color: color, fontWeight: FontWeight.w900, fontSize: big ? 30 : 15, fontFeatures: LW.tabular),
            ),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: big ? 12 : 10, letterSpacing: 1),
          ),
        ],
      ),
    );
  }
}

/// Plates on one sleeve of the bar for a given weight (kg, IPF colors).
class BarLoading extends StatelessWidget {
  const BarLoading({super.key, required this.weight, this.barAndCollars = 25, this.kg = true});

  final double weight;
  final double barAndCollars;
  final bool kg;

  static final _plates = <(double, Color, double)>[
    (25, LW.red, 1.0),
    (20, LW.blue, 0.94),
    (15, LW.yellow, 0.82),
    (10, LW.good, 0.7),
    (5, LW.whiteLight, 0.55),
    (2.5, Color(0xFF2B2E3A), 0.46),
    (1.25, Color(0xFFC0C4CF), 0.38),
    (0.5, Color(0xFFC0C4CF), 0.32),
    (0.25, Color(0xFFC0C4CF), 0.28),
  ];

  List<(double, Color, double)> get perSide {
    var side = ((kg ? weight : weight / 2.20462) - barAndCollars) / 2;
    final out = <(double, Color, double)>[];
    for (final p in _plates) {
      while (side >= p.$1 - 1e-6 && out.length < 14) {
        out.add(p);
        side -= p.$1;
      }
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final plates = perSide;
    return SizedBox(
      height: 64,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(width: 64, height: 6, decoration: _bar),
          Container(width: 6, height: 22, color: const Color(0xFF9AA0B4)),
          for (final p in plates)
            Container(
              width: p.$1 >= 10 ? 9 : 6,
              height: 62 * p.$3,
              margin: const EdgeInsets.symmetric(horizontal: 0.8),
              decoration: BoxDecoration(
                color: p.$2,
                borderRadius: BorderRadius.circular(2),
                boxShadow: [BoxShadow(color: p.$2.withValues(alpha: 0.35), blurRadius: 6)],
              ),
            ),
          Container(width: 5, height: 14, color: const Color(0xFFC0C4CF)),
          Container(width: 22, height: 6, decoration: _bar),
        ],
      ),
    );
  }

  static final _bar = BoxDecoration(
    borderRadius: BorderRadius.circular(3),
    gradient: const LinearGradient(colors: [Color(0xFF8E94A6), Color(0xFFD6DAE4), Color(0xFF8E94A6)]),
  );
}

/// Countdown ring for the platform clock.
class ClockRing extends StatelessWidget {
  const ClockRing({super.key, required this.remaining, required this.total, required this.running});

  final Duration remaining;
  final Duration total;
  final bool running;

  @override
  Widget build(BuildContext context) {
    final frac = total.inMilliseconds == 0 ? 0.0 : remaining.inMilliseconds / total.inMilliseconds;
    final color = !running ? LW.text3 : (remaining.inSeconds <= 10 ? LW.red : LW.accent2);
    return SizedBox(
      width: 64,
      height: 64,
      child: CustomPaint(
        painter: _RingPainter(frac.clamp(0, 1), color),
        child: Center(
          child: Text(
            fmtClock(remaining),
            style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: 15, fontFeatures: LW.tabular),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.frac, this.color);
  final double frac;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final bg = Paint()
      ..color = LW.faint(0.13)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4;
    final fg = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect.deflate(3), 0, math.pi * 2, false, bg);
    canvas.drawArc(rect.deflate(3), -math.pi / 2, math.pi * 2 * frac, false, fg);
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.frac != frac || old.color != color;
}

class TeamDot extends StatelessWidget {
  const TeamDot({super.key, required this.team, this.size = 8});
  final String team;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(color: LW.team(team), shape: BoxShape.circle),
  );
}

class LifterAvatar extends StatelessWidget {
  const LifterAvatar({super.key, required this.lifter, this.size = 40, this.watched = false});
  final Lifter lifter;
  final double size;
  final bool watched;

  @override
  Widget build(BuildContext context) {
    final c = LW.team(lifter.team);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(colors: [c.withValues(alpha: 0.9), c.withValues(alpha: 0.45)]),
        border: Border.all(color: watched ? LW.yellow : LW.faint(0.24), width: watched ? 2 : 1),
      ),
      alignment: Alignment.center,
      child: Text(
        lifter.initials,
        style: TextStyle(fontWeight: FontWeight.w800, fontSize: size * 0.36, color: Colors.white),
      ),
    );
  }
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 18, 4, 8),
    child: Row(
      children: [
        Expanded(
          child: Text(
            text.toUpperCase(),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: LW.text2, fontSize: 11.5, fontWeight: FontWeight.w700, letterSpacing: 1.4),
          ),
        ),
        ?trailing,
      ],
    ),
  );
}

/// Result banner text for an attempt (with card reasons when it failed).
String resultText(Attempt a, {required String federation}) {
  if (!a.done) return '';
  if (a.juryOverride) return a.isGood ? tr('GOOD LIFT · jury overturned') : tr('NO LIFT · jury overturned');
  if (a.isGood) return tr('GOOD LIFT · {0}–{1}', [a.whiteLights, a.redLights]);
  final cards = a.cards;
  final why = cards.isEmpty ? '' : ' · ${CardRules.reasonIn(federation, a.lift, cards.first)}';
  return tr('NO LIFT · {0}–{1}{2}', [a.redLights, a.whiteLights, why]);
}

String outText(int? out, {bool estimated = false}) {
  if (out == null) return tr('Done');
  if (out <= 2) return LiftingOrder.outLabel(out).toLowerCase();
  return '${estimated ? '~' : ''}${tr('{0} out', [out])}';
}
