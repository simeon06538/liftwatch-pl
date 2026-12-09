import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:home_widget/home_widget.dart';

import '../state/meet_controller.dart';
import 'widget_snapshot.dart';

import '../l10n/l10n.dart';
/// Pushes the watched lifter's status to the lock screen.
///
/// * Android: home-screen widget (`LiftWatchWidgetProvider`) plus an ongoing,
///   lock-screen-visible notification run as a foreground service, which also
///   keeps the app polling LiftingCast while the phone is locked.
/// * iOS: WidgetKit lock-screen widget (`LiftWatchWidget`) through an App
///   Group, plus a Live Activity over the `liftwatch/live_activity` channel
///   (see `docs/ios-widget-setup.md`).
/// * Web: nothing native; the in-app lock-screen preview shows the same data.
class LockScreenBridge {
  LockScreenBridge(this.controller);

  final MeetController controller;
  final _notifications = FlutterLocalNotificationsPlugin();
  static const _liveActivity = MethodChannel('liftwatch/live_activity');
  static const _notificationId = 4217;
  static const appGroupId = 'group.com.liftwatch.liftwatch';

  Timer? _debounce;
  String? _lastKey;
  bool _serviceRunning = false;

  bool get _android =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  bool get _ios => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  Future<void> init() async {
    if (kIsWeb) return;
    try {
      // Notifications carry the lock-screen status on Android only; on
      // iPhone the Live Activity does, so no notification permission is
      // ever asked for there.
      if (_android) {
        await _notifications.initialize(
          settings: const InitializationSettings(
            android: AndroidInitializationSettings('@mipmap/ic_launcher'),
          ),
        );
        await _notifications
            .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin>()
            ?.requestNotificationsPermission();
      }
      if (_ios) {
        controller.setLockScreenAvailable(await _iosSupported());
        await HomeWidget.setAppGroupId(appGroupId);
      }
    } catch (e) {
      debugPrint('Lock screen setup failed: $e');
    }
    controller.addListener(_onChange);
  }

  /// The iPhone build includes the widget extension (lock-screen widget and
  /// Live Activity) on iOS 16.2 or later.
  Future<bool> _iosSupported() async {
    try {
      return await _liveActivity.invokeMethod<bool>('supported') ?? false;
    } catch (_) {
      return false;
    }
  }

  void _onChange() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 600), _push);
  }

  Future<void> _push() async {
    final snap = WidgetSnapshot.fromController(controller);
    if (snap == null || !controller.lockScreenEnabled) {
      await _clear();
      return;
    }
    final map = snap.toMap()..remove('updated');
    final key = map.toString();
    if (key == _lastKey) return;
    _lastKey = key;

    try {
      for (final e in snap.toMap().entries) {
        await HomeWidget.saveWidgetData(e.key, e.value);
      }
      await HomeWidget.updateWidget(
        androidName: 'LiftWatchWidgetProvider',
        iOSName: 'LiftWatchWidget',
      );
    } catch (e) {
      debugPrint('Widget update failed: $e');
    }

    if (_android) await _showAndroid(snap);
    if (_ios) {
      try {
        await _liveActivity.invokeMethod('update', snap.toMap());
      } on MissingPluginException {
        // Live Activity target not added yet (see docs/ios-widget-setup.md).
      } catch (e) {
        debugPrint('Live Activity update failed: $e');
      }
    }
  }

  AndroidNotificationDetails _details(WidgetSnapshot s) =>
      AndroidNotificationDetails(
        'liftwatch_live',
        tr('Live meet tracking'),
        channelDescription:
            tr('Shows how many lifters out your lifter is, on the lock screen.'),
        importance: Importance.low,
        priority: Priority.low,
        ongoing: true,
        onlyAlertOnce: true,
        showWhen: false,
        visibility: NotificationVisibility.public,
        category: AndroidNotificationCategory.status,
        subText: s.meetName,
        styleInformation: BigTextStyleInformation(s.body),
      );

  Future<void> _showAndroid(WidgetSnapshot s) async {
    final android = _notifications.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (android == null) return;
    try {
      if (!_serviceRunning) {
        await android.startForegroundService(
          id: _notificationId,
          title: s.headline,
          body: s.body,
          notificationDetails: _details(s),
          foregroundServiceTypes: {
            AndroidServiceForegroundType.foregroundServiceTypeDataSync,
          },
        );
        _serviceRunning = true;
      } else {
        await _notifications.show(
          id: _notificationId,
          title: s.headline,
          body: s.body,
          notificationDetails: NotificationDetails(android: _details(s)),
        );
      }
    } catch (e) {
      debugPrint('Lock screen notification failed: $e');
    }
  }

  Future<void> _clear() async {
    _lastKey = null;
    if (_android && _serviceRunning) {
      try {
        await _notifications
            .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin>()
            ?.stopForegroundService();
      } catch (_) {}
      _serviceRunning = false;
    }
    if (_ios) {
      try {
        await _liveActivity.invokeMethod('end');
      } catch (_) {}
    }
  }

  void dispose() {
    _debounce?.cancel();
    controller.removeListener(_onChange);
  }
}
