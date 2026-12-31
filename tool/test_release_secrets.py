"""Security regression fixtures contain synthetic values only."""
import base64
import json
import unittest
import io
import tempfile
import subprocess
from contextlib import redirect_stdout
from pathlib import Path
from unittest.mock import patch

import check_release_secrets
from check_release_secrets import findings


def jwt(role):
    encode = lambda data: base64.urlsafe_b64encode(json.dumps(data).encode()).rstrip(b'=')
    return encode({'alg': 'HS256'}) + b'.' + encode({'role': role}) + b'.test-signature'


class ReleaseSecretTests(unittest.TestCase):
    def test_public_keys_are_allowed(self):
        self.assertEqual(findings('lib/arm64-v8a/libapp.so', b'sb_publishable_test ' + jwt('anon')), [])

    def test_privileged_keys_in_binaries_are_blocked(self):
        for value in (b'sb_secret_syntheticfixture', jwt('service_role'),
                      b'-----BEGIN PRIVATE KEY-----', b'{"type":"service_account"}'):
            self.assertTrue(findings('lib/arm64-v8a/libapp.so', b'\0' + value + b'\0'))

    def test_raw_configuration_and_keystores_are_blocked(self):
        for name in ('assets/flutter_assets/.env', 'assets/key.properties', 'assets/release.jks',
                     'secrets.env', 'nested/.env.production', 'private.pem', 'signing.pfx'):
            self.assertTrue(findings(name, b''))

    def test_reports_do_not_contain_secret_values(self):
        value = b'sb_secret_syntheticfixture'
        self.assertNotIn(value.decode(), ' '.join(findings('libapp.so', value)))

    def test_deployment_scans_ignored_private_files_and_allows_examples(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            (root / '.env.example').write_text('PUBLIC_PLACEHOLDER=', encoding='utf-8')
            output = io.StringIO()
            with patch.object(check_release_secrets, 'ROOT', root), redirect_stdout(output):
                self.assertEqual(check_release_secrets.repository_check(deployment=True), 0)
                # There is no Git repository: untracked/ignored files still count.
                (root / '.env').write_text('PUBLIC_ONLY=value', encoding='utf-8')
                self.assertEqual(check_release_secrets.repository_check(deployment=True), 1)
            self.assertIn('BLOCKED: .env:', output.getvalue())
            self.assertNotIn('PUBLIC_ONLY=value', output.getvalue())

    def test_local_android_signing_file_requires_ignored_and_untracked(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            subprocess.run(['git', 'init', '--quiet', str(root)], check=True)
            (root / 'android').mkdir()
            signing = root / 'android/key.properties'
            signing.write_text('storePassword=local-test-placeholder', encoding='utf-8')
            output = io.StringIO()
            with patch.object(check_release_secrets, 'ROOT', root), redirect_stdout(output):
                self.assertEqual(check_release_secrets.repository_check(deployment=True), 1)
                (root / '.gitignore').write_text('/android/key.properties\n', encoding='utf-8')
                self.assertEqual(check_release_secrets.repository_check(deployment=True), 0)
                # The exact same file must still be rejected in a web/APK bundle.
                self.assertEqual(check_release_secrets.check([
                    ('android/key.properties', signing.read_bytes())]), 1)
                subprocess.run(['git', 'add', '--force', '--', 'android/key.properties'],
                               cwd=root, check=True, capture_output=True)
                self.assertEqual(check_release_secrets.repository_check(deployment=True), 1)
            self.assertNotIn('local-test-placeholder', output.getvalue())

    def test_android_exception_keeps_content_and_other_path_checks(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            subprocess.run(['git', 'init', '--quiet', str(root)], check=True)
            (root / 'android').mkdir()
            (root / '.gitignore').write_text('**/key.properties\n', encoding='utf-8')
            signing = root / 'android/key.properties'
            signing.write_bytes(b'sb_secret_syntheticfixture')
            output = io.StringIO()
            with patch.object(check_release_secrets, 'ROOT', root), redirect_stdout(output):
                self.assertEqual(check_release_secrets.repository_check(deployment=True), 1)
                signing.write_text('storePassword=local-test-placeholder', encoding='utf-8')
                (root / 'web').mkdir()
                (root / 'web/key.properties').write_bytes(signing.read_bytes())
                self.assertEqual(check_release_secrets.repository_check(deployment=True), 1)
            self.assertIn('Supabase secret key', output.getvalue())
            self.assertIn('BLOCKED: web/key.properties:', output.getvalue())
            self.assertNotIn('sb_secret_syntheticfixture', output.getvalue())


if __name__ == '__main__':
    unittest.main()
