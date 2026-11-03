"""Security regression fixtures contain synthetic values only."""
import base64
import json
import unittest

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
        for name in ('assets/flutter_assets/.env', 'assets/key.properties', 'assets/release.jks'):
            self.assertTrue(findings(name, b''))

    def test_reports_do_not_contain_secret_values(self):
        value = b'sb_secret_syntheticfixture'
        self.assertNotIn(value.decode(), ' '.join(findings('libapp.so', value)))


if __name__ == '__main__':
    unittest.main()
