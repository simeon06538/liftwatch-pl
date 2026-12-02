import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';

/// Whether the phone has a network at all (off in airplane mode).
///
/// The live feeds notice a dead connection on their own (requests fail and
/// back off); this catches the moment the phone loses or gets back its
/// network, so the app can say so at once and catch up the moment it
/// returns instead of waiting out a back-off.
class NetworkStatus extends ChangeNotifier {
  NetworkStatus({
    Stream<List<ConnectivityResult>>? changes,
    this.check,
    DateTime Function()? clock,
  })  : _changesIn = changes,
        _clock = clock ?? DateTime.now;

  final Stream<List<ConnectivityResult>>? _changesIn;
  /// Reads the current connection (injected in tests).
  final Future<List<ConnectivityResult>> Function()? check;
  final DateTime Function() _clock;
  StreamSubscription<List<ConnectivityResult>>? _sub;
  final _transitions = StreamController<bool>.broadcast();

  bool online = true;

  /// When the network went away (null while online).
  DateTime? offlineSince;

  /// Emits false when the network goes, true when it comes back.
  Stream<bool> get transitions => _transitions.stream;

  Future<void> start() async {
    final conn = _changesIn == null || check == null ? Connectivity() : null;
    try {
      _apply(await (check ?? conn!.checkConnectivity)());
    } catch (_) {
      // No connectivity plugin (tests, some desktops): assume online.
    }
    _sub = (_changesIn ?? conn!.onConnectivityChanged).listen(_apply, onError: (_) {});
  }

  void _apply(List<ConnectivityResult> results) {
    final on = results.any((r) => r != ConnectivityResult.none);
    if (on == online) return;
    online = on;
    offlineSince = on ? null : _clock();
    notifyListeners();
    _transitions.add(on);
  }

  /// Tests and the web preview: set the state by hand.
  @visibleForTesting
  void set(bool on) => _apply([on ? ConnectivityResult.wifi : ConnectivityResult.none]);

  @override
  void dispose() {
    _sub?.cancel();
    _transitions.close();
    super.dispose();
  }
}
