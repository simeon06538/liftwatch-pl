import 'dart:async';
import 'dart:math' as math;

import 'package:confetti/confetti.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:google_nav_bar/google_nav_bar.dart';
import 'package:mesh_gradient/mesh_gradient.dart';
import 'package:toastification/toastification.dart';

import '../models/card_rules.dart';
import '../models/meet_models.dart';
import '../state/meet_controller.dart';
import 'format.dart';
import 'lifter_sheet.dart';
import 'live_screen.dart';
import 'lock_preview_screen.dart';
import 'meet_picker_screen.dart';
import 'order_screen.dart';
import 'qt_screen.dart';
import 'race_screen.dart';
import 'rules_sheet.dart';
import 'teams_screen.dart';
import 'theme.dart';
import 'watch_screen.dart';

/// Gives every screen access to the [MeetController].
class MeetScope extends InheritedNotifier<MeetController> {
  const MeetScope({super.key, required MeetController controller, required super.child})
      : super(notifier: controller);

  static MeetController of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MeetScope>()!.notifier!;

  static MeetController read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<MeetScope>()!.notifier!;
}

class LiftWatchApp extends StatelessWidget {
  const LiftWatchApp({super.key, required this.controller, this.initialTab = 0});

  final MeetController controller;
  final int initialTab;

  @override
  Widget build(BuildContext context) {
    return ToastificationWrapper(
      config: const ToastificationConfig(maxToastLimit: 2),
      child: MaterialApp(
        title: 'LiftWatch',
        debugShowCheckedModeBanner: false,
        theme: LW.theme(),
        home: MeetScope(
          controller: controller,
          child: _RootGate(initialTab: initialTab),
        ),
      ),
    );
  }
}

class _RootGate extends StatelessWidget {
  const _RootGate({required this.initialTab});
  final int initialTab;

  @override
  Widget build(BuildContext context) {
    final c = MeetScope.of(context);
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 350),
      child: c.meet == null
          ? const MeetPickerScreen(key: ValueKey('picker'))
          : AppShell(key: ValueKey(c.meet!.id), initialTab: initialTab),
    );
  }
}

/// Slowly moving mesh gradient behind the glass.
class MeshBackground extends StatelessWidget {
  const MeshBackground({super.key, this.dim = 0.35});
  final double dim;

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: Stack(
        fit: StackFit.expand,
        children: [
          AnimatedMeshGradient(
            colors: LW.mesh,
            options: AnimatedMeshGradientOptions(speed: 1.2, frequency: 3, amplitude: 22, grain: 0.06),
          ),
          ColoredBox(color: Colors.black.withValues(alpha: dim)),
        ],
      ),
    );
  }
}

class AppShell extends StatefulWidget {
  const AppShell({super.key, this.initialTab = 0});
  final int initialTab;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  late int _tab = widget.initialTab.clamp(0, 5);
  StreamSubscription<MeetEvent>? _sub;
  final _confetti = ConfettiController(duration: const Duration(milliseconds: 1600));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sub ??= MeetScope.read(context).events.listen(_onEvent);
  }

  @override
  void dispose() {
    _sub?.cancel();
    _confetti.dispose();
    super.dispose();
  }

  void _onEvent(MeetEvent e) {
    if (!mounted) return;
    final meet = MeetScope.read(context).meet;
    if (meet == null) return;
    // No toasts over the lock-screen preview or an open sheet.
    if (ModalRoute.of(context)?.isCurrent == false) return;
    switch (e) {
      case AttemptResultEvent(:final attempt, :final watched) when watched:
        final good = attempt.isGood;
        final cards = attempt.cards;
        toastification.show(
          context: context,
          type: good ? ToastificationType.success : ToastificationType.error,
          style: ToastificationStyle.flatColored,
          alignment: Alignment.bottomCenter,
          margin: _toastMargin,
          animationBuilder: _fadeIn,
          autoCloseDuration: const Duration(seconds: 3),
          title: Text('${e.lifter.shortName} · ${attempt.lift.label} ${attempt.number} · ${fmtW(meet, attempt.weight ?? 0)}'),
          description: Text(good
              ? 'Good lift ${attempt.whiteLights}–${attempt.redLights}${attempt.juryOverride ? ' (jury)' : ''}'
              : 'No lift ${attempt.redLights}–${attempt.whiteLights}${cards.isEmpty ? '' : ' · ${CardRules.colorName(cards.first)}: ${CardRules.headline(attempt.lift, cards.first)}'}'),
          showProgressBar: false,
        );
      case LiftersOutEvent(:final out):
        toastification.show(
          context: context,
          type: ToastificationType.info,
          style: ToastificationStyle.flatColored,
          alignment: Alignment.bottomCenter,
          margin: _toastMargin,
          animationBuilder: _fadeIn,
          autoCloseDuration: const Duration(seconds: 3),
          title: Text('${e.lifter.shortName} is ${out == 1 ? 'ON DECK' : 'IN THE HOLE'}'),
          showProgressBar: false,
        );
      case QtHitEvent(meet: final qtMeet):
        _confetti.play();
        toastification.show(
          context: context,
          type: ToastificationType.success,
          style: ToastificationStyle.fillColored,
          alignment: Alignment.bottomCenter,
          margin: _toastMargin,
          animationBuilder: _fadeIn,
          autoCloseDuration: const Duration(seconds: 4),
          title: Text('${e.lifter.shortName} hit the QT!'),
          description: Text(qtMeet),
          showProgressBar: false,
        );
      default:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final screens = const [LiveScreen(), OrderScreen(), WatchScreen(), RaceScreen(), TeamsScreen(), QtScreen()];
    return Scaffold(
      extendBody: true,
      body: Stack(
        children: [
          const MeshBackground(),
          SafeArea(
            bottom: false,
            child: IndexedStack(index: _tab, children: screens),
          ),
          Align(
            alignment: Alignment.topCenter,
            child: ConfettiWidget(
              confettiController: _confetti,
              blastDirection: math.pi / 2,
              blastDirectionality: BlastDirectionality.explosive,
              emissionFrequency: 0.08,
              numberOfParticles: 24,
              colors: const [LW.white, LW.yellow, LW.accent, LW.good, LW.accent2],
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(26),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xCC0E1018),
                borderRadius: BorderRadius.circular(26),
                border: Border.all(color: LW.glassBorder),
              ),
              child: GNav(
                selectedIndex: _tab,
                onTabChange: (i) => setState(() => _tab = i),
                gap: 5,
                iconSize: 21,
                color: LW.text2,
                activeColor: LW.text,
                tabBackgroundColor: LW.accent.withValues(alpha: 0.22),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5, color: LW.text),
                tabs: const [
                  GButton(icon: Icons.sensors_rounded, text: 'Live'),
                  GButton(icon: Icons.format_list_numbered_rounded, text: 'Order'),
                  GButton(icon: Icons.visibility_rounded, text: 'Watch'),
                  GButton(icon: Icons.military_tech_rounded, text: 'Best'),
                  GButton(icon: Icons.groups_rounded, text: 'Teams'),
                  GButton(icon: Icons.emoji_events_rounded, text: 'QTs'),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Toasts sit above the nav bar so they never cover the header actions.
const _toastMargin = EdgeInsets.fromLTRB(12, 0, 12, 84);

/// Fade and grow in place (no slide across the nav bar).
Widget _fadeIn(BuildContext context, Animation<double> a, Alignment _, Widget child) =>
    FadeTransition(
      opacity: a,
      child: ScaleTransition(scale: Tween(begin: 0.92, end: 1.0).animate(a), child: child),
    );

/// Meet name, connection status and actions shown at the top of each tab.
class MeetHeader extends StatelessWidget {
  const MeetHeader({super.key, required this.title});
  final String title;

  @override
  Widget build(BuildContext context) {
    final c = MeetScope.of(context);
    final meet = c.meet;
    final live = c.status == 'Live' || c.status == 'Simulated' || c.status == 'Replaying';
    final label = switch (c.meet?.source) {
      MeetSource.demo => 'DEMO · SIMULATED',
      MeetSource.replay => c.status == 'Finished'
          ? 'REPLAY · FINISHED'
          : (meet!.id.startsWith('replay-opl-') ? 'REPLAY · OPENPOWERLIFTING ATTEMPTS' : 'REPLAY · REAL LIFTINGCAST DATA'),
      MeetSource.roster => 'ROSTER · SCOUTED FROM OPENPOWERLIFTING',
      _ => meet != null && meet.notStarted
          ? 'LIFTINGCAST · NOT STARTED${meet.scouting.isNotEmpty ? ' · SCOUTED' : ''}'
          : 'LIFTINGCAST · ${c.status.toUpperCase()}',
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 6, 0, 4),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: live ? (c.isDemo ? LW.accent2 : c.isReplay ? LW.accent : LW.red) : LW.yellow,
                      ),
                    )
                        .animate(onPlay: (a) => a.repeat(reverse: true))
                        .fade(begin: 1, end: 0.25, duration: 900.ms),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: LW.text2, fontSize: 10.5, fontWeight: FontWeight.w800, letterSpacing: 1.2),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(title, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900, height: 1.1)),
                Text(meet?.name ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: LW.text2, fontSize: 12.5)),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Lock screen preview',
            icon: const Icon(Icons.phonelink_lock_rounded),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => MeetScope(controller: c, child: const LockPreviewScreen()),
            )),
          ),
          IconButton(
            tooltip: 'Referee cards',
            icon: const Icon(Icons.style_rounded),
            onPressed: () => showRulesSheet(context),
          ),
          IconButton(
            tooltip: 'Change meet',
            icon: const Icon(Icons.swap_horiz_rounded),
            onPressed: c.closeMeet,
          ),
        ],
      ),
    );
  }
}

/// Opens the lifter detail sheet.
void openLifter(BuildContext context, Lifter lifter) {
  final c = MeetScope.read(context);
  showLifterSheet(context, c, lifter);
}
