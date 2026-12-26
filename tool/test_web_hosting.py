import unittest
from prepare_web_hosting import content_security_policy


class HostingTests(unittest.TestCase):
    def test_csp_uses_only_the_selected_project(self):
        policy = content_security_policy('https://example.supabase.co')
        self.assertIn('https://example.supabase.co wss://example.supabase.co', policy)
        self.assertNotIn('*.supabase.co', policy)
        self.assertIn("frame-ancestors 'none'", policy)
        self.assertIn("'wasm-unsafe-eval'", policy)
        self.assertNotIn("'unsafe-eval'", policy)
        self.assertIn('https://cdn.jsdelivr.net', policy)

    def test_invalid_origins_cannot_inject_headers(self):
        for value in ['http://example.com', 'https://u:p@example.com',
                      'https://example.com/path', 'https://example.com?q=x']:
            with self.assertRaises(ValueError):
                content_security_policy(value)


if __name__ == '__main__':
    unittest.main()
