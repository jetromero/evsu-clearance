# Flutter supplies flutter_proguard_rules.pro and Android's optimized defaults.
# Firebase, ML Kit and AndroidX ship consumer rules with their libraries.
# Keep Flutter's generated plugin registration entry point, invoked by embedding.
-keep class io.flutter.plugins.GeneratedPluginRegistrant { *; }
