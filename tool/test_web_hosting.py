import unittest
import hashlib
import tempfile
from pathlib import Path
from prepare_web_hosting import content_security_policy
from prepare_cloudflare import hosting_headers, immutable_asset


class HostingTests(unittest.TestCase):
    def test_csp_uses_only_the_selected_project(self):
        policy = content_security_policy('https://example.supabase.co')
        self.assertIn('https://example.supabase.co wss://example.supabase.co', policy)
        self.assertNotIn('*.supabase.co', policy)
        self.assertIn("frame-ancestors 'none'", policy)
        self.assertIn("'wasm-unsafe-eval'", policy)
        self.assertNotIn("'unsafe-eval'", policy)
        self.assertIn('https://cdn.jsdelivr.net', policy)
        self.assertNotIn('fonts.googleapis.com', policy)
        self.assertNotIn('fonts.gstatic.com', policy)
        connect = next(p.strip() for p in policy.split(';')
                       if p.strip().startswith('connect-src '))
        self.assertIn("'self' blob:", connect)
        self.assertNotIn('data:', connect)
        self.assertNotIn('*', connect)

    def test_invalid_origins_cannot_inject_headers(self):
        for value in ['http://example.com', 'https://u:p@example.com',
                      'https://example.com/path', 'https://example.com?q=x',
                      'https://example.com\nX-Injected: yes']:
            with self.assertRaises(ValueError):
                content_security_policy(value)

    def test_only_verified_hashed_assets_are_immutable(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            data = b'compiled application bytes'
            digest = hashlib.sha256(data).hexdigest()[:8]
            hashed = root / f'main.dart.{digest}.js'
            hashed.write_bytes(data)
            self.assertTrue(immutable_asset(hashed))
            for name in ['main.dart.js', 'main.dart.12345678.js',
                         f'index.{digest}.html', f'flutter_service_worker.{digest}.js',
                         f'sw.{digest}.js', f'firebase-messaging-sw.{digest}.js']:
                path = root / name
                path.write_bytes(data)
                self.assertFalse(immutable_asset(path))
            staging = hosting_headers('https://project.supabase.co', 'staging', root)
            production = hosting_headers('https://project.supabase.co', 'production', root)
            self.assertIn('Cache-Control: no-store, max-age=0', staging)
            self.assertIn('X-Robots-Tag: noindex, nofollow, noarchive', staging)
            self.assertNotIn('X-Robots-Tag', production)
            self.assertIn('  ! Cache-Control\n  Cache-Control: public, max-age=31536000, immutable', staging)
            self.assertEqual(staging.count('immutable'), 1)

    def test_header_limit_fails_closed(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            for i in range(100):
                data = str(i).encode()
                digest = hashlib.sha256(data).hexdigest()[:8]
                (root / f'asset{i}.{digest}.js').write_bytes(data)
            with self.assertRaises(ValueError):
                hosting_headers('https://project.supabase.co', 'staging', root)


if __name__ == '__main__':
    unittest.main()
