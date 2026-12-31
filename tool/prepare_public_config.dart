import 'dart:convert';
import 'dart:io';

import 'package:evsu_clearance/core/config/public_supabase_settings.dart';
import 'package:evsu_clearance/core/config/public_site.dart';

/// Run from the project root. Never forward the entire .env as Dart defines.
/// The output deliberately contains only validated PUBLIC values.
void main(List<String> arguments) {
  final output = File('.dart_tool/public_config.json');
  // An invalid new configuration must not leave a usable stale configuration.
  if (output.existsSync()) output.deleteSync();
  try {
    final values = <String, String>{};
    if (arguments.isNotEmpty) {
      final json = jsonDecode(File(arguments.single).readAsStringSync());
      if (json is! Map ||
          json.keys.any(
            (key) => !const [
              'SUPABASE_URL',
              'SUPABASE_ANON_KEY',
              'PUBLIC_SITE_URL',
            ].contains(key),
          ) ||
          json.values.any((value) => value is! String)) {
        throw const FormatException(
          'The web JSON must contain only Supabase public settings and PUBLIC_SITE_URL.',
        );
      }
      values.addAll(Map<String, String>.from(json));
    }
    for (final line
        in arguments.isEmpty ? File('.env').readAsLinesSync() : <String>[]) {
      final match = RegExp(
        r'^\s*(?:export\s+)?(SUPABASE_URL|SUPABASE_ANON_KEY|PUBLIC_SITE_URL)\s*=\s*(.*?)\s*$',
      ).firstMatch(line);
      if (match == null) continue;
      var value = match[2]!;
      if (value.startsWith('"') || value.startsWith("'")) {
        final end = value.indexOf(value[0], 1);
        if (end < 0 ||
            !RegExp(r'^\s*(?:#.*)?$').hasMatch(value.substring(end + 1))) {
          throw const FormatException(
            'Use one line per public setting in .env.',
          );
        }
        value = value.substring(1, end);
      } else {
        value = value.split(RegExp(r'\s+#')).first.trim();
      }
      values[match[1]!] = value;
    }
    final settings = PublicSupabaseSettings.fromValues(
      values['SUPABASE_URL'] ?? '',
      values['SUPABASE_ANON_KEY'] ?? '',
    );
    output.parent.createSync(recursive: true);
    final site = PublicSite.parse(values['PUBLIC_SITE_URL'] ?? '');
    output.writeAsStringSync(
      '${const JsonEncoder.withIndent('  ').convert({...settings.toDefines(), 'PUBLIC_SITE_URL': site.toString()})}\n',
    );
    stdout.writeln(
      'Prepared public-only build settings at .dart_tool/public_config.json.',
    );
  } on FormatException catch (error) {
    stderr.writeln(
      error.message,
    ); // Validation messages never include the values.
    exitCode = 1;
  } on FileSystemException {
    stderr.writeln(
      'Read .env.example, create .env, and run from the project root.',
    );
    exitCode = 1;
  }
}
