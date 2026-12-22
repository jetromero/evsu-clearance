"""Check app inputs, a web output directory, or an APK for known server credentials; never print values.

Source: python tool/check_release_secrets.py
Web:    python tool/check_release_secrets.py build/web
APK:    python tool/check_release_secrets.py build/app/outputs/flutter-apk/app-release.apk
This is a targeted release check, not proof against every possible secret format.
"""
import base64
import json
from pathlib import Path
import re
import sys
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
    if (lower == '.env' or lower.startswith('.env.') or lower == 'key.properties'
            or path.suffix.lower() in ('.jks', '.keystore', '.p12')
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
    for folder in ('lib', 'assets', 'android/app/src', 'ios/Runner'):
        for path in sorted((ROOT / folder).rglob('*')):
            if path.is_file():
                yield path.relative_to(ROOT).as_posix(), path.read_bytes()
    firebase = ROOT / 'android/app/google-services.json'
    if firebase.exists():
        yield 'android/app/google-services.json', firebase.read_bytes()


def main():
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
