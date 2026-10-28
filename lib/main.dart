import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'app.dart';
import 'core/config/supabase_config.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final setupMessage = await SupabaseConfig.initialize();
  runApp(ProviderScope(child: ClearanceApp(setupMessage: setupMessage)));
}
