import 'package:evsu_clearance/core/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

void main() {
  testWidgets('theme fonts load from bundled assets with network disabled', (
    tester,
  ) async {
    final theme = AppTheme.light;
    expect(GoogleFonts.config.allowRuntimeFetching, isFalse);
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: Scaffold(
          body: Column(
            children: [
              Text('Clearance', style: theme.textTheme.headlineMedium),
              Text('Student', style: theme.textTheme.bodyMedium),
              Text('Verify', style: theme.textTheme.labelLarge),
              Text('EVSU-ABCD-EFGH-JKLM', style: AppTheme.referenceCode),
            ],
          ),
        ),
      ),
    );
    await tester.runAsync(() async {
      await GoogleFonts.pendingFonts();
    });
    expect(tester.takeException(), isNull);
  });
}
