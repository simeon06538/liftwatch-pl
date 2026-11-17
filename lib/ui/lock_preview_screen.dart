import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../lockscreen/widget_snapshot.dart';
import 'app.dart';
import 'theme.dart';

/// Shows exactly what the lock-screen widget / Live Activity / Android
/// notification display, driven by the same [WidgetSnapshot].
class LockPreviewScreen extends StatefulWidget {
  const LockPreviewScreen({super.key});

  @override
  State<LockPreviewScreen> createState() => _LockPreviewScreenState();
}

class _LockPreviewScreenState extends State<LockPreviewScreen> {
  bool _ios = true;

  @override
  Widget build(BuildContext context) {
    final c = MeetScope.of(context);
    final s = WidgetSnapshot.fromController(c);
    final now = DateTime.now();
    final time = '${now.hour % 12 == 0 ? 12 : now.hour % 12}:${now.minute.toString().padLeft(2, '0')}';
    const days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
    const months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];

    return Scaffold(
      body: Stack(
        children: [
          const MeshBackground(dim: 0.55),
          SafeArea(
            child: Column(
              children: [
                Row(
                  children: [
                    IconButton(
                      icon: const Icon(Icons.arrow_back_rounded),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                    const Spacer(),
                    SegmentedButton<bool>(
                      segments: const [
                        ButtonSegment(value: true, label: Text('iOS')),
                        ButtonSegment(value: false, label: Text('Android')),
                      ],
                      selected: {_ios},
                      onSelectionChanged: (v) => setState(() => _ios = v.first),
                    ),
                    const SizedBox(width: 12),
                  ],
                ),
                const SizedBox(height: 8),
                const Icon(Icons.lock_rounded, size: 18, color: Colors.white70),
                const SizedBox(height: 6),
                Text('${days[now.weekday - 1]}, ${months[now.month - 1]} ${now.day}',
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: Colors.white70)),
                Text(time,
                    style: const TextStyle(fontSize: 86, fontWeight: FontWeight.w800, height: 1.05, fontFeatures: LW.tabular)),
                if (s != null && _ios) _AccessoryWidget(s: s),
                const Spacer(),
                if (s == null)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('Pick "My lifter" on the Watch tab to fill the lock screen.',
                        textAlign: TextAlign.center, style: TextStyle(color: LW.text2)),
                  )
                else if (_ios)
                  _LiveActivity(s: s)
                else ...[
                  _AndroidNotification(s: s),
                  const SizedBox(height: 10),
                  _AndroidWidget(s: s),
                ],
                const SizedBox(height: 24),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

Color _outColor(int out) => switch (out) {
      0 => LW.good,
      1 => LW.yellow,
      2 => const Color(0xFFFF9F43),
      < 0 => LW.text3,
      _ => LW.accent2,
    };

String _bigOut(WidgetSnapshot s) => s.out < 0 ? '✓' : (s.out <= 2 ? s.outLabel : '${s.estimated ? '~' : ''}${s.out}');

/// iOS lock-screen accessory (rectangular) widget under the clock.
class _AccessoryWidget extends StatelessWidget {
  const _AccessoryWidget({required this.s});
  final WidgetSnapshot s;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.fitness_center_rounded, size: 16),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${s.lifterName} · ${s.out < 0 ? 'done' : s.out <= 2 ? s.outLabel.toLowerCase() : '${s.out} out'}',
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
              Text(s.nextLabel, style: const TextStyle(fontSize: 12, color: Colors.white70)),
            ],
          ),
        ],
      ),
    );
  }
}

class _Lights extends StatelessWidget {
  const _Lights({required this.lights, this.size = 14});
  final String lights;
  final double size;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final ch in lights.split(''))
            Container(
              width: size,
              height: size,
              margin: const EdgeInsets.symmetric(horizontal: 2),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: ch == 'W' ? Colors.white : (ch == 'R' ? LW.red : const Color(0x33FFFFFF)),
                boxShadow: ch == '-'
                    ? null
                    : [BoxShadow(color: (ch == 'W' ? Colors.white : LW.red).withValues(alpha: 0.7), blurRadius: 8)],
              ),
            ),
        ],
      );
}

/// iOS Live Activity banner at the bottom of the lock screen.
class _LiveActivity extends StatelessWidget {
  const _LiveActivity({required this.s});
  final WidgetSnapshot s;

  @override
  Widget build(BuildContext context) {
    final color = _outColor(s.out);
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xE6101014),
        borderRadius: BorderRadius.circular(26),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.fitness_center_rounded, size: 14, color: LW.accent2),
              const SizedBox(width: 6),
              Expanded(
                child: Text('LIFTWATCH · ${s.meetName}',
                    maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: LW.text2, fontSize: 11, fontWeight: FontWeight.w700)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(s.lifterName, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                    Text(s.nextLabel, style: const TextStyle(color: LW.text2, fontSize: 13)),
                    if (s.waitLabel.isNotEmpty)
                      Text(s.waitLabel, style: const TextStyle(color: LW.text3, fontSize: 12)),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(_bigOut(s),
                          style: TextStyle(
                              color: color,
                              fontWeight: FontWeight.w900,
                              fontSize: s.out >= 0 && s.out <= 2 ? 18 : 40,
                              height: 1,
                              fontFeatures: LW.tabular))
                      .animate(key: ValueKey(s.out))
                      .scale(begin: const Offset(0.8, 0.8), duration: 250.ms, curve: Curves.easeOutBack),
                  if (s.out > 2)
                    Text('LIFTERS OUT', style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.w800)),
                ],
              ),
            ],
          ),
          const Divider(height: 22),
          Row(
            children: [
              const Text('NOW ', style: TextStyle(color: LW.text3, fontSize: 11, fontWeight: FontWeight.w800)),
              Expanded(
                child: Text('${s.nowName}  ${s.nowLabel}',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
              ),
              _Lights(lights: s.lights),
            ],
          ),
          if (s.needLabel.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(s.needLabel, style: const TextStyle(color: LW.yellow, fontSize: 12.5, fontWeight: FontWeight.w700)),
          ],
        ],
      ),
    );
  }
}

/// Android ongoing notification as it appears on the lock screen.
class _AndroidNotification extends StatelessWidget {
  const _AndroidNotification({required this.s});
  final WidgetSnapshot s;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xF21F2229),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const CircleAvatar(
            radius: 16,
            backgroundColor: LW.accent,
            child: Icon(Icons.fitness_center_rounded, size: 16, color: Colors.white),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('LiftWatch · ${s.meetName}',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: LW.text2, fontSize: 11.5)),
                const SizedBox(height: 2),
                Text(s.headline, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                const SizedBox(height: 2),
                Text(s.body, style: const TextStyle(color: LW.text2, fontSize: 13)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Android home-screen widget (4×2).
class _AndroidWidget extends StatelessWidget {
  const _AndroidWidget({required this.s});
  final WidgetSnapshot s;

  @override
  Widget build(BuildContext context) {
    final color = _outColor(s.out);
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: const LinearGradient(colors: [Color(0xFF241056), Color(0xFF0B0B1A)]),
        border: Border.all(color: LW.glassBorder),
      ),
      child: Row(
        children: [
          Column(
            children: [
              Text(_bigOut(s),
                  style: TextStyle(
                      color: color, fontWeight: FontWeight.w900, fontSize: s.out >= 0 && s.out <= 2 ? 16 : 44, height: 1)),
              if (s.out > 2) Text('OUT', style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: 11)),
            ],
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(s.lifterName, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                Text(s.nextLabel, style: const TextStyle(color: LW.text2, fontSize: 12.5)),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: Text('Now: ${s.nowName}',
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
                    ),
                    _Lights(lights: s.lights, size: 11),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
