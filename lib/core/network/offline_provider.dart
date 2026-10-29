import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Connection information is only a UI hint. Requests still use their existing
/// network error handling: a Wi-Fi connection may have no internet access.
final offlineProvider = StreamProvider.autoDispose<bool>((ref) {
  final connectivity = Connectivity();
  final controller = StreamController<bool>();
  var revision = 0;
  bool isOffline(List<ConnectivityResult> result) =>
      result.isNotEmpty &&
      result.every((value) => value == ConnectivityResult.none);
  final subscription = connectivity.onConnectivityChanged.listen(
    (result) {
      revision++;
      if (!controller.isClosed) controller.add(isOffline(result));
    },
    onError: (Object _) {
      // Unknown connection state must not be shown as confirmed offline.
    },
  );
  connectivity
      .checkConnectivity()
      .then<void>((result) {
        // Prefer a newer connection event over a slower startup check.
        if (!controller.isClosed && revision == 0) {
          controller.add(isOffline(result));
        }
      })
      .catchError((Object _) {
        // Platform monitoring may be unavailable in previews or widget tests.
      });
  ref.onDispose(() {
    subscription.cancel();
    controller.close();
  });
  return controller.stream.distinct();
});
