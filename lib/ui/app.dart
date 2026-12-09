import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show DisplayFeatureType;

import 'package:confetti/confetti.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:google_nav_bar/google_nav_bar.dart';
import 'package:mesh_gradient/mesh_gradient.dart';
import 'package:toastification/toastification.dart';

import '../models/card_rules.dart';
import '../models/meet_models.dart';
import '../state/app_settings.dart';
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
import 'settings_sheet.dart';
import 'verification_sheet.dart';
import 'teams_screen.dart';
import 'theme.dart';
import 'watch_screen.dart';

import '../l10n/l10n.dart';

/// Gives every screen access to the [MeetController].
class MeetScope extends InheritedNotifier<MeetController> {
  const MeetScope({super.key, required MeetController controller, required super.child}) : super(notifier: controller);

  static MeetController of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<MeetScope>()!.notifier!;

  static MeetController read(BuildContext context) => context.getInheritedWidgetOfExactType<MeetScope>()!.notifier!;
}

class LiftWatchApp extends StatelessWidget {
  const LiftWatchApp({super.key, required this.controller, this.initialTab = 0});

  final MeetController controller;
  final int initialTab;

  @override
  Widget build(BuildContext context) {
    final settings = controller.settings;
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        Haptic.enabled = settings.haptics;
        return MeetScope(
          controller: controller,
          child: ToastificationWrapper(
            config: const ToastificationConfig(maxToastLimit: 2),
            child: MaterialApp(
              title: 'LiftWatch',
              debugShowCheckedModeBanner: false,
              themeMode: settings.themeMode,
              // The language picked in Settings, else the phone's (English
              // when the phone's is not one of ours). Arabic lays out
              // right to left.
              locale: settings.locale,
              supportedLocales: supportedAppLocales,
              localizationsDelegates: GlobalMaterialLocalizations.delegates,
              localeListResolutionCallback: (preferred, supported) => L.resolve(preferred, supported),
              theme: LW.theme(Brightness.light),
              darkTheme: LW.theme(Brightness.dark),
              scrollBehavior: const NativeScrollBehavior(),
              builder: (context, child) => AppFrame(child: child ?? const SizedBox.shrink()),
              home: _RootGate(initialTab: initialTab),
            ),
          ),
        );
      },
    );
  }
}

/// Native scrolling: no scroll bars (a web page has them, an app does
/// not), the platform's own overscroll, and drag scrolling for previews.
class NativeScrollBehavior extends MaterialScrollBehavior {
  const NativeScrollBehavior();

  @override
  Widget buildScrollbar(BuildContext context, Widget child, ScrollableDetails details) => child;

  @override
  Set<PointerDeviceKind> get dragDevices => PointerDeviceKind.values.toSet();
}

/// Wraps every screen: keeps the palette on the current brightness (and
/// repaints everything when it changes), the status bar readable, and text
/// sizes within what the layouts can hold.
class AppFrame extends StatefulWidget {
  const AppFrame({super.key, required this.child});
  final Widget child;

  @override
  State<AppFrame> createState() => _AppFrameState();
}

class _AppFrameState extends State<AppFrame> {
  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    var changed = false;
    if (LW.dark != dark) {
      LW.dark = dark;
      changed = true;
    }
    if (L.use(Localizations.localeOf(context))) changed = true;
    if (changed) {
      // Widgets that did not depend on the theme or locale still show the
      // old colours or language.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        void mark(Element e) {
          e.markNeedsBuild();
          e.visitChildren(mark);
        }

        (context as Element).visitChildren(mark);
      });
    }
    final mq = MediaQuery.of(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: MediaQuery(
        // Larger text sizes are honoured up to what every screen can hold.
        data: mq.copyWith(textScaler: mq.textScaler.clamp(minScaleFactor: 0.85, maxScaleFactor: 1.3)),
        child: widget.child,
      ),
    );
  }
}

/// How the shell lays itself out for the screen it is on.
enum ShellLayout {
  /// Phones: one screen, tab bar at the bottom.
  compact,

  /// Phones in landscape, small tablets, folded-out phones: a side rail.
  rail,

  /// Tablets and unfolded foldables: Live on one side, any other tab on the
  /// other (split at the hinge when the device has one).
  twoPane,
}

/// A vertical fold or hinge across the screen, if the device reports one.
Rect? verticalHinge(MediaQueryData mq) {
  for (final f in mq.displayFeatures) {
    final b = f.bounds;
    if ((f.type == DisplayFeatureType.hinge || f.type == DisplayFeatureType.fold) && b.height >= mq.size.height * 0.9) {
      return b;
    }
  }
  return null;
}

ShellLayout shellLayoutFor(Size size, {Rect? hinge}) {
  if (size.width < 600) return ShellLayout.compact;
  if (hinge != null || (size.width >= 1000 && size.height >= 600)) return ShellLayout.twoPane;
  return ShellLayout.rail;
}

class _RootGate extends StatelessWidget {
  const _RootGate({required this.initialTab});
  final int initialTab;

  @override
  Widget build(BuildContext context) {
    final c = MeetScope.of(context);
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 350),
      child: c.meet == null ? const MeetPickerScreen(key: ValueKey('picker')) : AppShell(key: ValueKey(c.meet?.id), initialTab: initialTab),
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
          AnimatedMeshGradient(colors: LW.mesh, options: AnimatedMeshGradientOptions(speed: 1.2, frequency: 3, amplitude: 22, grain: 0.06)),
          ColoredBox(color: LW.meshWash.withValues(alpha: dim)),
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

  StreamSubscription<ConnectionNotice>? _noticeSub;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sub ??= MeetScope.read(context).events.listen(_onEvent);
    _noticeSub ??= MeetScope.read(context).notices.listen((n) {
      if (mounted) showConnectionToast(context, n);
    });
  }

  @override
  void dispose() {
    _noticeSub?.cancel();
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
          description: Text(
            good
                ? '${tr('Good lift {0}–{1}', [attempt.whiteLights, attempt.redLights])}${attempt.juryOverride ? ' (${tr('jury')})' : ''}'
                : '${tr('No lift {0}–{1}', [attempt.redLights, attempt.whiteLights])}${cards.isEmpty ? '' : ' · ${CardRules.colorName(cards.first)}: ${CardRules.reasonIn(meet.federation, attempt.lift, cards.first)}'}',
          ),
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
          title: Text((out == 1 ? tr('{0} is ON DECK', [e.lifter.shortName]) : tr('{0} is IN THE HOLE', [e.lifter.shortName]))),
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
          title: Text(tr('{0} hit the QT!', [e.lifter.shortName])),
          description: Text(qtMeet),
          showProgressBar: false,
        );
      default:
        break;
    }
  }

  void _select(int i) {
    Haptic.select();
    setState(() => _tab = i);
  }

  static final _tabs = [
    (Icons.sensors_rounded, tr('Live')),
    (Icons.format_list_numbered_rounded, tr('Order')),
    (Icons.visibility_rounded, tr('Watch')),
    (Icons.military_tech_rounded, tr('Best')),
    (Icons.groups_rounded, tr('Teams')),
    (Icons.emoji_events_rounded, tr('QTs')),
  ];

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final mq = MediaQuery.of(context);
        final hinge = verticalHinge(mq);
        return switch (shellLayoutFor(Size(box.maxWidth, box.maxHeight), hinge: hinge)) {
          ShellLayout.compact => _compact(context),
          ShellLayout.rail => _wide(context, twoPane: false, hinge: null),
          ShellLayout.twoPane => _wide(context, twoPane: true, hinge: hinge),
        };
      },
    );
  }

  Widget _overlays() => Align(
    alignment: Alignment.topCenter,
    child: ConfettiWidget(
      confettiController: _confetti,
      blastDirection: math.pi / 2,
      blastDirectionality: BlastDirectionality.explosive,
      emissionFrequency: 0.08,
      numberOfParticles: 24,
      colors: [LW.whiteLight, LW.yellow, LW.accent, LW.good, LW.accent2],
    ),
  );

  /// Side rail + one screen, or Live beside any other tab.
  Widget _wide(BuildContext context, {required bool twoPane, required Rect? hinge}) {
    // In two panes Live is always shown, so the rail offers the other tabs.
    final first = twoPane ? 1 : 0;
    final tab = twoPane && _tab == 0 ? 2 : _tab;
    final rail = _Rail(tabs: _tabs.sublist(first), selected: tab - first, onSelect: (i) => _select(i + first));
    const others = [OrderScreen(), WatchScreen(), RaceScreen(), TeamsScreen(), QtScreen()];
    Widget column(Widget child, {double max = 760}) => Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: max),
        child: child,
      ),
    );
    final Widget body;
    if (!twoPane) {
      body = column(IndexedStack(index: tab, children: const [LiveScreen(), ...others]));
    } else {
      final right = column(IndexedStack(index: tab - 1, children: others));
      final left = column(const LiveScreen(), max: 640);
      body = LayoutBuilder(
        builder: (context, box) {
          if (hinge == null) {
            return Row(
              children: [
                Expanded(child: left),
                Expanded(child: right),
              ],
            );
          }
          // Keep each pane on its own side of the fold.
          final x = MediaQuery.of(context).padding.left;
          final offset = box.maxWidth - (MediaQuery.of(context).size.width - x);
          final split = (hinge.left - x - offset).clamp(240.0, box.maxWidth - 240);
          final gap = hinge.width.clamp(0.0, 64.0);
          return Row(
            children: [
              SizedBox(width: split, child: left),
              SizedBox(width: gap),
              Expanded(child: right),
            ],
          );
        },
      );
    }
    return Scaffold(
      body: Stack(
        children: [
          const MeshBackground(),
          SafeArea(
            child: Column(
              children: [
                const OfflineBanner(),
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      rail,
                      Expanded(child: body),
                    ],
                  ),
                ),
              ],
            ),
          ),
          _overlays(),
        ],
      ),
    );
  }

  Widget _compact(BuildContext context) {
    final screens = const [LiveScreen(), OrderScreen(), WatchScreen(), RaceScreen(), TeamsScreen(), QtScreen()];
    return Scaffold(
      extendBody: true,
      body: Stack(
        children: [
          const MeshBackground(),
          SafeArea(
            bottom: false,
            child: Column(
              children: [
                const OfflineBanner(),
                Expanded(
                  child: IndexedStack(index: _tab, children: screens),
                ),
              ],
            ),
          ),
          _overlays(),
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
                color: LW.navBar,
                borderRadius: BorderRadius.circular(26),
                border: Border.all(color: LW.glassBorder),
              ),
              child: LayoutBuilder(
                builder: (context, box) {
                  // Six tabs on the narrowest phones (or with large text):
                  // icons only for the tabs not selected, tighter spacing.
                  final scale = MediaQuery.textScalerOf(context).scale(1);
                  final tight = box.maxWidth < 360 || scale > 1.15;
                  return GNav(
                    selectedIndex: _tab,
                    onTabChange: _select,
                    gap: tight ? 3 : 5,
                    iconSize: tight ? 19 : 21,
                    color: LW.text2,
                    activeColor: LW.text,
                    tabBackgroundColor: LW.accent.withValues(alpha: 0.22),
                    padding: EdgeInsets.symmetric(horizontal: tight ? 6 : 10, vertical: 10),
                    textStyle: TextStyle(fontWeight: FontWeight.w700, fontSize: tight ? 11 : 12.5, color: LW.text),
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    tabs: [
                      for (final (i, (icon, label)) in _tabs.indexed)
                        // With a tight bar, labels are kept for the selected tab
                        // only when they still fit; otherwise icons alone.
                        GButton(icon: icon, text: tight && box.maxWidth < 330 ? '' : label, semanticLabel: label, key: ValueKey(i)),
                    ],
                  );
                },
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
Widget _fadeIn(BuildContext context, Animation<double> a, Alignment _, Widget child) => FadeTransition(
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
      MeetSource.demo => tr('DEMO · SIMULATED'),
      MeetSource.replay =>
        c.status == 'Finished'
            ? tr('REPLAY · FINISHED')
            : (meet!.id.startsWith('replay-opl-') ? tr('REPLAY · OPENPOWERLIFTING ATTEMPTS') : tr('REPLAY · REAL LIFTINGCAST DATA')),
      MeetSource.roster => tr('ROSTER · SCOUTED FROM OPENPOWERLIFTING'),
      _ =>
        meet != null && meet.notStarted
            ? '${tr('LIFTINGCAST · NOT STARTED')}${meet.scouting.isNotEmpty ? ' · ${tr('SCOUTED')}' : ''}'
            : tr('LIFTINGCAST · {0}', [tr(c.status).toUpperCase()]),
    };
    final header = Padding(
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
                        color: live
                            ? (c.isDemo
                                  ? LW.accent2
                                  : c.isReplay
                                  ? LW.accent
                                  : LW.red)
                            : LW.yellow,
                      ),
                    ).animate(onPlay: (a) => a.repeat(reverse: true)).fade(begin: 1, end: 0.25, duration: 900.ms),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: LW.text2, fontSize: 10.5, fontWeight: FontWeight.w800, letterSpacing: 1.2),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(title, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900, height: 1.1)),
                Text(
                  meet?.name ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: LW.text2, fontSize: 12.5),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: tr('Referee cards'),
            icon: const Icon(Icons.style_rounded),
            onPressed: () {
              Haptic.tap();
              showRulesSheet(context);
            },
          ),
          IconButton(
            tooltip: tr('Change meet'),
            icon: const Icon(Icons.swap_horiz_rounded),
            onPressed: () {
              Haptic.tap();
              c.closeMeet();
            },
          ),
          PopupMenuButton<String>(
            tooltip: tr('More'),
            icon: const Icon(Icons.more_vert_rounded),
            onSelected: (v) {
              Haptic.tap();
              switch (v) {
                case 'lock':
                  Navigator.of(context).push(MaterialPageRoute(builder: (_) => const LockPreviewScreen()));
                case 'verify':
                  showVerificationSheet(context);
                case 'settings':
                  showSettingsSheet(context);
              }
            },
            itemBuilder: (_) => [
              if (c.lockScreenAvailable)
              PopupMenuItem(
                value: 'lock',
                child: ListTile(leading: Icon(Icons.phonelink_lock_rounded), title: Text(tr('Lock screen preview'))),
              ),
              PopupMenuItem(
                value: 'verify',
                child: ListTile(leading: Icon(Icons.verified_rounded), title: Text(tr('Verification'))),
              ),
              PopupMenuItem(
                value: 'settings',
                child: ListTile(leading: Icon(Icons.settings_rounded), title: Text(tr('Settings'))),
              ),
            ],
          ),
        ],
      ),
    );
    if (c.parts.length <= 1) return header;
    // Each day, and raw and equipped, is a meet of its own: switch between
    // them here, across the full width.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final p in c.parts)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 6),
                  child: ChoiceChip(
                    label: Text(p.label),
                    selected: p == c.part,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => c.selectPart(p),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 4),
      ],
    );
  }
}

/// Opens the lifter detail sheet.
void openLifter(BuildContext context, Lifter lifter) {
  Haptic.tap();
  final c = MeetScope.read(context);
  showLifterSheet(context, c, lifter);
}

/// Side navigation for wide screens: the same tabs as the bottom bar.
class _Rail extends StatelessWidget {
  const _Rail({required this.tabs, required this.selected, required this.onSelect});

  final List<(IconData, String)> tabs;
  final int selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(10, 10, 0, 10),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: Container(
        decoration: BoxDecoration(
          color: LW.navBar,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: LW.glassBorder),
        ),
        // Short screens (phones in landscape): icons only, and the rail
        // scrolls rather than run off the bottom.
        child: LayoutBuilder(
          builder: (context, box) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: box.maxHeight),
              child: IntrinsicHeight(
                child: NavigationRail(
                  backgroundColor: Colors.transparent,
                  selectedIndex: selected,
                  onDestinationSelected: onSelect,
                  labelType: box.maxHeight < 480 ? NavigationRailLabelType.none : NavigationRailLabelType.all,
                  indicatorColor: LW.accent.withValues(alpha: 0.22),
                  selectedIconTheme: IconThemeData(color: LW.text),
                  unselectedIconTheme: IconThemeData(color: LW.text2),
                  selectedLabelTextStyle: TextStyle(color: LW.text, fontWeight: FontWeight.w800, fontSize: 12),
                  unselectedLabelTextStyle: TextStyle(color: LW.text2, fontWeight: FontWeight.w600, fontSize: 12),
                  destinations: [for (final (icon, label) in tabs) NavigationRailDestination(icon: Icon(icon), label: Text(label))],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Red strip at the top while the phone has no network.
class OfflineBanner extends StatelessWidget {
  const OfflineBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final c = MeetScope.of(context);
    if (!c.offline) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 2),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(
          color: LW.red.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: LW.red.withValues(alpha: 0.6)),
        ),
        child: Row(
          children: [
            Icon(Icons.airplanemode_active_rounded, color: LW.red, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                c.meet == null
                    ? tr('You\'re offline. Turn off airplane mode or reconnect to load meets.')
                    : tr('You\'re offline. Live results are paused and will catch up from here when you\'re back.'),
                style: TextStyle(color: LW.text, fontWeight: FontWeight.w700, fontSize: 12.5),
              ),
            ),
          ],
        ),
      ),
    ).animate().fadeIn(duration: 200.ms).slideY(begin: -0.3);
  }
}

/// "No internet connection" when the network goes; "Back online · caught
/// up 6 results" when it returns.
void showConnectionToast(BuildContext context, ConnectionNotice n) {
  if (n.online) {
    Haptic.tap();
  } else {
    Haptic.heavy();
  }
  toastification.show(
    context: context,
    type: n.online ? ToastificationType.success : ToastificationType.error,
    style: ToastificationStyle.flatColored,
    alignment: Alignment.topCenter,
    animationBuilder: _fadeIn,
    autoCloseDuration: Duration(seconds: n.online ? 3 : 5),
    title: Text(n.online ? tr('Back online') : tr('No internet connection')),
    description: Text(
      n.online
          ? (n.caughtUp == 0 ? tr('Up to date.') : trn(n.caughtUp, 'Caught up {0} result you missed.', 'Caught up {0} results you missed.'))
          : tr('Airplane mode is on or the network dropped. Live results are paused.'),
    ),
    showProgressBar: false,
  );
}
