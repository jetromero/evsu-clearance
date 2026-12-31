"""Check app inputs, a web output directory, or an APK for known server credentials; never print values.

Source: python tool/check_release_secrets.py
Web:    python tool/check_release_secrets.py build/web
APK:    python tool/check_release_secrets.py build/app/outputs/flutter-apk/app-release.apk
This is a targeted release check, not proof against every possible secret format.
"""
import base64
import json
import os
from pathlib import Path
import re
import sys
import subprocess
import zipfile

ROOT = Path(__file__).resolve().parents[1]
PATTERNS = [
    ('Supabase secret key', re.compile(rb'sb_secret_[A-Za-z0-9_-]{8,}')),
    ('private signing/service key', re.compile(rb'-----BEGIN (?:[A-Z0-9]+ )?PRIVATE KEY-----')),
    ('Google service account', re.compile(rb'"type"\s*:\s*"service_account"')),
    ('database password URL', re.compile(rb'postgres(?:ql)?://[^\s:/]+:[^\s@]+@')),
    ('AWS access key', re.compile(rb'AKIA[0-9A-Z]{16}')),
    ('Resend server API key', re.compile(rb'\bre_[A-Za-z0-9]{20,}')),
]
JWT = re.compile(rb'eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+')


def findings(name, data):
    """Return reasons only; callers never log matches or credential bytes."""
    reasons = []
    path = Path(name)
    lower = path.name.lower()
    if (lower == '.env' or lower.startswith('.env.') or lower.endswith('.env')
            or lower == 'key.properties'
            or path.suffix.lower() in ('.jks', '.keystore', '.p12', '.pfx', '.key', '.pem')
            or 'service-account' in lower or 'firebase-adminsdk' in lower):
        reasons.append('private configuration/signing file')
    for label, pattern in PATTERNS:
        if pattern.search(data):
            reasons.append(label)
    for token in JWT.findall(data):
        try:
            payload = token.split(b'.')[1]
            claims = json.loads(base64.urlsafe_b64decode(payload + b'=' * (-len(payload) % 4)))
            if isinstance(claims, dict) and claims.get('role') == 'service_role':
                reasons.append('Supabase service-role JWT')
                break
        except (ValueError, UnicodeError):
            continue
    return reasons


def check(entries):
    count = 0
    problems = 0
    for name, data in entries:
        count += 1
        reasons = findings(name, data)
        if reasons:
            problems += 1
            print('BLOCKED: ' + name + ': ' + ', '.join(reasons))
    if problems:
        print(f'Failed: {problems} app files need attention. No credential values were printed.')
        return 1
    print(f'Passed: {count} app files checked; no recognized secret credentials or private files found.')
    return 0


def source_entries():
    # Backend functions/secrets never belong to Flutter assets or Android sources.
    for folder in ('lib', 'assets', 'web', 'android/app/src', 'ios/Runner'):
        for path in sorted((ROOT / folder).rglob('*')):
            if path.is_file():
                yield path.relative_to(ROOT).as_posix(), path.read_bytes()
    firebase = ROOT / 'android/app/google-services.json'
    if firebase.exists():
        yield 'android/app/google-services.json', firebase.read_bytes()


def local_android_signing_config(name):
    """Only the normal, Git-ignored Android build input may stay on this PC.

    This exception is for the repository check, never an asset/APK/web scan.
    Content still gets scanned for recognized server credentials.
    """
    if name != 'android/key.properties':
        return False
    path = ROOT / name
    if path.resolve() != ROOT.resolve() / 'android' / 'key.properties':
        return False
    # Require BOTH checks: .gitignore does not untrack an already committed file.
    tracked = subprocess.run(
        ['git', 'ls-files', '--error-unmatch', '--', name], cwd=ROOT,
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
    )
    ignored = subprocess.run(
        ['git', 'check-ignore', '--quiet', '--no-index', '--', name], cwd=ROOT,
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
    )
    return tracked.returncode == 1 and ignored.returncode == 0


def repository_check(history=False, deployment=False):
    """Audit source/config or all reachable Git blobs without printing values.

    Repository tests deliberately contain a known synthetic secret and PEM
    formatting strings. These exact fixtures are excluded ONLY from this audit;
    the app/build scan still rejects them if they ever enter a shipped asset.
    """
    def real_findings(name, data):
        if name in ('tool/test_public_config.dart', 'tool/test_release_secrets.py'):
            data = data.replace(b'sb_secret_' + b'syntheticfixture', b'fixture')
        if name == 'tool/test_release_secrets.py':
            data = data.replace(b"b'-----BEGIN " + b"PRIVATE KEY-----'", b"b'fixture'")
            data = data.replace(b"b'{\"type\":\"service_account\"}'", b"b'fixture'")
        if name == 'supabase/functions/tests/notifications_test.ts':
            data = data.replace(b'`-----BEGIN ' + b'PRIVATE KEY-----\\n${pem}\\n-----END PRIVATE KEY-----`', b'fixture')
        result = findings(name, data)
        # Examples contain placeholders, but still undergo the content scan.
        if (not deployment or name.endswith('.example')
                or local_android_signing_config(name)):
            result = [r for r in result if r != 'private configuration/signing file']
        return result

    count, problems = 0, 0
    if history:
        objects = subprocess.check_output(['git', 'rev-list', '--objects', '--all'], cwd=ROOT).decode().splitlines()
        entries = []
        for line in objects:
            oid, _, name = line.partition(' ')
            if not name:
                continue
            kind = subprocess.check_output(['git', 'cat-file', '-t', oid], cwd=ROOT).strip()
            if kind == b'blob':
                entries.append((name, subprocess.check_output(['git', 'cat-file', 'blob', oid], cwd=ROOT)))
    elif deployment:
        # Include ignored/untracked files, not just git ls-files. SDK caches,
        # dependencies and generated outputs are not repository inputs. The web
        # output is scanned separately in its entirety before any upload.
        excluded = {'.git', '.dart_tool', '.wrangler', 'node_modules', 'build',
                    '.pub-cache', '.pub', '.gradle', 'Pods', '.symlinks', 'ephemeral',
                    '__pycache__'}
        names = []
        for directory, folders, files in os.walk(ROOT, followlinks=False):
            folders[:] = [folder for folder in folders if folder not in excluded]
            for filename in files:
                path = Path(directory) / filename
                names.append(path.relative_to(ROOT).as_posix())
        entries = ((name, (ROOT / name).read_bytes()) for name in sorted(names))
    else:
        names = set(subprocess.check_output(
            ['git', 'ls-files', '-z', '--cached', '--others', '--exclude-standard'], cwd=ROOT
        ).decode().split('\0'))
        # Also inspect ignored local credential inputs; never include their values in output.
        for pattern in ('.env*', 'env/*.json', 'supabase/secrets.env', 'supabase/.env*'):
            names.update(p.relative_to(ROOT).as_posix() for p in ROOT.glob(pattern) if p.is_file())
        entries = ((name, (ROOT / name).read_bytes()) for name in sorted(names)
                   if (ROOT / name).is_file())
    for name, data in entries:
        count += 1
        reasons = real_findings(name, data)
        if reasons:
            problems += 1
            print('BLOCKED: ' + name + ': ' + ', '.join(reasons))
    scope = 'reachable Git blobs' if history else 'repository/local configuration files'
    print(f'Checked {count} {scope}; {problems} recognized credential findings (known synthetic fixtures excluded).')
    return 1 if problems else 0


def main():
    if sys.argv[1:] == ['--deployment-repo']:
        return repository_check(deployment=True)
    if sys.argv[1:] == ['--repo']:
        return repository_check()
    if sys.argv[1:] == ['--history']:
        return repository_check(history=True)
    if len(sys.argv) == 1:
        return check(source_entries())
    if len(sys.argv) == 2 and Path(sys.argv[1]).is_dir():
        folder = Path(sys.argv[1])
        return check((path.relative_to(folder).as_posix(), path.read_bytes())
                     for path in sorted(folder.rglob('*')) if path.is_file())
    if len(sys.argv) != 2 or not Path(sys.argv[1]).is_file():
        print('Usage: python tool/check_release_secrets.py [build/web | path/to/app-release.apk]')
        return 1
    try:
        with zipfile.ZipFile(sys.argv[1]) as apk:
            return check((name, apk.read(name)) for name in apk.namelist() if not name.endswith('/'))
    except (OSError, zipfile.BadZipFile):
        print('Could not open the APK. Build it successfully before checking it.')
        return 1


if __name__ == '__main__':
    raise SystemExit(main())
