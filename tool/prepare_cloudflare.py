"""Prepare ONLY a public Flutter build for a named Workers Static Assets target."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import shutil

from prepare_web_hosting import content_security_policy

ROOT = Path(__file__).resolve().parents[1]
FONTS = ('Inter-Regular.ttf', 'Inter-Medium.ttf', 'Inter-SemiBold.ttf',
         'Lora-Regular.ttf', 'JetBrainsMono-Regular.ttf')


def immutable_asset(path):
    # A filename resembling a hash is insufficient: verify it against the bytes.
    # Never mark HTML or a service worker immutable, even if somebody hashes it.
    name = path.name.lower()
    if (name.endswith(('.html', '.htm')) or 'worker' in name
            or re.search(r'(^|[._-])sw([._-]|$)', name)):
        return False
    digest = hashlib.sha256(path.read_bytes()).hexdigest()
    return any(digest.startswith(part) for part in name.split('.')
               if re.fullmatch(r'[a-f0-9]{8,64}', part))


def hosting_headers(project_url, environment, build):
    if environment not in ('staging', 'production'):
        raise ValueError('Choose staging or production.')
    lines = [
        '/*',
        '  Cache-Control: no-store, max-age=0',
        '  X-Content-Type-Options: nosniff',
        '  X-Frame-Options: DENY',
        '  Referrer-Policy: no-referrer',
        '  Permissions-Policy: camera=(self), microphone=(), geolocation=(), payment=()',
        '  Strict-Transport-Security: max-age=31536000',
        '  Content-Security-Policy: ' + content_security_policy(project_url),
    ]
    if environment == 'staging':
        lines.append('  X-Robots-Tag: noindex, nofollow, noarchive')
    immutable = [p for p in sorted(build.rglob('*')) if p.is_file() and immutable_asset(p)]
    # Workers supports 100 header rules. Stop instead of silently losing headers.
    if len(immutable) > 99:
        raise ValueError('More than 99 hashed assets; review the Cloudflare header-rule limit.')
    for path in immutable:
        lines += ['', '/' + path.relative_to(build).as_posix(),
                  '  ! Cache-Control',  # Detach the broad rule; do not concatenate.
                  '  Cache-Control: public, max-age=31536000, immutable']
    if any(len(line) > 2000 for line in lines):
        raise ValueError('A Cloudflare header exceeds the 2000-character limit.')
    return '\n'.join(lines) + '\n'


def prepare(environment, config_path):
    config = json.loads(config_path.read_text(encoding='utf-8-sig'))
    if set(config) != {'SUPABASE_URL', 'SUPABASE_ANON_KEY', 'PUBLIC_SITE_URL'}:
        raise ValueError('Web configuration must contain exactly three public settings.')
    build = ROOT / 'build/web'
    if not (build / 'index.html').is_file():
        raise ValueError('Build the Flutter web release first.')
    for name in FONTS:
        # Newer SDKs can hash asset filenames; the source is always required.
        source = ROOT / 'assets/fonts' / name
        if source.read_bytes()[:4] not in (b'\x00\x01\x00\x00', b'OTTO'):
            raise ValueError('Invalid bundled font: ' + name)
        stem = Path(name).stem
        if not any((build / 'assets/assets/fonts').glob(stem + '*.ttf')):
            raise ValueError('Font missing from the build: ' + name)
    # No source maps are published. They may contain source and are unnecessary
    # for this app's public release. These are generated files, never source.
    for path in build.rglob('*.map'):
        path.unlink()
    for path in build.rglob('*'):
        if path.is_file() and path.stat().st_size > 25 * 1024 * 1024:
            raise ValueError('A build asset exceeds the Cloudflare 25 MiB limit.')
    (build / 'flutter_service_worker.js').write_bytes(
        (ROOT / 'deployment/flutter_service_worker.js').read_bytes())
    # Wrangler owns SPA routing; do not also apply the older Pages rewrite.
    (build / '_redirects').unlink(missing_ok=True)
    (build / '404.html').unlink(missing_ok=True)
    robots = 'User-agent: *\nDisallow: /\n' if environment == 'staging' else 'User-agent: *\nAllow: /\n'
    (build / 'robots.txt').write_text(robots, encoding='utf-8')
    (build / '_headers').write_text(
        hosting_headers(config['SUPABASE_URL'], environment, build), encoding='utf-8')

    # Separate snapshots prevent accidentally deploying staging files to the
    # production target. Check the resolved destination before removing a tree.
    destination = ROOT / 'build/cloudflare' / environment
    expected = ROOT.resolve() / 'build' / 'cloudflare' / environment
    if environment not in ('staging', 'production') or destination.resolve() != expected:
        raise ValueError('Unsafe deployment destination.')
    if destination.exists():
        shutil.rmtree(destination)
    shutil.copytree(build, destination)
    print(f'Prepared build/cloudflare/{environment}; local fonts, CSP, cache and SPA rules ready.')


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--env', required=True, choices=['staging', 'production'])
    parser.add_argument('--config', required=True, type=Path)
    options = parser.parse_args()
    prepare(options.env, options.config)
