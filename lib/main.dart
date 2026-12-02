import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'lockscreen/widget_bridge.dart';
import 'models/meet_models.dart';
import 'state/meet_controller.dart';
import 'state/network_status.dart';
import 'ui/app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final controller = MeetController();
  await controller.init();
  final network = NetworkStatus();
  controller.attachNetwork(network);
  unawaited(network.start());
  unawaited(LockScreenBridge(controller).init());

  // Web deep links used by the demo recording: ?demo=1&tab=2&speed=1.5
  final q = Uri.base.queryParameters;
  if (q['demo'] == '1') {
    unawaited(controller.openDemo(speed: double.tryParse(q['speed'] ?? '') ?? 1.0));
  } else if (q['replay'] != null) {
    final from = Lift.values.where((l) => l.name == q['from']).firstOrNull;
    unawaited(controller.openReplay(q['replay']!,
        startAt: from, speed: double.tryParse(q['speed'] ?? '') ?? 1.0));
  } else if (q['meet'] != null) {
    unawaited(controller.openLiftingCast(q['meet']!));
  }

  final app = LiftWatchApp(
    controller: controller,
    initialTab: int.tryParse(q['tab'] ?? '') ?? 0,
  );
  final zoom = double.tryParse(q['zoom'] ?? '') ?? 1;
  // The browser preview behaves like the app: no browser right-click menu.
  if (kIsWeb) unawaited(BrowserContextMenu.disableContextMenu());
  runApp(zoom > 1 ? _DemoZoom(zoom: zoom, child: app) : app);
}

/// Web-only recording aid (?zoom=2): lays the app out at phone size and
/// scales it up, so a large viewport records crisp phone-sized frames.
class _DemoZoom extends StatelessWidget {
  const _DemoZoom({required this.zoom, required this.child});

  final double zoom;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final logical = mq.size / zoom;
    return MediaQuery(
      data: mq.copyWith(
        size: logical,
        devicePixelRatio: mq.devicePixelRatio * zoom,
        padding: mq.padding / zoom,
        viewPadding: mq.viewPadding / zoom,
        viewInsets: mq.viewInsets / zoom,
      ),
      child: Transform.scale(
        scale: zoom,
        alignment: Alignment.topLeft,
        child: OverflowBox(
          alignment: Alignment.topLeft,
          minWidth: logical.width,
          maxWidth: logical.width,
          minHeight: logical.height,
          maxHeight: logical.height,
          child: child,
        ),
      ),
    );
  }
}
