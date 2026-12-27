"""Add an exact-project CSP to a release build; no credentials enter this file."""
import json
import re
from pathlib import Path
from urllib.parse import urlsplit


def content_security_policy(project_url):
    if not re.fullmatch(r'https://[A-Za-z0-9.-]+(?::[0-9]+)?/?', project_url):
        raise ValueError('Use a valid HTTPS Supabase project URL.')
    url = urlsplit(project_url)
    if (url.scheme != 'https' or not url.hostname or url.username or url.password
            or url.path not in ('', '/') or url.query or url.fragment):
        raise ValueError('Use a valid HTTPS Supabase project URL.')
    origin = 'https://' + url.netloc
    socket = 'wss://' + url.netloc
    # Flutter is built with local CanvasKit. Scanner fallback downloads its
    # versioned decoder from jsDelivr (or unpkg for its optional JS reader).
    scanner = 'https://cdn.jsdelivr.net https://unpkg.com'
    return '; '.join([
        "default-src 'self'",
        f"script-src 'self' 'wasm-unsafe-eval' {scanner}",
        "style-src 'self' 'unsafe-inline'",
        # XFile reads the gallery picker's local blob through XMLHttpRequest.
        # img-src alone does not authorize that read in Chrome/WebViews.
        f"connect-src 'self' blob: {origin} {socket} {scanner}",
        f"img-src 'self' data: blob: {origin}",
        "font-src 'self' data:", "media-src 'self' blob:",
        "worker-src 'self' blob:", f"frame-src 'self' blob: {origin}",
        "object-src 'none'", "base-uri 'self'", "form-action 'self'",
        "frame-ancestors 'none'", 'upgrade-insecure-requests',
    ])


def main():
    root = Path(__file__).resolve().parents[1]
    build = root / 'build/web'
    config = json.loads((root / '.dart_tool/public_config.json').read_text(encoding='utf-8'))
    policy = content_security_policy(config['SUPABASE_URL'])
    headers = (root / 'web/_headers').read_text(encoding='utf-8')
    headers = '\n'.join('  Content-Security-Policy: ' + policy
                        if line.strip().startswith('Content-Security-Policy:') else line
                        for line in headers.splitlines()) + '\n'
    (build / '_headers').write_text(headers, encoding='utf-8')
    # Pages serves existing files first, and index.html for other paths when no
    # top-level 404 exists. Keep the explicit fallback supplied by the project.
    if (build / '404.html').exists():
        raise ValueError('Remove the top-level 404.html: it disables Pages SPA fallback.')
    if (build / '_redirects').read_text(encoding='utf-8').strip() != '/* /index.html 200':
        raise ValueError('The expected SPA fallback is missing.')
    for file in build.rglob('*'):
        if file.is_file() and file.stat().st_size > 25 * 1024 * 1024:
            raise ValueError('A build asset exceeds the Pages 25 MiB file limit.')
    print('Prepared Cloudflare Pages headers and checked routing/file sizes.')


if __name__ == '__main__':
    main()
