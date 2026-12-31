import 'dart:convert';
import 'dart:io';

/// CLI integration checks use only synthetic settings in a disposable directory.
Future<void> main() async {
  final root = Directory.current.absolute.path;
  final fixture = Directory(
    '$root/.dart_tool',
  ).createTempSync('public-config-test-');
  final source = File('${fixture.path}/.env');
  final output = File('${fixture.path}/.dart_tool/public_config.json');
  Future<ProcessResult> prepare([List<String> arguments = const []]) =>
      Process.run(Platform.resolvedExecutable, [
        '--packages=$root/.dart_tool/package_config.json',
        '$root/tool/prepare_public_config.dart',
        ...arguments,
      ], workingDirectory: fixture.path);
  void require(bool condition, String message) {
    if (!condition) throw StateError(message);
  }

  try {
    source.writeAsStringSync('''
PUBLIC_SITE_URL=https://clearance.example.edu
SUPABASE_URL="https://example.supabase.co" # a public URL
SUPABASE_ANON_KEY=sb_publishable_syntheticfixture
SUPABASE_SERVICE_ROLE_KEY=sb_secret_syntheticfixture
SMTP_PASSWORD=synthetic-password
''');
    final accepted = await prepare();
    require(accepted.exitCode == 0, 'Valid public settings must be accepted.');
    final defines = jsonDecode(output.readAsStringSync()) as Map;
    require(
      defines.length == 3 &&
          defines['SUPABASE_URL'] == 'https://example.supabase.co' &&
          defines['SUPABASE_ANON_KEY'] == 'sb_publishable_syntheticfixture',
      'Only the three public settings may reach the build file.',
    );
    source.writeAsStringSync('''
SUPABASE_URL=https://example.supabase.co
SUPABASE_ANON_KEY=sb_secret_syntheticfixture
''');
    final rejected = await prepare();
    require(rejected.exitCode != 0, 'A secret key must fail preparation.');
    require(
      !output.existsSync(),
      'Invalid input must remove stale build settings.',
    );
    require(
      !'${rejected.stdout}${rejected.stderr}'.contains(
        'sb_secret_syntheticfixture',
      ),
      'Errors must not reveal credential values.',
    );
    final web = File('${fixture.path}/web.json');
    web.writeAsStringSync(jsonEncode(defines));
    require(
      (await prepare([web.path])).exitCode == 0,
      'Valid web JSON must work.',
    );
    web.writeAsStringSync(
      jsonEncode({...defines, 'SMTP_PASSWORD': 'synthetic-password'}),
    );
    final extra = await prepare([web.path]);
    require(
      extra.exitCode != 0 && !output.existsSync(),
      'Extra JSON keys must block the build and remove stale config.',
    );
    require(
      !'${extra.stdout}${extra.stderr}'.contains('synthetic-password'),
      'JSON errors must not print values.',
    );
    stdout.writeln(
      'Passed: public-only export, privileged key rejection, stale-file removal and safe errors.',
    );
  } finally {
    // Resolve and verify the target stays inside .dart_tool before deletion.
    if (fixture.existsSync()) {
      final allowedRoot = Directory(
        '$root/.dart_tool',
      ).resolveSymbolicLinksSync();
      final target = fixture.resolveSymbolicLinksSync();
      if (!target.startsWith('$allowedRoot${Platform.pathSeparator}')) {
        throw StateError('Fixture cleanup target is outside .dart_tool.');
      }
      fixture.deleteSync(recursive: true);
    }
  }
}
