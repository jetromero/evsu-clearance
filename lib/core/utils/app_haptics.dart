import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Browsers must not send native vibration platform messages.
abstract final class AppHaptics {
  static Future<void> lightImpact() async {
    if (!kIsWeb) await HapticFeedback.lightImpact();
  }
}
